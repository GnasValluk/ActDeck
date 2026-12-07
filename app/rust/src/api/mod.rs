//! FFI API used by the Flutter app.
//!
//! The engine is a process-wide singleton: UI commands mutate it and receive a
//! complete snapshot to render. Keeping the API command/snapshot based avoids
//! exposing Rust lifetimes and opaque handles to Dart.

use std::collections::{BTreeSet, HashMap, HashSet};
use std::path::PathBuf;
use std::sync::{LazyLock, Mutex, MutexGuard};
use std::time::Instant;

use actdeck_audio::{AudioEngine, PlayOptions};
use actdeck_core::{
    ActSnapshot as CoreActSnapshot, CueKind, CueSnapshot as CoreCueSnapshot,
    DeckPageSnapshot as CoreDeckPageSnapshot, Engine, EngineSnapshot,
    PadSnapshot as CorePadSnapshot, Show,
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
    snapshot_view(&engine, now_ms())
}

/// Current state of the show.
pub fn snapshot() -> SnapshotView {
    let engine = lock_engine();
    snapshot_view(&engine, now_ms())
}

/// Run the cue under the cursor.
pub fn go() -> SnapshotView {
    let now = now_ms();
    let mut engine = lock_engine();
    engine.go(now);
    sync_audio(&mut engine, now);
    sync_probed_durations(&mut engine);
    sync_preload(&engine);
    snapshot_view(&engine, now)
}

/// Finish cues / trigger auto cues. Call this from a periodic UI timer.
pub fn tick() -> SnapshotView {
    let now = now_ms();
    let mut engine = lock_engine();
    engine.tick(now);
    sync_audio(&mut engine, now);
    sync_probed_durations(&mut engine);
    sync_preload(&engine);
    snapshot_view(&engine, now)
}

/// Select the next cue without playing it.
pub fn next_cue() -> SnapshotView {
    let now = now_ms();
    let mut engine = lock_engine();
    engine.next();
    sync_preload(&engine);
    snapshot_view(&engine, now)
}

/// Select the previous cue without playing it.
pub fn previous_cue() -> SnapshotView {
    let now = now_ms();
    let mut engine = lock_engine();
    engine.previous();
    sync_preload(&engine);
    snapshot_view(&engine, now)
}

/// Jump to a cue.
pub fn select_cue(cue_id: String) -> SnapshotView {
    let now = now_ms();
    let mut engine = lock_engine();
    engine.select(&cue_id);
    sync_preload(&engine);
    snapshot_view(&engine, now)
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
    snapshot_view(&engine, now)
}

/// Stop every running cue immediately (PANIC). Audio fades out over the show's
/// configured panic fade instead of cutting with a click.
pub fn panic_all() -> SnapshotView {
    let now = now_ms();
    let mut engine = lock_engine();
    engine.panic(now);
    let fade_ms = (engine.show().panic_fade_sec * 1000.0).max(0.0) as u64;
    AUDIO.fade_out_all(fade_ms);
    clear_attempted();
    snapshot_view(&engine, now)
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
    Ok(snapshot_view(&engine, now))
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
    Ok(snapshot_view(&engine, now))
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
                fade_in_secs: cue.params.fade_in,
                fade_out_secs: cue.params.fade_out,
                start_secs,
                duration_secs,
                looped: cue.params.looped,
            },
        });
    }
    drop(attempted);

    for request in requests {
        if let Some(duration_secs) = request.options.duration_secs {
            engine.set_playing_duration(&request.id, duration_secs);
        }
        AUDIO.play(&request.id, &request.path, request.options);
    }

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
    pub looped: bool,
    pub trigger_label: String,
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
        looped: cue.looped,
        trigger_label: cue.trigger_label,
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
