//! Remote control protocol and HTTP server skeleton.
//!
//! Phones on the same Wi-Fi can read the show state and send GO / PANIC via a
//! token-protected HTTP API. The transport will become a WebSocket later; the
//! command/state types stay the same.

use std::net::SocketAddr;
use std::sync::Arc;

use axum::{
    extract::{Query, State},
    http::{HeaderMap, StatusCode},
    response::IntoResponse,
    routing::{get, post},
    Json, Router,
};
use serde::{Deserialize, Serialize};
use tokio::sync::{broadcast, RwLock};
use tower_http::cors::CorsLayer;
use uuid::Uuid;

pub const DEFAULT_PORT: u16 = 8787;

#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
#[serde(tag = "type", rename_all = "snake_case")]
pub enum RemoteCommand {
    Go,
    Next,
    Previous,
    Panic,
    Select { cue_id: String },
}

#[derive(Debug, Clone, PartialEq, Serialize, Deserialize, Default)]
pub struct RemoteState {
    pub show_name: String,
    pub next_cue_id: Option<String>,
    pub next_cue_name: Option<String>,
    pub playing: Vec<String>,
    pub panic: bool,
    pub last_event: String,
}

/// Generate a random pairing token.
pub fn generate_token() -> String {
    Uuid::new_v4().simple().to_string()
}

/// URL to show as a QR code on the desktop app.
pub fn pairing_url(host: &str, token: &str) -> String {
    format!("http://{host}:{DEFAULT_PORT}/?token={token}")
}

/// Shared hub between the app and the HTTP server.
#[derive(Clone)]
pub struct RemoteHub {
    token: Arc<String>,
    state: Arc<RwLock<RemoteState>>,
    commands: broadcast::Sender<RemoteCommand>,
}

impl RemoteHub {
    pub fn new(token: impl Into<String>) -> Self {
        let (commands, _) = broadcast::channel(64);
        Self {
            token: Arc::new(token.into()),
            state: Arc::new(RwLock::new(RemoteState::default())),
            commands,
        }
    }

    pub fn token(&self) -> &str {
        &self.token
    }

    /// Subscribe to commands coming from phones.
    pub fn subscribe(&self) -> broadcast::Receiver<RemoteCommand> {
        self.commands.subscribe()
    }

    /// Push a fresh snapshot from the desktop engine.
    pub async fn update_state(&self, state: RemoteState) {
        *self.state.write().await = state;
    }

    pub async fn read_state(&self) -> RemoteState {
        self.state.read().await.clone()
    }

    pub fn router(&self) -> Router {
        Router::new()
            .route("/", get(index))
            .route("/health", get(|| async { "ok" }))
            .route("/api/state", get(get_state))
            .route("/api/command", post(post_command))
            .layer(CorsLayer::permissive())
            .with_state(self.clone())
    }
}

/// Run the remote server until the future is cancelled.
pub async fn serve(addr: SocketAddr, hub: RemoteHub) -> Result<(), std::io::Error> {
    let listener = tokio::net::TcpListener::bind(addr).await?;
    axum::serve(listener, hub.router()).await
}

async fn index() -> impl IntoResponse {
    "ActDeck remote API. Pair with the token shown in the desktop app."
}

#[derive(Debug, Deserialize)]
struct AuthQuery {
    token: Option<String>,
}

fn authorized(hub: &RemoteHub, headers: &HeaderMap, query: &AuthQuery) -> bool {
    if let Some(token) = query.token.as_deref() {
        if token == hub.token() {
            return true;
        }
    }
    let Some(header) = headers
        .get(axum::http::header::AUTHORIZATION)
        .and_then(|value| value.to_str().ok())
    else {
        return false;
    };
    header
        .strip_prefix("Bearer ")
        .map(|token| token == hub.token())
        .unwrap_or(false)
}

async fn get_state(
    State(hub): State<RemoteHub>,
    headers: HeaderMap,
    Query(query): Query<AuthQuery>,
) -> Result<Json<RemoteState>, StatusCode> {
    if !authorized(&hub, &headers, &query) {
        return Err(StatusCode::UNAUTHORIZED);
    }
    Ok(Json(hub.read_state().await))
}

async fn post_command(
    State(hub): State<RemoteHub>,
    headers: HeaderMap,
    Query(query): Query<AuthQuery>,
    Json(command): Json<RemoteCommand>,
) -> Result<StatusCode, StatusCode> {
    if !authorized(&hub, &headers, &query) {
        return Err(StatusCode::UNAUTHORIZED);
    }
    let _ = hub.commands.send(command);
    Ok(StatusCode::ACCEPTED)
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn commands_serialize_with_type_tag() {
        let json = serde_json::to_string(&RemoteCommand::Go).unwrap();
        assert_eq!(json, r#"{"type":"go"}"#);

        let select = serde_json::to_string(&RemoteCommand::Select {
            cue_id: "abc".to_string(),
        })
        .unwrap();
        assert_eq!(select, r#"{"type":"select","cue_id":"abc"}"#);
    }

    #[test]
    fn commands_roundtrip() {
        let commands = [
            RemoteCommand::Go,
            RemoteCommand::Next,
            RemoteCommand::Previous,
            RemoteCommand::Panic,
            RemoteCommand::Select {
                cue_id: "id".to_string(),
            },
        ];
        for command in commands {
            let json = serde_json::to_string(&command).unwrap();
            let decoded: RemoteCommand = serde_json::from_str(&json).unwrap();
            assert_eq!(decoded, command);
        }
    }

    #[test]
    fn pairing_url_contains_token() {
        let token = generate_token();
        let url = pairing_url("192.168.1.10", &token);
        assert!(url.contains(&format!("/?token={token}")));
        assert_eq!(token.len(), 32);
    }

    #[test]
    fn auth_accepts_query_and_bearer() {
        let hub = RemoteHub::new("secret");
        let mut headers = HeaderMap::new();
        assert!(!authorized(&hub, &headers, &AuthQuery { token: None }));

        assert!(authorized(
            &hub,
            &headers,
            &AuthQuery {
                token: Some("secret".to_string())
            }
        ));

        headers.insert(
            axum::http::header::AUTHORIZATION,
            "Bearer secret".parse().unwrap(),
        );
        assert!(authorized(&hub, &headers, &AuthQuery { token: None }));
    }
}
