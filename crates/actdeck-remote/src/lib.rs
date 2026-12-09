//! Remote control protocol, HTTP API and WebSocket server for ActDeck.
//!
//! A phone on the same Wi-Fi opens the pairing URL (or scans the QR code shown
//! in the desktop app), authenticates with the pairing token and then talks to
//! the show over a WebSocket:
//!
//! * the server pushes a fresh [`RemoteState`] whenever something changes,
//! * the phone sends [`RemoteCommand`]s as JSON (`{"type":"go"}`…).
//!
//! The same state/command surface is available over plain HTTP for scripts and
//! older clients. A small mobile-first control page is embedded in the crate
//! and served at `/`, so an event crew only needs a browser — no app install.

use std::net::{IpAddr, SocketAddr, UdpSocket};
use std::sync::{Arc, RwLock};

use axum::{
    extract::{
        ws::{Message, WebSocket, WebSocketUpgrade},
        Query, State,
    },
    http::{HeaderMap, StatusCode},
    response::{Html, IntoResponse, Response},
    routing::{get, post},
    Json, Router,
};
use serde::{Deserialize, Serialize};
use tokio::sync::{broadcast, oneshot, watch};
use tower_http::cors::CorsLayer;
use uuid::Uuid;

pub const DEFAULT_PORT: u16 = 8787;

/// Page served to phones that open the pairing URL.
const INDEX_HTML: &str = include_str!("remote.html");

#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
#[serde(tag = "type", rename_all = "snake_case")]
pub enum RemoteCommand {
    Go,
    Next,
    Previous,
    Panic,
    Select { cue_id: String },
}

/// One cue as the phone needs it: what to show and how far it is.
#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
pub struct RemoteCue {
    pub id: String,
    pub name: String,
    /// Act the cue belongs to, so a long show stays readable on a phone.
    pub act: String,
    pub kind: String,
    /// `idle` / `ready` / `playing` / `paused` / `done`.
    pub state: String,
    pub duration_secs: f64,
    pub elapsed_secs: f64,
}

/// Snapshot pushed to every connected phone.
#[derive(Debug, Clone, PartialEq, Serialize, Deserialize, Default)]
pub struct RemoteState {
    pub show_name: String,
    pub total_cues: u32,
    pub next_cue_id: Option<String>,
    pub next_cue_name: Option<String>,
    pub playing: Vec<String>,
    pub panic: bool,
    pub last_event: String,
    pub cues: Vec<RemoteCue>,
}

/// Generate a random pairing token.
pub fn generate_token() -> String {
    Uuid::new_v4().simple().to_string()
}

/// URL to show as a QR code on the desktop app.
pub fn pairing_url(host: &str, token: &str) -> String {
    pairing_url_with_port(host, DEFAULT_PORT, token)
}

pub fn pairing_url_with_port(host: &str, port: u16, token: &str) -> String {
    format!("http://{host}:{port}/?token={token}")
}

/// Best-effort LAN address of this machine. Uses a UDP "connect" to pick the
/// interface of the default route; no packet is sent.
pub fn lan_ip() -> Option<IpAddr> {
    let socket = UdpSocket::bind(("0.0.0.0", 0)).ok()?;
    for target in ["8.8.8.8:80", "1.1.1.1:80", "192.168.1.1:80"] {
        if socket.connect(target).is_err() {
            continue;
        }
        if let Ok(SocketAddr::V4(addr)) = socket.local_addr() {
            let ip = *addr.ip();
            if !ip.is_loopback() && !ip.is_unspecified() {
                return Some(IpAddr::V4(ip));
            }
        }
    }
    None
}

/// Shared hub between the app and the remote server.
#[derive(Clone)]
pub struct RemoteHub {
    token: Arc<String>,
    state: Arc<RwLock<RemoteState>>,
    commands: broadcast::Sender<RemoteCommand>,
    updates: broadcast::Sender<RemoteState>,
    shutdown: watch::Sender<bool>,
}

impl RemoteHub {
    pub fn new(token: impl Into<String>) -> Self {
        let (commands, _) = broadcast::channel(64);
        let (updates, _) = broadcast::channel(16);
        let (shutdown, _) = watch::channel(false);
        Self {
            token: Arc::new(token.into()),
            state: Arc::new(RwLock::new(RemoteState::default())),
            commands,
            updates,
            shutdown,
        }
    }

    pub fn token(&self) -> &str {
        &self.token
    }

    /// Subscribe to commands coming from phones.
    pub fn subscribe(&self) -> broadcast::Receiver<RemoteCommand> {
        self.commands.subscribe()
    }

    /// True when a receiver fell behind. Callers should keep listening instead
    /// of treating it as a disconnect; state snapshots catch the phone up.
    pub fn receiver_lagged(error: &broadcast::error::RecvError) -> bool {
        matches!(error, broadcast::error::RecvError::Lagged(_))
    }

    /// Push a snapshot from the desktop engine to every connected phone.
    pub fn publish(&self, state: RemoteState) {
        if let Ok(mut current) = self.state.write() {
            *current = state.clone();
        }
        // A send with no receivers is not an error; ignore it.
        let _ = self.updates.send(state);
    }

    pub fn state(&self) -> RemoteState {
        self.state
            .read()
            .map(|state| state.clone())
            .unwrap_or_default()
    }

    /// Ask every WebSocket session to close so the port can be released.
    fn request_shutdown(&self) {
        let _ = self.shutdown.send(true);
    }

    pub fn router(&self) -> Router {
        Router::new()
            .route("/", get(index))
            .route("/health", get(|| async { "ok" }))
            .route("/api/state", get(get_state))
            .route("/api/command", post(post_command))
            .route("/ws", get(ws_upgrade))
            .layer(CorsLayer::permissive())
            .with_state(self.clone())
    }
}

/// A running server. Dropping it shuts the listener down.
pub struct RemoteServer {
    addr: SocketAddr,
    hub: RemoteHub,
    shutdown: Option<oneshot::Sender<()>>,
    thread: Option<std::thread::JoinHandle<()>>,
}

impl RemoteServer {
    pub fn addr(&self) -> SocketAddr {
        self.addr
    }

    pub fn hub(&self) -> &RemoteHub {
        &self.hub
    }

    /// Stop accepting connections, close phones and release the port.
    pub fn shutdown(mut self) {
        self.close();
    }

    fn close(&mut self) {
        if let Some(close) = self.shutdown.take() {
            let _ = close.send(());
        }
        self.hub.request_shutdown();
        if let Some(thread) = self.thread.take() {
            let _ = thread.join();
        }
    }
}

impl Drop for RemoteServer {
    fn drop(&mut self) {
        self.close();
    }
}

/// Bind `addr` and start the server on its own thread + tokio runtime.
///
/// The socket is bound before returning, so a busy port is reported as an
/// `io::Error` instead of surfacing asynchronously.
pub fn spawn(addr: SocketAddr, hub: RemoteHub) -> Result<RemoteServer, std::io::Error> {
    let listener = std::net::TcpListener::bind(addr)?;
    listener.set_nonblocking(true)?;
    let local_addr = listener.local_addr()?;

    let (close, closed) = oneshot::channel::<()>();
    let server_hub = hub.clone();
    let thread = std::thread::Builder::new()
        .name("actdeck-remote".to_string())
        .spawn(move || {
            let Ok(runtime) = tokio::runtime::Builder::new_multi_thread()
                .worker_threads(2)
                .enable_all()
                .build()
            else {
                return;
            };
            runtime.block_on(async move {
                let Ok(listener) = tokio::net::TcpListener::from_std(listener) else {
                    return;
                };
                let app = server_hub.router();
                let _ = axum::serve(listener, app)
                    .with_graceful_shutdown(async move {
                        let _ = closed.await;
                    })
                    .await;
            });
        })?;

    Ok(RemoteServer {
        addr: local_addr,
        hub,
        shutdown: Some(close),
        thread: Some(thread),
    })
}

async fn index() -> Html<&'static str> {
    Html(INDEX_HTML)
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
    Ok(Json(hub.state()))
}

async fn post_command(
    State(hub): State<RemoteHub>,
    headers: HeaderMap,
    Query(query): Query<AuthQuery>,
    Json(command): Json<RemoteCommand>,
) -> Result<Json<RemoteState>, StatusCode> {
    if !authorized(&hub, &headers, &query) {
        return Err(StatusCode::UNAUTHORIZED);
    }
    let _ = hub.commands.send(command);
    Ok(Json(hub.state()))
}

async fn ws_upgrade(
    ws: WebSocketUpgrade,
    State(hub): State<RemoteHub>,
    Query(query): Query<AuthQuery>,
) -> Response {
    if !authorized(&hub, &HeaderMap::new(), &query) {
        return StatusCode::UNAUTHORIZED.into_response();
    }
    ws.on_upgrade(move |socket| ws_session(socket, hub))
}

/// One phone connection: push state, accept commands, stop on shutdown.
async fn ws_session(mut socket: WebSocket, hub: RemoteHub) {
    let mut updates = hub.updates.subscribe();
    let mut shutdown = hub.shutdown.subscribe();

    if send_state(&mut socket, &hub.state()).await.is_err() {
        return;
    }

    loop {
        tokio::select! {
            changed = shutdown.changed() => {
                // Server is stopping (or the sender was dropped).
                if changed.is_err() || *shutdown.borrow() {
                    let _ = socket.send(Message::Close(None)).await;
                    return;
                }
            }
            update = updates.recv() => {
                match update {
                    Ok(state) => {
                        if send_state(&mut socket, &state).await.is_err() {
                            return;
                        }
                    }
                    Err(broadcast::error::RecvError::Lagged(_)) => {
                        // Phone was slow: give it the current state instead.
                        if send_state(&mut socket, &hub.state()).await.is_err() {
                            return;
                        }
                    }
                    Err(broadcast::error::RecvError::Closed) => return,
                }
            }
            message = socket.recv() => {
                match message {
                    Some(Ok(Message::Text(text))) => {
                        if let Ok(command) = serde_json::from_str::<RemoteCommand>(&text) {
                            let _ = hub.commands.send(command);
                        }
                    }
                    Some(Ok(Message::Close(_))) | None => return,
                    Some(Ok(_)) => {}
                    Some(Err(_)) => return,
                }
            }
        }
    }
}

async fn send_state(socket: &mut WebSocket, state: &RemoteState) -> Result<(), axum::Error> {
    let frame = serde_json::json!({ "type": "state", "state": state });
    socket.send(Message::Text(frame.to_string().into())).await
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

        let custom = pairing_url_with_port("10.0.0.5", 9000, "abc");
        assert_eq!(custom, "http://10.0.0.5:9000/?token=abc");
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

        headers.insert(
            axum::http::header::AUTHORIZATION,
            "Bearer wrong".parse().unwrap(),
        );
        assert!(!authorized(&hub, &headers, &AuthQuery { token: None }));
    }

    #[test]
    fn publish_updates_state_and_notifies_subscribers() {
        let hub = RemoteHub::new("token");
        let mut updates = hub.updates.subscribe();

        let state = RemoteState {
            show_name: "Văn nghệ".to_string(),
            next_cue_name: Some("Múa mở màn".to_string()),
            ..RemoteState::default()
        };
        hub.publish(state.clone());

        assert_eq!(hub.state(), state);
        assert_eq!(updates.try_recv().unwrap(), state);
        assert!(updates.try_recv().is_err());
    }

    #[test]
    fn commands_from_phones_are_broadcast() {
        let hub = RemoteHub::new("token");
        let mut received = hub.subscribe();

        let _ = hub.commands.send(RemoteCommand::Go);
        assert_eq!(received.try_recv().unwrap(), RemoteCommand::Go);
    }

    #[test]
    fn state_serializes_for_the_phone_ui() {
        let state = RemoteState {
            show_name: "Show".to_string(),
            total_cues: 1,
            next_cue_id: Some("a".to_string()),
            next_cue_name: Some("Cue A".to_string()),
            playing: Vec::new(),
            panic: false,
            last_event: "Sẵn sàng".to_string(),
            cues: vec![RemoteCue {
                id: "a".to_string(),
                name: "Cue A".to_string(),
                act: "Act 1".to_string(),
                kind: "audio".to_string(),
                state: "ready".to_string(),
                duration_secs: 65.0,
                elapsed_secs: 0.0,
            }],
        };
        let json = serde_json::to_string(&state).unwrap();
        assert!(json.contains(r#""cues":[{"id":"a""#));
        let decoded: RemoteState = serde_json::from_str(&json).unwrap();
        assert_eq!(decoded, state);
    }

    #[test]
    fn loopback_is_never_offered_as_a_pairing_host() {
        // On CI there may be no default route; the fallback is the caller's job.
        if let Some(ip) = lan_ip() {
            assert!(!ip.is_loopback());
            assert!(!ip.is_unspecified());
        }
    }
}
