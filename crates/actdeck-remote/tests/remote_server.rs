//! End-to-end checks against a real server on an ephemeral loopback port:
//! the pairing page, token enforcement and the WebSocket state/command loop.

use std::io::{Read, Write};
use std::net::SocketAddr;

use actdeck_remote::{spawn, RemoteCommand, RemoteHub, RemoteState};
use futures_util::{SinkExt, StreamExt};
use tokio_tungstenite::tungstenite::Message;

fn loopback() -> SocketAddr {
    SocketAddr::from(([127, 0, 0, 1], 0))
}

#[test]
fn pairing_page_is_served_without_a_token() {
    let hub = RemoteHub::new("tok");
    let server = spawn(loopback(), hub).unwrap();

    let mut stream = std::net::TcpStream::connect(server.addr()).unwrap();
    stream
        .write_all(b"GET / HTTP/1.1\r\nHost: 127.0.0.1\r\nConnection: close\r\n\r\n")
        .unwrap();
    let mut response = String::new();
    stream.read_to_string(&mut response).unwrap();

    assert!(
        response.contains("200 OK"),
        "unexpected response: {response}"
    );
    assert!(response.contains("text/html"));
    assert!(response.contains("ActDeck Remote"));
    assert!(response.contains("PANIC"));
}

#[test]
fn state_api_requires_the_token() {
    let hub = RemoteHub::new("tok");
    let server = spawn(loopback(), hub).unwrap();

    let status = |path: &str| {
        let mut stream = std::net::TcpStream::connect(server.addr()).unwrap();
        let request =
            format!("GET {path} HTTP/1.1\r\nHost: 127.0.0.1\r\nConnection: close\r\n\r\n");
        stream.write_all(request.as_bytes()).unwrap();
        let mut response = String::new();
        stream.read_to_string(&mut response).unwrap();
        response.lines().next().unwrap_or_default().to_string()
    };

    assert!(status("/api/state").contains("401"));
    assert!(status("/api/state?token=tok").contains("200"));
    assert!(status("/api/state?token=wrong").contains("401"));
}

#[test]
fn websocket_pushes_state_and_accepts_commands() {
    let hub = RemoteHub::new("tok");
    let mut commands = hub.subscribe();
    let server = spawn(loopback(), hub.clone()).unwrap();
    let url = format!("ws://{}/ws?token=tok", server.addr());

    let runtime = tokio::runtime::Runtime::new().unwrap();
    runtime.block_on(async {
        let (mut socket, _) = tokio_tungstenite::connect_async(url).await.unwrap();

        let first = socket.next().await.unwrap().unwrap();
        let text = first.into_text().unwrap();
        assert!(text.contains(r#""type":"state""#), "got: {text}");

        hub.publish(RemoteState {
            show_name: "Văn nghệ".to_string(),
            next_cue_name: Some("Múa mở màn".to_string()),
            ..RemoteState::default()
        });
        let second = socket.next().await.unwrap().unwrap();
        let text = second.into_text().unwrap();
        assert!(text.contains("Văn nghệ"), "got: {text}");

        socket
            .send(Message::Text(r#"{"type":"go"}"#.into()))
            .await
            .unwrap();
        assert_eq!(commands.recv().await.unwrap(), RemoteCommand::Go);

        // Unknown frames are ignored, not treated as commands.
        socket
            .send(Message::Text(r#"{"type":"nonsense"}"#.into()))
            .await
            .unwrap();
        socket
            .send(Message::Text(r#"not json"#.into()))
            .await
            .unwrap();
        socket
            .send(Message::Text(r#"{"type":"panic"}"#.into()))
            .await
            .unwrap();
        assert_eq!(commands.recv().await.unwrap(), RemoteCommand::Panic);
    });

    server.shutdown();
}

#[test]
fn websocket_rejects_a_bad_token() {
    let hub = RemoteHub::new("tok");
    let server = spawn(loopback(), hub).unwrap();
    let url = format!("ws://{}/ws?token=nope", server.addr());

    let runtime = tokio::runtime::Runtime::new().unwrap();
    runtime.block_on(async {
        let result = tokio_tungstenite::connect_async(url).await;
        match result {
            Err(tokio_tungstenite::tungstenite::Error::Http(response)) => {
                assert_eq!(response.status(), 401);
            }
            Ok(_) => panic!("the server accepted a wrong token"),
            Err(other) => panic!("unexpected error: {other}"),
        }
    });

    server.shutdown();
}
