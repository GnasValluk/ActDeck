//! FFI API used by the Flutter app.
//!
//! The engine is a process-wide singleton: UI commands mutate it and receive a
//! complete snapshot to render. Keeping the API command/snapshot based avoids
//! exposing Rust lifetimes and opaque handles to Dart.

use std::collections::{BTreeSet, HashMap, HashSet};
use std::net::SocketAddr;
use std::path::PathBuf;
use std::sync::{LazyLock, Mutex, MutexGuard};
use std::time::Instant;

use actdeck_audio::{AudioEngine, PlayOptions};
use actdeck_core::{
    Act, ActSnapshot as CoreActSnapshot, Cue, CueKind, CueSnapshot as CoreCueSnapshot,
    DeckPageSnapshot as CoreDeckPageSnapshot, Engine, EngineSnapshot, FollowMode,
    PadSnapshot as CorePadSnapshot, Show, TriggerMode,
};
use actdeck_remote::{
    RemoteCommand, RemoteCue, RemoteHub, RemoteServer, RemoteState, DEFAULT_PORT,
};
use actdeck_storage::ShowPackage;

static START: LazyLock<Instant> = LazyLock::new(Instant::now);
static ENGINE: LazyLock<Mutex<Engine>> = LazyLock::new(|| Mutex::new(Engine::new(Show::demo())));
static AUDIO: LazyLock<AudioEngine> = LazyLock::new(AudioEngine::open);
/// Root folder of the currently opened `.actdeck` package. `None` means media
/// paths are resolved relative to the process working directory (demo mode).
static SHOW_ROOT: LazyLock<Mutex<Option<PathBuf>>> = LazyLock::new(|| Mutex::new(None));
/// Cue ids we already tried to start, so a missing/corrupt file does not retry
/// on every UI tick.
static AUDIO_ATTEMPTED: LazyLock<Mutex<HashSet<String>>> =
    LazyLock::new(|| Mutex::new(HashSet::new()));
/// Absolute path already handed to the audio engine for preloading.
static PRELOAD_KEY: LazyLock<Mutex<Option<String>>> = LazyLock::new(|| Mutex::new(None));
/// Cue ids whose media duration has already been probed this run.
static PROBED_DURATION: LazyLock<Mutex<HashSet<String>>> =
    LazyLock::new(|| Mutex::new(HashSet::new()));
/// Waveform peaks cached by `path|buckets`, so the UI asks only once per cue.
static WAVEFORMS: LazyLock<Mutex<HashMap<String, Vec<f32>>>> =
    LazyLock::new(|| Mutex::new(HashMap::new()));
/// Phone remote server, when the operator turned it on.
static REMOTE: LazyLock<Mutex<Option<RemoteSession>>> = LazyLock::new(|| Mutex::new(None));
/// Last state pushed to phones, used to skip redundant WebSocket frames while
/// the show is idle. Elapsed time is rounded before comparing.
static REMOTE_LAST: LazyLock<Mutex<Option<RemoteState>>> = LazyLock::new(|| Mutex::new(None));

struct RemoteSession {
    hub: RemoteHub,
    server: RemoteServer,
    host: String,
    token: String,
}

fn now_ms() -> u32 {
    START.elapsed().as_millis().min(u32::MAX as u128) as u32
}

fn lock_engine() -> MutexGuard<'static, Engine> {
    ENGINE
        .lock()
        .unwrap_or_else(|poisoned| poisoned.into_inner())
}

#[flutter_rust_bridge::frb(init)]
pub fn init_app() {
    flutter_rust_bridge::setup_default_user_utils();
}

/// App / core version shown in Settings.
pub fn app_version() -> String {
    format!("ActDeck {}", env!("CARGO_PKG_VERSION"))
}

// ---------------------------------------------------------------------------
// Phone remote (LAN only, token protected)
// ---------------------------------------------------------------------------

/// Start the Wi-Fi remote server so phones can drive the show from a browser.
///
/// The default port is [`DEFAULT_PORT`]; if it is taken, an ephemeral port is
/// used and reported back in the URL/QR code. Starting twice is a no-op.
pub fn remote_start() -> RemoteInfoView {
    // Lock order everywhere is engine → REMOTE; the pump thread does the same.
    let engine = lock_engine();
    let mut session = REMOTE
        .lock()
        .unwrap_or_else(|poisoned| poisoned.into_inner());
    if let Some(active) = session.as_ref() {
        return active.info(None);
    }

    let hub = RemoteHub::new(actdeck_remote::generate_token());
    let token = hub.token().to_string();

    // Start listening for phone commands before the port opens, so nothing is
    // dropped if a phone connects instantly. If every bind fails, dropping the
    // hub below ends the pump.
    spawn_remote_pump(hub.clone());

    // Binding all interfaces keeps loopback, the LAN and extra NICs working;
    // the token is what protects the port, not the bind address.
    let attempts = [
        SocketAddr::from(([0, 0, 0, 0], DEFAULT_PORT)),
        SocketAddr::from(([0, 0, 0, 0], 0)),
    ];

    let mut last_error = None;
    for addr in attempts {
        match actdeck_remote::spawn(addr, hub.clone()) {
            Ok(server) => {
                let port = server.addr().port();
                let host = actdeck_remote::lan_ip()
                    .map(|ip| ip.to_string())
                    .unwrap_or_else(|| "127.0.0.1".to_string());
                let view = RemoteInfoView {
                    active: true,
                    url: actdeck_remote::pairing_url_with_port(&host, port, &token),
                    token: token.clone(),
                    host: host.clone(),
                    port: port as u32,
                    error: None,
                };

                publish_remote_to(&hub, &engine, now_ms());
                *session = Some(RemoteSession {
                    hub,
                    server,
                    host,
                    token,
                });
                return view;
            }
            Err(error) => last_error = Some(error),
        }
    }

    RemoteInfoView {
        active: false,
        error: Some(format!(
            "Không mở được cổng remote: {}",
            last_error
                .map(|error| error.to_string())
                .unwrap_or_else(|| "không rõ lỗi".to_string())
        )),
        ..RemoteInfoView::inactive()
    }
}

/// Stop the remote server and close every connected phone.
pub fn remote_stop() -> RemoteInfoView {
    *REMOTE_LAST
        .lock()
        .unwrap_or_else(|poisoned| poisoned.into_inner()) = None;

    let session = REMOTE
        .lock()
        .unwrap_or_else(|poisoned| poisoned.into_inner())
        .take();
    if let Some(session) = session {
        let RemoteSession { hub, server, .. } = session;
        // Closing the server ends the WebSocket tasks; dropping the hub then
        // ends the command pump thread.
        server.shutdown();
        drop(hub);
    }
    RemoteInfoView::inactive()
}

/// Current remote status, for the toolbar indicator and the pairing dialog.
pub fn remote_info() -> RemoteInfoView {
    let session = REMOTE
        .lock()
        .unwrap_or_else(|poisoned| poisoned.into_inner());
    match session.as_ref() {
        Some(session) => session.info(None),
        None => RemoteInfoView::inactive(),
    }
}

impl RemoteSession {
    fn info(&self, error: Option<String>) -> RemoteInfoView {
        RemoteInfoView {
            active: true,
            url: actdeck_remote::pairing_url_with_port(
                &self.host,
                self.server.addr().port(),
                &self.token,
            ),
            token: self.token.clone(),
            host: self.host.clone(),
            port: self.server.addr().port() as u32,
            error,
        }
    }
}

impl RemoteInfoView {
    fn inactive() -> Self {
        Self {
            active: false,
            url: String::new(),
            token: String::new(),
            host: String::new(),
            port: 0,
            error: None,
        }
    }
}

/// Apply commands from phones on a dedicated thread, off the UI thread.
fn spawn_remote_pump(hub: RemoteHub) {
    let mut commands = hub.subscribe();
    let _ = std::thread::Builder::new()
        .name("actdeck-remote-cmd".to_string())
        .spawn(move || loop {
            match commands.blocking_recv() {
                Ok(command) => apply_remote_command(command),
                // A slow phone is fine: state snapshots catch it up.
                Err(error) if RemoteHub::receiver_lagged(&error) => continue,
                Err(_) => break,
            }
        });
}

fn apply_remote_command(command: RemoteCommand) {
    let now = now_ms();
    let mut engine = lock_engine();
    match command {
        RemoteCommand::Go => {
            engine.go(now);
            sync_audio(&mut engine, now);
            sync_probed_durations(&mut engine);
            sync_preload(&engine);
        }
        RemoteCommand::Next => {
            engine.next();
            sync_preload(&engine);
        }
        RemoteCommand::Previous => {
            engine.previous();
            sync_preload(&engine);
        }
        RemoteCommand::Select { cue_id } => {
            engine.select(&cue_id);
            sync_preload(&engine);
        }
        RemoteCommand::Panic => panic_engine(&mut engine, now),
    }
    publish_remote(&engine, now);
}

/// Mirror the engine state to connected phones. Idle shows publish nothing.
fn publish_remote(engine: &Engine, now: u32) {
    let hub = {
        let session = REMOTE
            .lock()
            .unwrap_or_else(|poisoned| poisoned.into_inner());
        match session.as_ref() {
            Some(session) => session.hub.clone(),
            None => return,
        }
    };
    publish_remote_to(&hub, engine, now);
}

fn publish_remote_to(hub: &RemoteHub, engine: &Engine, now: u32) {
    let state = remote_state(engine, now);
    let mut last = REMOTE_LAST
        .lock()
        .unwrap_or_else(|poisoned| poisoned.into_inner());
    if last.as_ref() == Some(&state) {
        return;
    }
    hub.publish(state.clone());
    *last = Some(state);
}

fn remote_state(engine: &Engine, now: u32) -> RemoteState {
    let snapshot = engine.snapshot(now);
    let mut cues = Vec::with_capacity(snapshot.total_cues as usize);
    for act in &snapshot.acts {
        for cue in &act.cues {
            cues.push(RemoteCue {
                id: cue.id.clone(),
                name: cue.name.clone(),
                act: act.name.clone(),
                kind: cue.kind.clone(),
                state: cue.state.clone(),
                duration_secs: round_half(cue.duration_secs),
                elapsed_secs: round_half(cue.elapsed_secs),
            });
        }
    }
    RemoteState {
        show_name: snapshot.show_name,
        total_cues: snapshot.total_cues,
        next_cue_id: snapshot.next_cue_id,
        next_cue_name: snapshot.next_cue_name,
        playing: snapshot.playing,
        panic: snapshot.panic_active,
        last_event: snapshot.last_event,
        cues,
    }
}

/// Round to half a second so a 5 Hz UI tick does not resend every frame.
fn round_half(value: f64) -> f64 {
    (value * 2.0).round() / 2.0
}

/// PANIC shared by the UI button and remote phones: cues stop, audio fades.
fn panic_engine(engine: &mut Engine, now: u32) {
    engine.panic(now);
    let fade_ms = (engine.show().panic_fade_sec * 1000.0).max(0.0) as u64;
    AUDIO.fade_out_all(fade_ms);
    clear_attempted();
}

/// Build the UI snapshot and mirror the same instant to connected phones.
fn respond(engine: &Engine, now: u32) -> SnapshotView {
    publish_remote(engine, now);
    snapshot_view(engine, now)
}

/// Rebuild the in-memory engine with the built-in demo show.
pub fn start_demo() -> SnapshotView {
    let mut engine = lock_engine();
    AUDIO.stop_all();
    clear_attempted();
    clear_probed();
    *SHOW_ROOT
        .lock()
        .unwrap_or_else(|poisoned| poisoned.into_inner()) = None;
    *engine = Engine::new(Show::demo());
    *PRELOAD_KEY
        .lock()
        .unwrap_or_else(|poisoned| poisoned.into_inner()) = None;
    sync_preload(&engine);
    respond(&engine, now_ms())
}

/// Current state of the show.
pub fn snapshot() -> SnapshotView {
    let engine = lock_engine();
    respond(&engine, now_ms())
}

/// Run the cue under the cursor.
pub fn go() -> SnapshotView {
    let now = now_ms();
    let mut engine = lock_engine();
    engine.go(now);
    sync_audio(&mut engine, now);
    sync_probed_durations(&mut engine);
    sync_preload(&engine);
    respond(&engine, now)
}

/// Finish cues / trigger auto cues. Call this from a periodic UI timer.
pub fn tick() -> SnapshotView {
    let now = now_ms();
    let mut engine = lock_engine();
    engine.tick(now);
    sync_audio(&mut engine, now);
    sync_probed_durations(&mut engine);
    sync_preload(&engine);
    respond(&engine, now)
}

/// Select the next cue without playing it.
pub fn next_cue() -> SnapshotView {
    let now = now_ms();
    let mut engine = lock_engine();
    engine.next();
    sync_preload(&engine);
    respond(&engine, now)
}

/// Select the previous cue without playing it.
pub fn previous_cue() -> SnapshotView {
    let now = now_ms();
    let mut engine = lock_engine();
    engine.previous();
    sync_preload(&engine);
    respond(&engine, now)
}

/// Jump to a cue.
pub fn select_cue(cue_id: String) -> SnapshotView {
    let now = now_ms();
    let mut engine = lock_engine();
    engine.select(&cue_id);
    sync_preload(&engine);
    respond(&engine, now)
}

/// Normalized waveform peaks (0..1) for an audio cue's media. Returns an empty
/// list for non-audio cues or unreadable files. Cached per path/bucket count.
pub fn cue_waveform(cue_id: String, buckets: u32) -> Vec<f32> {
    let path = {
        let engine = lock_engine();
        let Some(cue) = engine.show().find_cue(&cue_id) else {
            return Vec::new();
        };
        if cue.kind != CueKind::Audio && cue.kind != CueKind::Fade {
            return Vec::new();
        }
        let Some(media) = cue.media.as_deref() else {
            return Vec::new();
        };
        resolve_media(media)
    };

    let key = format!("{}|{buckets}", path.display());
    if let Some(cached) = WAVEFORMS
        .lock()
        .unwrap_or_else(|poisoned| poisoned.into_inner())
        .get(&key)
    {
        return cached.clone();
    }

    match actdeck_audio::waveform(&path, buckets as usize) {
        Ok(peaks) => {
            WAVEFORMS
                .lock()
                .unwrap_or_else(|poisoned| poisoned.into_inner())
                .insert(key, peaks.clone());
            peaks
        }
        Err(_) => Vec::new(),
    }
}

/// Choose which display the fullscreen output uses. The id is the stable OS
/// display identifier, saved with the show.
pub fn set_output_display(display: i32, display_id: Option<String>) -> SnapshotView {
    let now = now_ms();
    let mut engine = lock_engine();
    engine.set_output_display(display, display_id);
    respond(&engine, now)
}

/// Stop every running cue immediately (PANIC). Audio fades out over the show's
/// configured panic fade instead of cutting with a click.
pub fn panic_all() -> SnapshotView {
    let now = now_ms();
    let mut engine = lock_engine();
    panic_engine(&mut engine, now);
    respond(&engine, now)
}

/// Create a new empty show package (one act, no cues) and start editing it.
///
/// The folder must not already contain a show, so a typo in the path can never
/// overwrite an existing performance. Media added after this call is copied
/// into `<path>/media/`.
pub fn new_show(name: String, path: String) -> Result<SnapshotView, String> {
    let now = now_ms();
    let root = PathBuf::from(path.trim());
    if root.as_os_str().is_empty() {
        return Err("Chưa chọn thư mục lưu show.".to_string());
    }
    if root.join("show.json").exists() {
        return Err(format!(
            "Thư mục này đã có show rồi: {}. Chọn tên khác để tránh ghi đè.",
            root.display()
        ));
    }

    let name = name.trim();
    let mut show = Show::new(if name.is_empty() { "Show mới" } else { name });
    show.acts.push(Act::new("Tiết mục 1"));
    let package = ShowPackage::create(&root, &show).map_err(|error| error.to_string())?;

    AUDIO.stop_all();
    clear_attempted();
    clear_probed();
    *SHOW_ROOT
        .lock()
        .unwrap_or_else(|poisoned| poisoned.into_inner()) = Some(package.root().to_path_buf());

    let mut engine = lock_engine();
    *engine = Engine::new(show);
    *PRELOAD_KEY
        .lock()
        .unwrap_or_else(|poisoned| poisoned.into_inner()) = None;
    sync_preload(&engine);
    Ok(respond(&engine, now))
}

/// Rename the current show (saved with the next autosave).
pub fn rename_show(name: String) -> SnapshotView {
    let now = now_ms();
    let mut engine = lock_engine();
    engine.rename_show(name);
    respond(&engine, now)
}

/// Append an act to the current show.
pub fn add_act(name: String) -> SnapshotView {
    let now = now_ms();
    let mut engine = lock_engine();
    engine.add_act(name);
    respond(&engine, now)
}

/// Rename an act.
pub fn rename_act(act_id: String, name: String) -> SnapshotView {
    let now = now_ms();
    let mut engine = lock_engine();
    engine.rename_act(&act_id, name);
    respond(&engine, now)
}

/// Delete an act and its cues, stopping anything it was running.
pub fn delete_act(act_id: String) -> SnapshotView {
    let now = now_ms();
    let mut engine = lock_engine();
    engine.delete_act(&act_id);
    sync_audio(&mut engine, now);
    sync_preload(&engine);
    respond(&engine, now)
}

/// Copy a media file into the show package and append it as a cue.
///
/// The destination act defaults to the last act; if the show has no act yet,
/// one is created. The new cue becomes the cursor so the inspector shows it.
pub fn import_media(act_id: Option<String>, media_path: String) -> Result<SnapshotView, String> {
    let now = now_ms();
    let source = PathBuf::from(media_path.trim());
    if !source.is_file() {
        return Err(format!("Không tìm thấy file media: {}", source.display()));
    }
    let kind = CueKind::from_media_path(&source.to_string_lossy()).ok_or_else(|| {
        "Định dạng chưa hỗ trợ. Dùng âm thanh (mp3, wav, flac, m4a), video (mp4, mov, mkv) hoặc ảnh (jpg, png)."
            .to_string()
    })?;

    let root = SHOW_ROOT
        .lock()
        .unwrap_or_else(|poisoned| poisoned.into_inner())
        .clone()
        .ok_or_else(|| {
            "Chưa có show package. Tạo show mới (hoặc lưu show) trước khi thêm media.".to_string()
        })?;
    let package = ShowPackage::open(&root).map_err(|error| error.to_string())?;

    // Probe before copying so the UI already shows the real duration.
    let duration = actdeck_media::probe_duration(&source).ok().flatten();
    let relative = package
        .import_media(&source)
        .map_err(|error| error.to_string())?;

    let name = source
        .file_stem()
        .and_then(|stem| stem.to_str())
        .unwrap_or("Media")
        .to_string();
    let mut cue = Cue::new(kind, name).with_media(relative);
    if let Some(secs) = duration {
        cue.params.duration_sec = Some(secs.max(0.0));
    }
    // A dropped .txt/.srt becomes a text cue; load its words rather than
    // making the operator retype them.
    if kind == CueKind::Text {
        if let Ok(content) = std::fs::read_to_string(&source) {
            cue.params.text = Some(content.chars().take(4000).collect());
        }
    }

    let mut engine = lock_engine();
    let target = act_id
        .filter(|id| !id.is_empty())
        .filter(|id| engine.show().acts.iter().any(|act| &act.id == id))
        .or_else(|| engine.show().acts.last().map(|act| act.id.clone()));
    let target = match target {
        Some(id) => id,
        None => engine.add_act("Tiết mục 1"),
    };
    let cue_id = engine
        .add_cue(&target, cue, None)
        .ok_or_else(|| "Không thêm được cue vào act.".to_string())?;
    engine.select(&cue_id);
    sync_preload(&engine);
    Ok(respond(&engine, now))
}

/// Add a non-media cue (wait, text, note or stop) to an act.
///
/// The destination act defaults to the last act; if the show has no act yet,
/// one is created. The new cue becomes the cursor so the inspector shows it.
pub fn add_cue(
    act_id: Option<String>,
    kind: String,
    name: String,
    duration_sec: Option<f64>,
    text: Option<String>,
) -> Result<SnapshotView, String> {
    let now = now_ms();
    let cue_kind = match kind.trim().to_ascii_lowercase().as_str() {
        "wait" => CueKind::Wait,
        "text" => CueKind::Text,
        "note" => CueKind::Note,
        "stop" => CueKind::Stop,
        other => return Err(format!("Loại cue chưa hỗ trợ: {other}")),
    };

    let name = name.trim();
    let content = text.unwrap_or_default();
    let content = content.trim();
    let cue = match cue_kind {
        CueKind::Wait => {
            let secs = duration_sec.unwrap_or(5.0).max(0.0);
            let title = if name.is_empty() {
                format!("Chờ {secs} giây")
            } else {
                name.to_string()
            };
            Cue::wait(title, secs)
        }
        CueKind::Text => {
            if content.is_empty() {
                return Err("Cue chữ cần nội dung.".to_string());
            }
            let title = if name.is_empty() {
                content
                    .lines()
                    .next()
                    .unwrap_or("Chữ")
                    .chars()
                    .take(40)
                    .collect()
            } else {
                name.to_string()
            };
            Cue::text(title, content)
        }
        CueKind::Note => {
            let title = if name.is_empty() {
                content
                    .lines()
                    .next()
                    .unwrap_or("Ghi chú")
                    .chars()
                    .take(40)
                    .collect::<String>()
            } else {
                name.to_string()
            };
            let mut cue = Cue::note(if title.is_empty() {
                "Ghi chú".to_string()
            } else {
                title
            });
            cue.notes = content.to_string();
            cue
        }
        CueKind::Stop => Cue::new(
            CueKind::Stop,
            if name.is_empty() {
                "Dừng tất cả".to_string()
            } else {
                name.to_string()
            },
        ),
        _ => unreachable!("add_cue only accepts wait/text/note/stop"),
    };

    let mut engine = lock_engine();
    let target = act_id
        .filter(|id| !id.is_empty())
        .filter(|id| engine.show().acts.iter().any(|act| &act.id == id))
        .or_else(|| engine.show().acts.last().map(|act| act.id.clone()));
    let target = match target {
        Some(id) => id,
        None => engine.add_act("Tiết mục 1"),
    };
    let cue_id = engine
        .add_cue(&target, cue, None)
        .ok_or_else(|| "Không thêm được cue vào act.".to_string())?;
    engine.select(&cue_id);
    sync_preload(&engine);
    Ok(respond(&engine, now))
}

/// Create a `Group` cue that starts every selected cue at the same instant.
pub fn add_group(
    act_id: Option<String>,
    name: String,
    cue_ids: Vec<String>,
) -> Result<SnapshotView, String> {
    let now = now_ms();
    let name = name.trim();
    let mut engine = lock_engine();
    let members: Vec<String> = cue_ids
        .into_iter()
        .filter(|id| engine.show().find_cue(id).is_some())
        .collect();
    if members.is_empty() {
        return Err("Chọn ít nhất một cue cho nhóm.".to_string());
    }
    let title = if name.is_empty() {
        format!("Nhóm {}", members.len())
    } else {
        name.to_string()
    };
    let cue = Cue::group(title, members);

    let target = act_id
        .filter(|id| !id.is_empty())
        .filter(|id| engine.show().acts.iter().any(|act| &act.id == id))
        .or_else(|| engine.show().acts.last().map(|act| act.id.clone()));
    let target = match target {
        Some(id) => id,
        None => engine.add_act("Tiết mục 1"),
    };
    let cue_id = engine
        .add_cue(&target, cue, None)
        .ok_or_else(|| "Không thêm được nhóm vào act.".to_string())?;
    engine.select(&cue_id);
    sync_preload(&engine);
    Ok(respond(&engine, now))
}

/// Import a cue list from a CSV file.
///
/// Supported columns (header optional): `act,name,file,duration,kind,text`.
/// `file` may be absolute or relative to the CSV; media is copied into the show
/// package. Rows without a file can create `wait`, `text`, `note` or `stop`
/// cues. Existing acts are matched by name, otherwise a new act is created.
pub fn import_csv(act_id: Option<String>, path: String) -> Result<SnapshotView, String> {
    let now = now_ms();
    let csv_path = PathBuf::from(path.trim());
    if !csv_path.is_file() {
        return Err(format!("Không tìm thấy file CSV: {}", csv_path.display()));
    }
    let bytes = std::fs::read(&csv_path).map_err(|error| error.to_string())?;
    let content = String::from_utf8_lossy(&bytes);
    let content = content.trim_start_matches('\u{feff}');
    let rows = parse_csv(content);
    if rows.is_empty() {
        return Err("File CSV trống.".to_string());
    }

    let root = SHOW_ROOT
        .lock()
        .unwrap_or_else(|poisoned| poisoned.into_inner())
        .clone()
        .ok_or_else(|| {
            "Chưa có show package. Tạo show mới (hoặc lưu show) trước khi import.".to_string()
        })?;
    let package = ShowPackage::open(&root).map_err(|error| error.to_string())?;
    let base_dir = csv_path.parent().unwrap_or(&root);

    let mut engine = lock_engine();
    let default_act = act_id
        .filter(|id| !id.is_empty())
        .filter(|id| engine.show().acts.iter().any(|act| &act.id == id))
        .or_else(|| engine.show().acts.last().map(|act| act.id.clone()));
    let default_act = match default_act {
        Some(id) => id,
        None => engine.add_act("Tiết mục 1"),
    };

    let mut imported = 0usize;
    let mut last_cue = None;
    for (index, row) in rows.iter().enumerate() {
        if row.iter().all(|cell| cell.trim().is_empty()) {
            continue;
        }
        let lower: Vec<String> = row.iter().map(|cell| cell.trim().to_lowercase()).collect();
        if index == 0
            && lower.iter().any(|cell| {
                matches!(
                    cell.as_str(),
                    "act" | "name" | "file" | "media" | "tên" | "tập tin"
                )
            })
        {
            continue;
        }
        let cell = |index: usize| row.get(index).map(|value| value.trim()).unwrap_or("");
        let act_name = cell(0);
        let name = cell(1);
        let file = cell(2);
        let duration = cell(3).replace(',', ".").parse::<f64>().ok();
        let kind_label = cell(4).to_lowercase();
        let text = cell(5);

        let target = if act_name.is_empty() {
            default_act.clone()
        } else if let Some(act) = engine.show().acts.iter().find(|act| act.name == act_name) {
            act.id.clone()
        } else {
            engine.add_act(act_name)
        };

        let source = if file.is_empty() {
            None
        } else {
            let candidate = PathBuf::from(file);
            Some(if candidate.is_absolute() {
                candidate
            } else {
                base_dir.join(candidate)
            })
        };

        let cue = if let Some(source) = source.filter(|source| source.is_file()) {
            let kind = CueKind::from_media_path(&source.to_string_lossy())
                .ok_or_else(|| format!("Định dạng chưa hỗ trợ: {}", source.display()))?;
            let probed = actdeck_media::probe_duration(&source).ok().flatten();
            let relative = package
                .import_media(&source)
                .map_err(|error| error.to_string())?;
            let base_name = if name.is_empty() {
                source
                    .file_stem()
                    .and_then(|stem| stem.to_str())
                    .unwrap_or("Media")
                    .to_string()
            } else {
                name.to_string()
            };
            let mut cue = Cue::new(kind, base_name).with_media(relative);
            if let Some(secs) = duration.or(probed) {
                cue.params.duration_sec = Some(secs.max(0.0));
            }
            if kind == CueKind::Text && !text.is_empty() {
                cue.params.text = Some(text.to_string());
            }
            cue
        } else {
            match kind_label.as_str() {
                "wait" | "chờ" => Cue::wait(
                    if name.is_empty() { "Chờ" } else { name },
                    duration.unwrap_or(5.0),
                ),
                "text" | "chữ" | "lời" => {
                    let body = if text.is_empty() { name } else { text };
                    if body.is_empty() {
                        continue;
                    }
                    Cue::text(if name.is_empty() { body } else { name }, body)
                }
                "note" | "ghi chú" => {
                    let mut cue = Cue::note(if name.is_empty() { "Ghi chú" } else { name });
                    cue.notes = if text.is_empty() {
                        name.to_string()
                    } else {
                        text.to_string()
                    };
                    cue
                }
                "stop" | "dừng" => {
                    Cue::new(CueKind::Stop, if name.is_empty() { "Dừng" } else { name })
                }
                "" => continue,
                other => return Err(format!("Loại cue chưa hỗ trợ trong CSV: {other}")),
            }
        };

        let cue_id = engine
            .add_cue(&target, cue, None)
            .ok_or_else(|| "Không thêm được cue từ CSV.".to_string())?;
        last_cue = Some(cue_id);
        imported += 1;
    }

    if imported == 0 {
        return Err("CSV không có dòng cue hợp lệ.".to_string());
    }
    if let Some(cue_id) = last_cue {
        engine.select(&cue_id);
    }
    sync_preload(&engine);
    let mut view = respond(&engine, now);
    view.last_event = format!("Đã import {imported} cue từ CSV.");
    Ok(view)
}

/// Minimal RFC-4180-ish CSV parser: quotes, escaped quotes and CRLF.
fn parse_csv(content: &str) -> Vec<Vec<String>> {
    let mut rows = Vec::new();
    let mut row = Vec::new();
    let mut cell = String::new();
    let mut quoted = false;
    let mut chars = content.chars().peekable();
    while let Some(ch) = chars.next() {
        match ch {
            '"' if quoted && chars.peek() == Some(&'"') => {
                cell.push('"');
                chars.next();
            }
            '"' => quoted = !quoted,
            ',' if !quoted => {
                row.push(cell.trim().to_string());
                cell.clear();
            }
            '\n' if !quoted => {
                row.push(cell.trim_end_matches('\r').trim().to_string());
                cell.clear();
                if !row.is_empty() {
                    rows.push(std::mem::take(&mut row));
                }
            }
            '\r' if !quoted => {}
            _ => cell.push(ch),
        }
    }
    if !cell.is_empty() || !row.is_empty() {
        row.push(cell.trim().to_string());
        rows.push(row);
    }
    rows
}

/// Export a printable run-sheet PDF for the MC and backstage crew.
///
/// The sheet lists every act and cue with its kind, length and notes. We embed
/// a system TrueType font so Vietnamese names and lyrics print correctly.
pub fn export_run_sheet(path: String) -> Result<String, String> {
    let target = PathBuf::from(path.trim());
    if target.as_os_str().is_empty() {
        return Err("Chưa chọn đường dẫn PDF.".to_string());
    }
    if let Some(parent) = target.parent() {
        if !parent.as_os_str().is_empty() {
            std::fs::create_dir_all(parent).map_err(|error| error.to_string())?;
        }
    }
    let engine = lock_engine();
    write_run_sheet(engine.show(), &target)?;
    Ok(target.to_string_lossy().into_owned())
}

fn write_run_sheet(show: &Show, target: &std::path::Path) -> Result<(), String> {
    use genpdf::style::Style;
    use genpdf::{elements, Element};

    let (act_count, cue_count, total_secs) =
        show.acts
            .iter()
            .fold((0usize, 0usize, 0.0f64), |(acts, cues, secs), act| {
                let act_secs: f64 = act.cues.iter().map(Cue::duration_secs).sum();
                (acts + 1, cues + act.cues.len(), secs + act_secs)
            });

    let mut doc = genpdf::Document::new(load_run_sheet_fonts()?);
    doc.set_title(format!("Run sheet · {}", show.name));
    doc.set_font_size(10);
    doc.set_line_spacing(1.25);
    let mut decorator = genpdf::SimplePageDecorator::new();
    decorator.set_margins(14);
    decorator.set_header(|page| {
        elements::Paragraph::new(format!("ActDeck · run sheet · trang {page}"))
            .styled(Style::new().with_font_size(8))
    });
    doc.set_page_decorator(decorator);

    doc.push(
        elements::Paragraph::new(show.name.clone()).styled(Style::new().bold().with_font_size(22)),
    );
    doc.push(
        elements::Paragraph::new(format!(
            "{act_count} tiết mục · {cue_count} cue · khoảng {} phút",
            (total_secs / 60.0).ceil() as u32
        ))
        .styled(Style::new().italic().with_font_size(10)),
    );
    doc.push(elements::Break::new(1));

    for (act_index, act) in show.acts.iter().enumerate() {
        doc.push(
            elements::Paragraph::new(format!("{}. {}", act_index + 1, act.name))
                .styled(Style::new().bold().with_font_size(14)),
        );
        if !act.notes.trim().is_empty() {
            doc.push(
                elements::Paragraph::new(act.notes.clone())
                    .styled(Style::new().italic().with_font_size(9)),
            );
        }
        doc.push(elements::Break::new(0.5));

        let mut table = elements::TableLayout::new(vec![1, 5, 2, 2, 6]);
        table.set_cell_decorator(elements::FrameCellDecorator::new(true, true, false));
        table
            .row()
            .element(cell("#", true))
            .element(cell("Cue", true))
            .element(cell("Loại", true))
            .element(cell("Dài", true))
            .element(cell("Ghi chú", true))
            .push()
            .map_err(|error| error.to_string())?;

        for (cue_index, cue) in act.cues.iter().enumerate() {
            let mut note = cue.notes.trim().to_string();
            if note.is_empty() {
                note = match cue.kind {
                    CueKind::Group => cue
                        .params
                        .group
                        .iter()
                        .filter_map(|id| show.find_cue(id))
                        .map(|member| member.name.as_str())
                        .collect::<Vec<_>>()
                        .join(", "),
                    _ => cue
                        .params
                        .text
                        .as_deref()
                        .unwrap_or("")
                        .replace('\n', " / "),
                };
            }
            table
                .row()
                .element(cell(&(cue_index + 1).to_string(), false))
                .element(cell(&cue.name, false))
                .element(cell(cue.kind.label(), false))
                .element(cell(&format_secs(cue.duration_secs()), false))
                .element(cell(&note, false))
                .push()
                .map_err(|error| error.to_string())?;
        }
        doc.push(table);
        doc.push(elements::Break::new(1));
    }

    doc.render_to_file(target)
        .map_err(|error| format!("Không ghi được PDF: {error}"))?;
    Ok(())
}

fn cell(text: &str, header: bool) -> impl genpdf::Element {
    use genpdf::Element;
    let style = if header {
        genpdf::style::Style::new().bold()
    } else {
        genpdf::style::Style::new()
    };
    genpdf::elements::Paragraph::new(text.to_string()).styled(style)
}

fn format_secs(secs: f64) -> String {
    let total = secs.max(0.0).round() as u64;
    format!("{}:{:02}", total / 60, total % 60)
}

/// Load a TrueType family with Vietnamese coverage from the operating system.
fn load_run_sheet_fonts() -> Result<genpdf::fonts::FontFamily<genpdf::fonts::FontData>, String> {
    let candidates: &[(&str, &str, &str, &str)] = &[
        (
            r"C:\Windows\Fonts\arial.ttf",
            r"C:\Windows\Fonts\arialbd.ttf",
            r"C:\Windows\Fonts\ariali.ttf",
            r"C:\Windows\Fonts\arialbi.ttf",
        ),
        (
            "/System/Library/Fonts/Supplemental/Arial.ttf",
            "/System/Library/Fonts/Supplemental/Arial Bold.ttf",
            "/System/Library/Fonts/Supplemental/Arial Italic.ttf",
            "/System/Library/Fonts/Supplemental/Arial Bold Italic.ttf",
        ),
        (
            "/usr/share/fonts/truetype/dejavu/DejaVuSans.ttf",
            "/usr/share/fonts/truetype/dejavu/DejaVuSans-Bold.ttf",
            "/usr/share/fonts/truetype/dejavu/DejaVuSans-Oblique.ttf",
            "/usr/share/fonts/truetype/dejavu/DejaVuSans-BoldOblique.ttf",
        ),
        (
            "/usr/share/fonts/truetype/liberation/LiberationSans-Regular.ttf",
            "/usr/share/fonts/truetype/liberation/LiberationSans-Bold.ttf",
            "/usr/share/fonts/truetype/liberation/LiberationSans-Italic.ttf",
            "/usr/share/fonts/truetype/liberation/LiberationSans-BoldItalic.ttf",
        ),
    ];
    for (regular, bold, italic, bold_italic) in candidates {
        if !std::path::Path::new(regular).is_file() {
            continue;
        }
        let load =
            |path: &str| genpdf::fonts::FontData::load(path, None).map_err(|e| e.to_string());
        let regular = load(regular)?;
        let bold = load(bold).unwrap_or_else(|_| regular.clone());
        let italic = load(italic).unwrap_or_else(|_| regular.clone());
        let bold_italic = load(bold_italic).unwrap_or_else(|_| bold.clone());
        return Ok(genpdf::fonts::FontFamily {
            regular,
            bold,
            italic,
            bold_italic,
        });
    }
    Err("Không tìm thấy font hệ thống để xuất PDF.".to_string())
}

/// Fields the inspector can edit on an existing cue.
pub struct CueEditView {
    pub name: String,
    pub volume: f64,
    pub fade_in: f64,
    pub fade_out: f64,
    pub start_sec: f64,
    pub end_sec: Option<f64>,
    /// Length of wait/text/image cues. `None` keeps the current value.
    pub duration_sec: Option<f64>,
    pub looped: bool,
    pub notes: String,
    pub text: Option<String>,
    pub hotkey: Option<String>,
    /// Fade other audio out over this many seconds when the cue starts.
    pub crossfade_sec: f64,
    /// Lower other audio while this cue plays.
    pub duck_others: bool,
    pub duck_level: f64,
    /// Render text as a lower-third bar.
    pub lower_third: bool,
    /// Child cues for a group.
    pub group: Vec<String>,
    /// `manual` or `auto_continue`.
    pub trigger_mode: String,
    /// Seconds to wait before auto-continuing.
    pub trigger_delay_sec: f64,
    /// `none` or `auto_follow`.
    pub follow_mode: String,
    /// Seconds to wait after the cue finishes before auto-following.
    pub follow_delay_sec: f64,
}

/// Apply inspector edits to a cue. Blank name/notes are ignored or cleared as
/// appropriate; the change is picked up by the next autosave.
pub fn update_cue(cue_id: String, edit: CueEditView) -> SnapshotView {
    let now = now_ms();
    let mut engine = lock_engine();
    if let Some(cue) = engine.show_mut().find_cue_mut(&cue_id) {
        let name = edit.name.trim();
        if !name.is_empty() {
            cue.name = name.to_string();
        }
        cue.params.volume = edit.volume.clamp(0.0, 1.0);
        cue.params.fade_in = edit.fade_in.max(0.0);
        cue.params.fade_out = edit.fade_out.max(0.0);
        cue.params.start_sec = edit.start_sec.max(0.0);
        cue.params.end_sec = edit.end_sec.filter(|end| *end > cue.params.start_sec);
        if cue.params.end_sec.is_some() {
            // Trimming replaces the probed estimate so duration follows the trim.
            cue.params.duration_sec = None;
        } else if cue.params.duration_sec.is_none()
            && matches!(cue.kind, CueKind::Audio | CueKind::Video)
        {
            // Trim was cleared: probe again so the cue keeps its real length
            // instead of falling back to the short kind default.
            if let Some(media) = cue.media.as_deref() {
                if let Ok(Some(secs)) = actdeck_media::probe_duration(resolve_media(media)) {
                    cue.params.duration_sec = Some(secs.max(0.0));
                }
            }
        }
        if matches!(cue.kind, CueKind::Wait | CueKind::Text | CueKind::Image) {
            if let Some(secs) = edit.duration_sec {
                cue.params.duration_sec = Some(secs.clamp(0.0, 86_400.0));
            }
        }
        cue.params.looped = edit.looped;
        cue.notes = edit.notes;
        cue.params.text = edit.text.filter(|text| !text.trim().is_empty());
        cue.trigger.hotkey = edit
            .hotkey
            .map(|key| key.trim().to_ascii_uppercase())
            .filter(|key| !key.is_empty());
        cue.params.crossfade_sec = edit.crossfade_sec.clamp(0.0, 30.0);
        cue.params.duck_others = edit.duck_others;
        cue.params.duck_level = edit.duck_level.clamp(0.0, 1.0);
        cue.params.lower_third = edit.lower_third;
        cue.trigger.mode = if edit.trigger_mode == "auto_continue" {
            TriggerMode::AutoContinue
        } else {
            TriggerMode::Manual
        };
        cue.trigger.delay = edit.trigger_delay_sec.clamp(0.0, 86_400.0);
        cue.follow_up.mode = if edit.follow_mode == "auto_follow" {
            FollowMode::AutoFollow
        } else {
            FollowMode::None
        };
        cue.follow_up.delay = edit.follow_delay_sec.clamp(0.0, 86_400.0);
        if cue.kind == CueKind::Group {
            let self_id = cue.id.clone();
            cue.params.group = edit
                .group
                .into_iter()
                .filter(|id| !id.is_empty() && id != &self_id)
                .collect();
        }
    }
    sync_preload(&engine);
    respond(&engine, now)
}

/// Delete one cue from the show.
pub fn delete_cue(cue_id: String) -> SnapshotView {
    let now = now_ms();
    let mut engine = lock_engine();
    engine.delete_cue(&cue_id);
    sync_audio(&mut engine, now);
    sync_preload(&engine);
    respond(&engine, now)
}

/// Add an empty deck page. Returns the updated snapshot.
pub fn add_deck_page(name: String) -> SnapshotView {
    let now = now_ms();
    let mut engine = lock_engine();
    engine.add_deck_page(name);
    respond(&engine, now)
}

/// Rename a deck page.
pub fn rename_deck_page(page_id: String, name: String) -> SnapshotView {
    let now = now_ms();
    let mut engine = lock_engine();
    engine.rename_deck_page(&page_id, name);
    respond(&engine, now)
}

/// Delete a deck page (the last page is kept).
pub fn delete_deck_page(page_id: String) -> SnapshotView {
    let now = now_ms();
    let mut engine = lock_engine();
    engine.delete_deck_page(&page_id);
    respond(&engine, now)
}

/// Create or update a deck pad. `pad_id` empty creates a new pad.
pub fn set_pad(
    page_id: String,
    pad_id: Option<String>,
    label: String,
    cue_id: Option<String>,
) -> SnapshotView {
    let now = now_ms();
    let mut engine = lock_engine();
    engine.set_pad(
        &page_id,
        pad_id.as_deref().filter(|id| !id.is_empty()),
        &label,
        cue_id.as_deref().filter(|id| !id.is_empty()),
    );
    respond(&engine, now)
}

/// Remove a pad from the deck.
pub fn delete_pad(pad_id: String) -> SnapshotView {
    let now = now_ms();
    let mut engine = lock_engine();
    engine.delete_pad(&pad_id);
    respond(&engine, now)
}

/// Result of the preflight audio test tone.
pub struct AudioTestView {
    pub ok: bool,
    pub device: String,
    pub message: String,
    /// Time from the request to the source being queued on the audio thread.
    pub latency_ms: f64,
    /// Approximate device buffer latency.
    pub buffer_ms: f64,
}

/// Play a short 440 Hz tone so the operator can confirm the output path, and
/// report the device name plus measured queue and buffer latency.
pub fn test_audio_tone() -> AudioTestView {
    let before = AUDIO.status();
    if !before.available {
        return AudioTestView {
            ok: false,
            device: before.device,
            message: before
                .error
                .unwrap_or_else(|| "Chưa mở được thiết bị âm thanh.".to_string()),
            latency_ms: 0.0,
            buffer_ms: before.buffer_ms,
        };
    }

    let queued = AUDIO.test_tone();
    // Let the audio thread pick the tone up before reading the measurement.
    std::thread::sleep(std::time::Duration::from_millis(150));
    let after = AUDIO.status();
    let ok = queued && after.available && after.error.is_none();
    let message = if ok {
        format!(
            "Đã phát thử 440 Hz. Trễ xếp hàng {:.0} ms + buffer {:.0} ms.",
            after.start_latency_ms, after.buffer_ms
        )
    } else {
        after
            .error
            .unwrap_or_else(|| "Không phát được tiếng thử.".to_string())
    };
    AudioTestView {
        ok,
        device: after.device,
        message,
        latency_ms: after.start_latency_ms,
        buffer_ms: after.buffer_ms,
    }
}

/// Save the current show into an `.actdeck` package directory.
pub fn save_show(path: String) -> Result<SnapshotView, String> {
    let now = now_ms();
    let engine = lock_engine();
    // Media in the package is relative to its root; when saving elsewhere,
    // bring the files along so the new package is self-contained.
    let source_root = SHOW_ROOT
        .lock()
        .unwrap_or_else(|poisoned| poisoned.into_inner())
        .clone()
        .or_else(|| std::env::current_dir().ok())
        .unwrap_or_default();
    let package = ShowPackage::create(&path, engine.show()).map_err(|error| error.to_string())?;
    package
        .import_missing_media(&source_root, engine.show())
        .map_err(|error| error.to_string())?;
    *SHOW_ROOT
        .lock()
        .unwrap_or_else(|poisoned| poisoned.into_inner()) = Some(PathBuf::from(&path));
    *PRELOAD_KEY
        .lock()
        .unwrap_or_else(|poisoned| poisoned.into_inner()) = None;
    sync_preload(&engine);
    Ok(respond(&engine, now))
}

/// Load a show from an `.actdeck` package directory.
pub fn load_show(path: String) -> Result<SnapshotView, String> {
    let now = now_ms();
    let package = ShowPackage::open(&path).map_err(|error| error.to_string())?;
    let show = package.load().map_err(|error| error.to_string())?;

    AUDIO.stop_all();
    clear_attempted();
    clear_probed();
    *SHOW_ROOT
        .lock()
        .unwrap_or_else(|poisoned| poisoned.into_inner()) = Some(package.root().to_path_buf());

    let mut engine = lock_engine();
    *engine = Engine::new(show);
    *PRELOAD_KEY
        .lock()
        .unwrap_or_else(|poisoned| poisoned.into_inner()) = None;
    sync_preload(&engine);
    Ok(respond(&engine, now))
}

/// Resolve a media path from the show against the package root.
fn resolve_media(media: &str) -> PathBuf {
    let path = PathBuf::from(media);
    if path.is_absolute() {
        return path;
    }
    let root = SHOW_ROOT
        .lock()
        .unwrap_or_else(|poisoned| poisoned.into_inner())
        .clone();
    match root {
        Some(root) => root.join(path),
        None => path,
    }
}

fn clear_attempted() {
    AUDIO_ATTEMPTED
        .lock()
        .unwrap_or_else(|poisoned| poisoned.into_inner())
        .clear();
}

fn clear_probed() {
    PROBED_DURATION
        .lock()
        .unwrap_or_else(|poisoned| poisoned.into_inner())
        .clear();
}

/// Replace the configured estimate with the real duration for playing video
/// cues. Audio durations are handled while starting the audio voice.
fn sync_probed_durations(engine: &mut Engine) {
    let active = engine.playing_ids();
    let keep: HashSet<&str> = active.iter().map(String::as_str).collect();
    let mut probed = PROBED_DURATION
        .lock()
        .unwrap_or_else(|poisoned| poisoned.into_inner());
    probed.retain(|id| keep.contains(id.as_str()));

    for id in &active {
        if probed.contains(id) {
            continue;
        }
        let Some(cue) = engine.show().find_cue(id) else {
            continue;
        };
        let media = cue.media.clone();
        let start_secs = cue.params.start_sec.max(0.0);
        let end_secs = cue.params.end_sec;
        let is_video = cue.kind == CueKind::Video;
        if !is_video {
            continue;
        }
        probed.insert(id.clone());

        let Some(media) = media else { continue };
        let path = resolve_media(&media);
        if !path.is_file() {
            continue;
        }
        let Ok(Some(full_secs)) = actdeck_media::probe_duration(&path) else {
            continue;
        };
        let duration = match end_secs {
            Some(end) => (end - start_secs).max(0.0),
            None => (full_secs - start_secs).max(0.0),
        };
        engine.set_playing_duration(id, duration);
    }
}

/// Keep the cue under the engine cursor decoded in RAM. Called after every
/// command that can move the cursor, so GO does not pay for file I/O or decoder
/// setup when the next cue is audio.
fn sync_preload(engine: &Engine) {
    let target = engine
        .next_cue_id()
        .and_then(|id| engine.show().find_cue(id))
        .filter(|cue| cue.kind == CueKind::Audio)
        .and_then(|cue| cue.media.as_deref())
        .map(|media| resolve_media(media).to_string_lossy().to_string());

    let mut current = PRELOAD_KEY
        .lock()
        .unwrap_or_else(|poisoned| poisoned.into_inner());
    if *current == target {
        return;
    }
    match &target {
        Some(path) => AUDIO.preload(path),
        None => AUDIO.clear_preload(),
    }
    *current = target;
}

struct PlayRequest {
    id: String,
    path: PathBuf,
    options: PlayOptions,
    crossfade_sec: f64,
}

/// Keep the audio thread in sync with the cue engine:
/// * start audio for cues that just became active,
/// * stop voices whose cue is no longer active,
/// * adopt the real media duration so the progress bar matches the sound.
///
/// While PANIC is active the engine already started a fade-out; syncing is
/// skipped so the fade is not cut short by an immediate stop.
fn sync_audio(engine: &mut Engine, now_ms: u32) {
    if engine.panic_active(now_ms) {
        return;
    }

    let active = engine.playing_ids();
    let keep: BTreeSet<String> = active.iter().cloned().collect();

    let mut attempted = AUDIO_ATTEMPTED
        .lock()
        .unwrap_or_else(|poisoned| poisoned.into_inner());
    attempted.retain(|id| keep.contains(id));

    let mut requests = Vec::new();
    for id in &active {
        if attempted.contains(id) {
            continue;
        }
        let Some(cue) = engine.show().find_cue(id) else {
            continue;
        };
        if cue.kind != CueKind::Audio {
            continue;
        }
        let Some(media) = cue.media.clone() else {
            continue;
        };

        attempted.insert(id.clone());
        let path = resolve_media(&media);
        if !path.is_file() {
            continue;
        }

        let start_secs = cue.params.start_sec.max(0.0);
        let probed = actdeck_media::probe_audio(&path)
            .ok()
            .and_then(|info| info.duration_secs);
        let duration_secs = cue
            .params
            .end_sec
            .map(|end| (end - start_secs).max(0.0))
            .or_else(|| probed.map(|seconds| (seconds - start_secs).max(0.0)));

        requests.push(PlayRequest {
            id: id.clone(),
            path,
            options: PlayOptions {
                volume: cue.params.volume,
                // A crossfade fades the new voice in even when the cue does
                // not set its own fade-in.
                fade_in_secs: if cue.params.fade_in > 0.0 {
                    cue.params.fade_in
                } else {
                    cue.params.crossfade_sec
                },
                fade_out_secs: cue.params.fade_out,
                start_secs,
                duration_secs,
                looped: cue.params.looped,
            },
            crossfade_sec: cue.params.crossfade_sec,
        });
    }
    drop(attempted);

    let mut crossfade: Option<(String, u64)> = None;
    for request in requests {
        if let Some(duration_secs) = request.options.duration_secs {
            engine.set_playing_duration(&request.id, duration_secs);
        }
        if request.crossfade_sec > 0.0 && crossfade.is_none() {
            crossfade = Some((
                request.id.clone(),
                (request.crossfade_sec * 1000.0).round() as u64,
            ));
        }
        AUDIO.play(&request.id, &request.path, request.options);
    }

    // A cue with crossfade fades every older voice instead of cutting it.
    if let Some((keep, duration_ms)) = crossfade {
        AUDIO.crossfade_except(&keep, duration_ms);
    }

    // Duck every other audio voice while a ducking cue is active. Sending the
    // absolute level every sync keeps the ramp stable (no compounding).
    let mut duck_level: Option<f64> = None;
    let mut exempt: BTreeSet<String> = BTreeSet::new();
    for id in &active {
        let Some(cue) = engine.show().find_cue(id) else {
            continue;
        };
        if cue.params.duck_others {
            exempt.insert(id.clone());
            duck_level = Some(duck_level.map_or(cue.params.duck_level, |level: f64| {
                level.min(cue.params.duck_level)
            }));
        }
    }
    let ducked: BTreeSet<String> = active
        .iter()
        .filter(|id| !exempt.contains(*id))
        .filter(|id| {
            engine
                .show()
                .find_cue(id)
                .map(|cue| cue.kind == CueKind::Audio)
                .unwrap_or(false)
        })
        .cloned()
        .collect();
    AUDIO.duck(&ducked, duck_level.unwrap_or(1.0));

    AUDIO.retain(&keep);
}

// ---------------------------------------------------------------------------
// DTOs for Flutter
// ---------------------------------------------------------------------------

pub struct SnapshotView {
    pub show_id: String,
    pub show_name: String,
    pub total_cues: u32,
    pub next_cue_id: Option<String>,
    pub next_cue_name: Option<String>,
    pub playing: Vec<String>,
    pub panic_active: bool,
    pub panic_fade_sec: f64,
    pub last_event: String,
    pub acts: Vec<ActView>,
    pub deck_pages: Vec<DeckPageView>,
    pub outputs: OutputsView,
    /// Audio device state for the operator preflight.
    pub audio_available: bool,
    pub audio_device: String,
    pub audio_error: Option<String>,
    pub audio_start_ms: f64,
    pub audio_buffer_ms: f64,
}

pub struct ActView {
    pub id: String,
    pub name: String,
    pub notes: String,
    pub estimated_minutes: u32,
    pub cues: Vec<CueView>,
}

/// Pairing information for the phone remote, shown as URL + QR code.
pub struct RemoteInfoView {
    pub active: bool,
    pub url: String,
    pub token: String,
    pub host: String,
    pub port: u32,
    pub error: Option<String>,
}

pub struct CueView {
    pub id: String,
    pub name: String,
    pub kind: String,
    pub kind_label: String,
    pub color: String,
    pub state: String,
    pub state_label: String,
    pub duration_secs: f64,
    pub elapsed_secs: f64,
    pub remaining_secs: f64,
    pub media: Option<String>,
    /// Absolute path resolved against the show package, ready for the UI to
    /// hand to media_kit / `Image.file`.
    pub media_path: Option<String>,
    pub hotkey: Option<String>,
    pub notes: String,
    pub text: Option<String>,
    pub volume: f64,
    pub fade_in: f64,
    pub fade_out: f64,
    pub start_sec: f64,
    pub end_sec: Option<f64>,
    pub looped: bool,
    pub crossfade_sec: f64,
    pub duck_others: bool,
    pub duck_level: f64,
    pub lower_third: bool,
    pub group: Vec<String>,
    pub group_names: Vec<String>,
    pub lyrics: Vec<String>,
    pub lyric_index: i32,
    pub trigger_label: String,
    pub trigger_mode: String,
    pub trigger_delay_sec: f64,
    pub follow_mode: String,
    pub follow_delay_sec: f64,
    pub is_next: bool,
}

pub struct DeckPageView {
    pub id: String,
    pub name: String,
    pub pads: Vec<PadView>,
}

pub struct PadView {
    pub id: String,
    pub label: String,
    pub key: Option<String>,
    pub color: String,
    pub cue_id: Option<String>,
    pub cue_name: String,
    pub is_playing: bool,
}

pub struct OutputsView {
    pub audio_device: String,
    pub screens: Vec<ScreenView>,
}

pub struct ScreenView {
    pub role: String,
    pub display: i32,
    pub display_id: Option<String>,
}

fn snapshot_view(engine: &Engine, now_ms: u32) -> SnapshotView {
    let snapshot: EngineSnapshot = engine.snapshot(now_ms);
    let audio = AUDIO.status();
    SnapshotView {
        show_id: snapshot.show_id,
        show_name: snapshot.show_name,
        total_cues: snapshot.total_cues,
        next_cue_id: snapshot.next_cue_id,
        next_cue_name: snapshot.next_cue_name,
        playing: snapshot.playing,
        panic_active: snapshot.panic_active,
        panic_fade_sec: snapshot.panic_fade_sec,
        last_event: snapshot.last_event,
        acts: snapshot.acts.into_iter().map(act_view).collect(),
        deck_pages: snapshot.deck_pages.into_iter().map(deck_view).collect(),
        outputs: OutputsView {
            audio_device: snapshot.outputs.audio_device,
            screens: snapshot
                .outputs
                .screens
                .into_iter()
                .map(|screen| ScreenView {
                    role: screen.role,
                    display: screen.display,
                    display_id: screen.display_id,
                })
                .collect(),
        },
        audio_available: audio.available,
        audio_device: audio.device,
        audio_error: audio.error,
        audio_start_ms: audio.start_latency_ms,
        audio_buffer_ms: audio.buffer_ms,
    }
}

fn act_view(act: CoreActSnapshot) -> ActView {
    ActView {
        id: act.id,
        name: act.name,
        notes: act.notes,
        estimated_minutes: act.estimated_minutes,
        cues: act.cues.into_iter().map(cue_view).collect(),
    }
}

fn cue_view(cue: CoreCueSnapshot) -> CueView {
    CueView {
        id: cue.id,
        name: cue.name,
        kind: cue.kind,
        kind_label: cue.kind_label,
        color: cue.color,
        state: cue.state,
        state_label: cue.state_label,
        duration_secs: cue.duration_secs,
        elapsed_secs: cue.elapsed_secs,
        remaining_secs: cue.remaining_secs,
        media_path: cue
            .media
            .as_deref()
            .map(|media| resolve_media(media).to_string_lossy().to_string()),
        media: cue.media,
        hotkey: cue.hotkey,
        notes: cue.notes,
        text: cue.text,
        volume: cue.volume,
        fade_in: cue.fade_in,
        fade_out: cue.fade_out,
        start_sec: cue.start_sec,
        end_sec: cue.end_sec,
        looped: cue.looped,
        crossfade_sec: cue.crossfade_sec,
        duck_others: cue.duck_others,
        duck_level: cue.duck_level,
        lower_third: cue.lower_third,
        group: cue.group,
        group_names: cue.group_names,
        lyrics: cue.lyrics,
        lyric_index: cue.lyric_index,
        trigger_label: cue.trigger_label,
        trigger_mode: cue.trigger_mode,
        trigger_delay_sec: cue.trigger_delay_sec,
        follow_mode: cue.follow_mode,
        follow_delay_sec: cue.follow_delay_sec,
        is_next: cue.is_next,
    }
}

fn deck_view(page: CoreDeckPageSnapshot) -> DeckPageView {
    DeckPageView {
        id: page.id,
        name: page.name,
        pads: page.pads.into_iter().map(pad_view).collect(),
    }
}

fn pad_view(pad: CorePadSnapshot) -> PadView {
    PadView {
        id: pad.id,
        label: pad.label,
        key: pad.key,
        color: pad.color,
        cue_id: pad.cue_id,
        cue_name: pad.cue_name,
        is_playing: pad.is_playing,
    }
}

#[cfg(test)]
mod remote_tests {
    //! The remote path end-to-end: a real server on loopback, a real HTTP
    //! command, and the shared engine plus its WebSocket state mirror.

    use super::*;
    use std::io::{Read, Write};
    use std::time::Duration;

    fn http(port: u16, method: &str, path: &str, body: Option<&str>) -> String {
        let mut stream = std::net::TcpStream::connect(("127.0.0.1", port)).unwrap();
        stream
            .set_read_timeout(Some(Duration::from_secs(5)))
            .unwrap();
        let body = body.unwrap_or_default();
        let request = format!(
            "{method} {path} HTTP/1.1\r\nHost: 127.0.0.1\r\nConnection: close\r\n\
             Content-Type: application/json\r\nContent-Length: {}\r\n\r\n{body}",
            body.len()
        );
        stream.write_all(request.as_bytes()).unwrap();
        let mut response = String::new();
        stream.read_to_string(&mut response).unwrap();
        response
    }

    #[test]
    fn remote_drives_the_engine_and_mirrors_state() {
        start_demo();
        let info = remote_start();
        assert!(info.active, "remote failed to start: {:?}", info.error);
        assert!(!info.host.is_empty());
        assert!(info.url.contains(&format!(":{}", info.port)));
        let port = info.port as u16;
        let token = info.token.clone();

        // The pairing page is public; the API is not.
        assert!(http(port, "GET", "/", None).contains("ActDeck Remote"));
        assert!(http(port, "GET", "/api/state", None).contains("401"));

        let state = http(port, "GET", &format!("/api/state?token={token}"), None);
        assert!(state.contains(" 200 "), "unexpected: {state}");
        assert!(state.contains("show_name"));

        // A phone command goes through the pump thread into the same engine.
        let before = snapshot().next_cue_id;
        let accepted = http(
            port,
            "POST",
            &format!("/api/command?token={token}"),
            Some(r#"{"type":"go"}"#),
        );
        assert!(accepted.contains(" 200 "), "unexpected: {accepted}");

        let mut after = before.clone();
        for _ in 0..100 {
            std::thread::sleep(Duration::from_millis(20));
            after = snapshot().next_cue_id;
            if after != before {
                break;
            }
        }
        assert_ne!(after, before, "GO from the remote did not advance the cue");

        // The same cursor is visible to the phone.
        let state = http(port, "GET", &format!("/api/state?token={token}"), None);
        let cursor = after.expect("cursor after GO");
        assert!(
            state.contains(&cursor),
            "phone state does not mirror the new cursor: {state}"
        );

        // PANIC is always reachable, and the port closes cleanly on stop.
        let panic = http(
            port,
            "POST",
            &format!("/api/command?token={token}"),
            Some(r#"{"type":"panic"}"#),
        );
        assert!(panic.contains(" 200 "));
        std::thread::sleep(Duration::from_millis(100));
        assert!(
            snapshot().panic_active,
            "PANIC from the remote did not reach the engine"
        );

        remote_stop();
        assert!(!remote_info().active);
        assert!(
            std::net::TcpStream::connect(("127.0.0.1", port)).is_err(),
            "the port is still open after remote_stop"
        );
    }

    #[test]
    fn run_sheet_durations_are_mm_ss() {
        assert_eq!(format_secs(0.0), "0:00");
        assert_eq!(format_secs(65.4), "1:05");
    }

    #[test]
    fn csv_parser_handles_quotes_and_crlf() {
        let rows = parse_csv("act,name\r\n\"Act, 1\",\"Hello \"\"world\"\"\"\r\n");
        assert_eq!(rows.len(), 2);
        assert_eq!(rows[0], vec!["act", "name"]);
        assert_eq!(rows[1], vec!["Act, 1", "Hello \"world\""]);
    }

    #[test]
    fn run_sheet_pdf_is_written_when_a_system_font_exists() {
        if load_run_sheet_fonts().is_err() {
            return;
        }
        let path = std::env::temp_dir().join(format!(
            "actdeck-runsheet-{}-{:?}.pdf",
            std::process::id(),
            std::thread::current().id()
        ));
        write_run_sheet(&Show::demo(), &path).expect("write run-sheet PDF");
        let bytes = std::fs::read(&path).expect("read run-sheet PDF");
        assert!(bytes.len() > 1000, "PDF looks empty: {} bytes", bytes.len());
        assert_eq!(&bytes[..5], b"%PDF-");
        let _ = std::fs::remove_file(path);
    }
}
