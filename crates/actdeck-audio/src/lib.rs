//! Audio primitives and the real playback backend for ActDeck.
//!
//! The deterministic parts (fade envelopes, mixing, backend abstraction) stay
//! free of OS dependencies so the core engine remains testable. The real
//! backend is built on [`rodio`] (cpal + symphonia) and runs on its own thread:
//! the UI thread only sends small commands over a channel, so a blocked audio
//! device can never freeze the cue engine or the Flutter UI.

use std::collections::{BTreeMap, BTreeSet, HashMap};
use std::path::{Path, PathBuf};
use std::sync::atomic::{AtomicBool, Ordering};
use std::sync::mpsc::{self, Receiver, RecvTimeoutError, Sender};
use std::sync::{Arc, Mutex};
use std::thread;
use std::time::{Duration, Instant};

use rodio::cpal::traits::{DeviceTrait, HostTrait};
use rodio::{DeviceSinkBuilder, MixerDeviceSink, Player, Source};
use thiserror::Error;

#[derive(Debug, Error, Clone, PartialEq, Eq)]
pub enum AudioError {
    #[error("không mở được thiết bị âm thanh: {0}")]
    Device(String),
    #[error("không tìm thấy file media: {0}")]
    MissingMedia(String),
    #[error("định dạng media không hỗ trợ: {0}")]
    UnsupportedFormat(String),
}

#[derive(Debug, Clone, Copy, PartialEq, Eq, Default)]
pub enum FadeCurve {
    #[default]
    Linear,
    EqualPower,
}

/// Gain for a 0..1 progress value.
pub fn gain_at(curve: FadeCurve, progress: f64) -> f64 {
    let t = progress.clamp(0.0, 1.0);
    match curve {
        FadeCurve::Linear => t,
        FadeCurve::EqualPower => (t * std::f64::consts::FRAC_PI_2).sin(),
    }
}

/// Time-based fade from `from` to `to`.
#[derive(Debug, Clone, PartialEq)]
pub struct FadeEnvelope {
    pub duration_ms: u32,
    pub elapsed_ms: u32,
    pub from: f64,
    pub to: f64,
    pub curve: FadeCurve,
}

impl FadeEnvelope {
    pub fn new(duration_ms: u32, from: f64, to: f64, curve: FadeCurve) -> Self {
        Self {
            duration_ms,
            elapsed_ms: 0,
            from,
            to,
            curve,
        }
    }

    pub fn fade_out(duration_ms: u32) -> Self {
        Self::new(duration_ms, 1.0, 0.0, FadeCurve::EqualPower)
    }

    pub fn progress(&self) -> f64 {
        if self.duration_ms == 0 {
            1.0
        } else {
            (self.elapsed_ms as f64 / self.duration_ms as f64).clamp(0.0, 1.0)
        }
    }

    /// Current gain value.
    pub fn value(&self) -> f64 {
        let shape = gain_at(self.curve, self.progress());
        self.from + (self.to - self.from) * shape
    }

    pub fn advance(&mut self, delta_ms: u32) {
        self.elapsed_ms = self
            .elapsed_ms
            .saturating_add(delta_ms)
            .min(self.duration_ms);
    }

    pub fn is_finished(&self) -> bool {
        self.elapsed_ms >= self.duration_ms
    }
}

/// Additive mixer for f32 samples.
pub fn mix(sources: &[&[f32]], gains: &[f64], frames: usize) -> Vec<f32> {
    let mut out = vec![0.0_f32; frames];
    for (source, gain) in sources.iter().zip(gains.iter()) {
        if source.is_empty() {
            continue;
        }
        for (frame, sample) in source.iter().cycle().take(frames).enumerate() {
            out[frame] += *sample * *gain as f32;
        }
    }
    for sample in &mut out {
        *sample = sample.clamp(-1.0, 1.0);
    }
    out
}

/// Playback commands the engine can send to a real backend.
pub trait AudioBackend {
    fn play(&mut self, id: &str, source: &str, volume: f64) -> Result<(), AudioError>;
    fn stop(&mut self, id: &str);
    fn set_volume(&mut self, id: &str, volume: f64);
    fn is_playing(&self, id: &str) -> bool;
    fn stop_all(&mut self);
    fn active_ids(&self) -> Vec<String>;
}

/// In-memory backend used by tests and by the app before audio is wired up.
#[derive(Debug, Default)]
pub struct NullBackend {
    playing: BTreeMap<String, (String, f64)>,
}

impl AudioBackend for NullBackend {
    fn play(&mut self, id: &str, source: &str, volume: f64) -> Result<(), AudioError> {
        self.playing
            .insert(id.to_string(), (source.to_string(), volume.clamp(0.0, 1.0)));
        Ok(())
    }

    fn stop(&mut self, id: &str) {
        self.playing.remove(id);
    }

    fn set_volume(&mut self, id: &str, volume: f64) {
        if let Some((_, current)) = self.playing.get_mut(id) {
            *current = volume.clamp(0.0, 1.0);
        }
    }

    fn is_playing(&self, id: &str) -> bool {
        self.playing.contains_key(id)
    }

    fn stop_all(&mut self) {
        self.playing.clear();
    }

    fn active_ids(&self) -> Vec<String> {
        self.playing.keys().cloned().collect()
    }
}

// ---------------------------------------------------------------------------
// Real backend
// ---------------------------------------------------------------------------

/// Options for one playback request.
#[derive(Debug, Clone, PartialEq)]
pub struct PlayOptions {
    /// Linear volume in the 0..1 range.
    pub volume: f64,
    pub fade_in_secs: f64,
    pub fade_out_secs: f64,
    pub start_secs: f64,
    /// Duration the engine wants the cue to play for (after `start_secs`).
    pub duration_secs: Option<f64>,
    pub looped: bool,
}

impl Default for PlayOptions {
    fn default() -> Self {
        Self {
            volume: 1.0,
            fade_in_secs: 0.0,
            fade_out_secs: 0.0,
            start_secs: 0.0,
            duration_secs: None,
            looped: false,
        }
    }
}

/// Snapshot of the audio device, used by the UI to warn the operator.
#[derive(Debug, Clone, Default, PartialEq)]
pub struct AudioStatus {
    pub available: bool,
    pub device: String,
    pub error: Option<String>,
    /// Time from `play()` being requested to the source being queued.
    pub start_latency_ms: f64,
    /// Approximate device buffer latency.
    pub buffer_ms: f64,
}

#[derive(Default)]
struct Shared {
    available: AtomicBool,
    device: Mutex<String>,
    error: Mutex<Option<String>>,
    active: Mutex<BTreeSet<String>>,
    latency_ms: Mutex<f64>,
    buffer_ms: Mutex<f64>,
}

enum Command {
    Play {
        id: String,
        path: PathBuf,
        options: PlayOptions,
        requested_at: Instant,
    },
    Stop(String),
    Retain(Vec<String>),
    StopAll,
    FadeOutAll {
        duration_ms: u64,
    },
    SetVolume {
        id: String,
        volume: f64,
    },
}

/// Handle to the audio thread. Cheap to clone? No: it is used behind a mutex.
/// All methods are non-blocking and safe to call from the UI thread.
pub struct AudioEngine {
    tx: Option<Sender<Command>>,
    shared: Arc<Shared>,
}

impl AudioEngine {
    /// Start the audio thread and open the default output device in the
    /// background. This returns immediately so app startup never waits for a
    /// slow or missing audio driver; commands sent before the device is ready
    /// are queued on the channel.
    ///
    /// Never panics: if no device is available the engine stays in an
    /// "unavailable" state and playback calls become no-ops. The error is
    /// exposed through [`AudioEngine::status`] so the UI can warn the operator.
    pub fn open() -> Self {
        let (tx, rx) = mpsc::channel();
        let shared = Arc::new(Shared::default());
        let thread_shared = Arc::clone(&shared);

        let spawned = thread::Builder::new()
            .name("actdeck-audio".to_string())
            .spawn(move || audio_thread(rx, thread_shared));

        if let Err(error) = spawned {
            set_error(&shared, format!("không tạo được audio thread: {error}"));
            return Self { tx: None, shared };
        }

        Self {
            tx: Some(tx),
            shared,
        }
    }

    /// Queue a file for playback. Returns `false` when no audio device is open
    /// or the command channel is closed.
    pub fn play(&self, id: &str, path: impl AsRef<Path>, options: PlayOptions) -> bool {
        let Some(tx) = &self.tx else { return false };
        tx.send(Command::Play {
            id: id.to_string(),
            path: path.as_ref().to_path_buf(),
            options,
            requested_at: Instant::now(),
        })
        .is_ok()
    }

    pub fn stop(&self, id: &str) {
        self.send(Command::Stop(id.to_string()));
    }

    /// Stop every voice that is not in `keep`.
    pub fn retain(&self, keep: &BTreeSet<String>) {
        self.send(Command::Retain(keep.iter().cloned().collect()));
    }

    pub fn stop_all(&self) {
        self.send(Command::StopAll);
    }

    /// Fade every active voice out and stop it when the fade completes.
    pub fn fade_out_all(&self, duration_ms: u64) {
        self.send(Command::FadeOutAll { duration_ms });
    }

    pub fn set_volume(&self, id: &str, volume: f64) {
        self.send(Command::SetVolume {
            id: id.to_string(),
            volume,
        });
    }

    pub fn is_playing(&self, id: &str) -> bool {
        self.shared
            .active
            .lock()
            .map(|active| active.contains(id))
            .unwrap_or(false)
    }

    pub fn active_ids(&self) -> Vec<String> {
        self.shared
            .active
            .lock()
            .map(|active| active.iter().cloned().collect())
            .unwrap_or_default()
    }

    pub fn status(&self) -> AudioStatus {
        AudioStatus {
            available: self.shared.available.load(Ordering::SeqCst),
            device: self
                .shared
                .device
                .lock()
                .map(|device| device.clone())
                .unwrap_or_default(),
            error: self
                .shared
                .error
                .lock()
                .ok()
                .and_then(|error| error.clone()),
            start_latency_ms: self
                .shared
                .latency_ms
                .lock()
                .map(|latency| *latency)
                .unwrap_or_default(),
            buffer_ms: self
                .shared
                .buffer_ms
                .lock()
                .map(|buffer| *buffer)
                .unwrap_or_default(),
        }
    }

    fn send(&self, command: Command) {
        if let Some(tx) = &self.tx {
            let _ = tx.send(command);
        }
    }
}

impl AudioBackend for AudioEngine {
    fn play(&mut self, id: &str, source: &str, volume: f64) -> Result<(), AudioError> {
        if !AudioEngine::play(
            self,
            id,
            source,
            PlayOptions {
                volume,
                ..PlayOptions::default()
            },
        ) {
            return Err(AudioError::Device(
                self.status()
                    .error
                    .unwrap_or_else(|| "audio chưa sẵn sàng".to_string()),
            ));
        }
        Ok(())
    }

    fn stop(&mut self, id: &str) {
        AudioEngine::stop(self, id);
    }

    fn set_volume(&mut self, id: &str, volume: f64) {
        AudioEngine::set_volume(self, id, volume);
    }

    fn is_playing(&self, id: &str) -> bool {
        AudioEngine::is_playing(self, id)
    }

    fn stop_all(&mut self) {
        AudioEngine::stop_all(self);
    }

    fn active_ids(&self) -> Vec<String> {
        AudioEngine::active_ids(self)
    }
}

fn set_error(shared: &Shared, error: String) {
    if let Ok(mut slot) = shared.error.lock() {
        *slot = Some(error);
    }
}

struct Voice {
    player: Player,
    base_volume: f32,
    fade: Option<VoiceFade>,
    /// When the engine expects this cue to end (used for fade-out scheduling).
    end_at: Option<Instant>,
    fade_out_secs: f64,
    finished: bool,
}

struct VoiceFade {
    started: Instant,
    duration_secs: f64,
    from: f32,
}

impl Voice {
    fn current_gain(&self, now: Instant) -> f32 {
        match &self.fade {
            Some(fade) => {
                let progress = if fade.duration_secs <= 0.0 {
                    1.0
                } else {
                    (now.saturating_duration_since(fade.started).as_secs_f64() / fade.duration_secs)
                        .clamp(0.0, 1.0)
                };
                fade.from * (progress as f32 * std::f32::consts::FRAC_PI_2).cos()
            }
            None => 1.0,
        }
    }

    fn start_fade_out(&mut self, now: Instant, duration_secs: f64) {
        let from = self.current_gain(now);
        self.fade = Some(VoiceFade {
            started: now,
            duration_secs: duration_secs.max(0.001),
            from,
        });
    }

    fn update(&mut self, now: Instant) {
        if self.finished {
            return;
        }

        if let Some(fade) = &self.fade {
            let progress = if fade.duration_secs <= 0.0 {
                1.0
            } else {
                (now.saturating_duration_since(fade.started).as_secs_f64() / fade.duration_secs)
                    .clamp(0.0, 1.0)
            };
            let gain = fade.from * (progress as f32 * std::f32::consts::FRAC_PI_2).cos();
            self.player.set_volume(self.base_volume * gain);
            if progress >= 1.0 {
                self.player.stop();
                self.finished = true;
            }
            return;
        }

        if let Some(end_at) = self.end_at {
            if self.fade_out_secs > 0.0 {
                let remaining = end_at.saturating_duration_since(now).as_secs_f64();
                if remaining <= self.fade_out_secs {
                    self.start_fade_out(now, self.fade_out_secs);
                }
            }
        }
    }
}

fn audio_thread(rx: Receiver<Command>, shared: Arc<Shared>) {
    let (sink, mixer, buffer_ms, device) = match open_device() {
        Ok(opened) => opened,
        Err(error) => {
            set_error(&shared, error);
            return;
        }
    };

    if let Ok(mut slot) = shared.device.lock() {
        *slot = device;
    }
    if let Ok(mut slot) = shared.buffer_ms.lock() {
        *slot = buffer_ms;
    }
    shared.available.store(true, Ordering::SeqCst);

    let mut voices: HashMap<String, Voice> = HashMap::new();

    loop {
        match rx.recv_timeout(Duration::from_millis(10)) {
            Ok(command) => handle_command(command, &mixer, &mut voices, &shared),
            Err(RecvTimeoutError::Timeout) => {}
            Err(RecvTimeoutError::Disconnected) => break,
        }

        let now = Instant::now();
        for voice in voices.values_mut() {
            voice.update(now);
        }
        voices.retain(|id, voice| {
            let alive = !voice.finished && !voice.player.empty();
            if !alive {
                remove_active(&shared, id);
            }
            alive
        });
    }

    for voice in voices.values() {
        voice.player.stop();
    }
    if let Ok(mut active) = shared.active.lock() {
        active.clear();
    }
    shared.available.store(false, Ordering::SeqCst);
    drop(sink);
}

fn open_device() -> Result<(MixerDeviceSink, rodio::mixer::Mixer, f64, String), String> {
    let device_name = rodio::cpal::default_host()
        .default_output_device()
        .and_then(|device| device.description().ok())
        .map(|description| description.name().to_string())
        .unwrap_or_else(|| "default".to_string());

    let builder = DeviceSinkBuilder::from_default_device()
        .map_err(|error| format!("không mở được thiết bị âm thanh: {error}"))?
        // 512 frames ≈ 11 ms at 44.1 kHz. Rodio falls back to the system
        // default when the device refuses a fixed buffer.
        .with_buffer_size(rodio::cpal::BufferSize::Fixed(512));

    let mut sink = builder
        .open_sink_or_fallback()
        .map_err(|error| format!("không mở được audio stream: {error}"))?;
    sink.log_on_drop(false);

    let sample_rate = sink.config().sample_rate().get() as f64;
    let buffer_ms = match sink.config().buffer_size() {
        rodio::cpal::BufferSize::Fixed(frames) => *frames as f64 / sample_rate * 1000.0,
        rodio::cpal::BufferSize::Default => 100.0,
    };
    let mixer = sink.mixer().clone();

    Ok((sink, mixer, buffer_ms, device_name))
}

fn handle_command(
    command: Command,
    mixer: &rodio::mixer::Mixer,
    voices: &mut HashMap<String, Voice>,
    shared: &Shared,
) {
    match command {
        Command::Play {
            id,
            path,
            options,
            requested_at,
        } => {
            if let Some(previous) = voices.remove(&id) {
                previous.player.stop();
            }

            match start_voice(mixer, &path, &options) {
                Ok((player, duration)) => {
                    let base_volume = options.volume.clamp(0.0, 1.0) as f32;
                    player.set_volume(base_volume);
                    let end_at = if options.looped {
                        None
                    } else {
                        duration.map(|duration| Instant::now() + duration)
                    };
                    voices.insert(
                        id.clone(),
                        Voice {
                            player,
                            base_volume,
                            fade: None,
                            end_at,
                            fade_out_secs: options.fade_out_secs.max(0.0),
                            finished: false,
                        },
                    );
                    if let Ok(mut active) = shared.active.lock() {
                        active.insert(id);
                    }
                    if let Ok(mut latency) = shared.latency_ms.lock() {
                        *latency = requested_at.elapsed().as_secs_f64() * 1000.0;
                    }
                    if let Ok(mut error) = shared.error.lock() {
                        *error = None;
                    }
                }
                Err(error) => {
                    set_error(shared, error);
                    remove_active(shared, &id);
                }
            }
        }
        Command::Stop(id) => {
            if let Some(voice) = voices.remove(&id) {
                voice.player.stop();
            }
            remove_active(shared, &id);
        }
        Command::Retain(keep) => {
            voices.retain(|id, voice| {
                if keep.contains(id) {
                    true
                } else {
                    voice.player.stop();
                    remove_active(shared, id);
                    false
                }
            });
        }
        Command::StopAll => {
            for voice in voices.values() {
                voice.player.stop();
            }
            voices.clear();
            if let Ok(mut active) = shared.active.lock() {
                active.clear();
            }
        }
        Command::FadeOutAll { duration_ms } => {
            let now = Instant::now();
            let duration_secs = duration_ms as f64 / 1000.0;
            for voice in voices.values_mut() {
                voice.start_fade_out(now, duration_secs);
            }
        }
        Command::SetVolume { id, volume } => {
            if let Some(voice) = voices.get_mut(&id) {
                voice.base_volume = volume.clamp(0.0, 1.0) as f32;
                if voice.fade.is_none() {
                    voice.player.set_volume(voice.base_volume);
                }
            }
        }
    }
}

fn start_voice(
    mixer: &rodio::mixer::Mixer,
    path: &Path,
    options: &PlayOptions,
) -> Result<(Player, Option<Duration>), String> {
    if !path.is_file() {
        return Err(format!("thiếu file media: {}", path.display()));
    }

    let file = std::fs::File::open(path)
        .map_err(|error| format!("không mở được {}: {error}", path.display()))?;
    let decoder = rodio::Decoder::try_from(file)
        .map_err(|error| format!("không giải mã được {}: {error}", path.display()))?;
    let media_duration = decoder.total_duration();

    let mut source: Box<dyn Source + Send> = Box::new(decoder);
    if options.start_secs > 0.0 {
        source = Box::new(source.skip_duration(Duration::from_secs_f64(options.start_secs)));
    }
    if options.fade_in_secs > 0.0 {
        source = Box::new(source.fade_in(Duration::from_secs_f64(options.fade_in_secs)));
    }
    if options.looped {
        source = Box::new(source.repeat_infinite());
    }

    let player = Player::connect_new(mixer);
    player.append(source);

    let duration = if options.looped {
        None
    } else {
        options.duration_secs.or_else(|| {
            media_duration
                .map(|duration| (duration.as_secs_f64() - options.start_secs.max(0.0)).max(0.0))
        })
    };

    Ok((player, duration.map(Duration::from_secs_f64)))
}

fn remove_active(shared: &Shared, id: &str) {
    if let Ok(mut active) = shared.active.lock() {
        active.remove(id);
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn fade_out_reaches_zero() {
        let mut fade = FadeEnvelope::fade_out(1500);
        assert_eq!(fade.value(), 1.0);
        fade.advance(750);
        assert!(fade.value() > 0.0 && fade.value() < 1.0);
        fade.advance(750);
        assert_eq!(fade.value(), 0.0);
        assert!(fade.is_finished());
    }

    #[test]
    fn equal_power_is_above_linear_in_the_middle() {
        assert!(gain_at(FadeCurve::EqualPower, 0.5) > gain_at(FadeCurve::Linear, 0.5));
        assert_eq!(gain_at(FadeCurve::Linear, 2.0), 1.0);
        assert_eq!(gain_at(FadeCurve::Linear, -1.0), 0.0);
    }

    #[test]
    fn mixer_sums_and_clips() {
        let a = [0.5_f32, 0.5, 0.5, 0.5];
        let b = [0.8_f32, 0.8];
        let mixed = mix(&[&a, &b], &[1.0, 1.0], 4);
        assert_eq!(mixed.len(), 4);
        assert!((mixed[0] - 1.0).abs() < f32::EPSILON);
        assert!((mixed[2] - 1.0).abs() < f32::EPSILON);
    }

    #[test]
    fn mixer_handles_empty_source() {
        let mixed = mix(&[&[]], &[1.0], 3);
        assert_eq!(mixed, vec![0.0, 0.0, 0.0]);
    }

    #[test]
    fn null_backend_tracks_playback() {
        let mut backend = NullBackend::default();
        backend.play("a", "a.mp3", 0.5).unwrap();
        backend.play("b", "b.mp3", 1.5).unwrap();
        assert!(backend.is_playing("a"));
        assert_eq!(backend.active_ids(), vec!["a", "b"]);

        backend.set_volume("a", 0.8);
        backend.stop("a");
        assert!(!backend.is_playing("a"));

        backend.stop_all();
        assert!(backend.active_ids().is_empty());
    }

    #[test]
    fn play_options_defaults_are_neutral() {
        let options = PlayOptions::default();
        assert_eq!(options.volume, 1.0);
        assert_eq!(options.fade_in_secs, 0.0);
        assert_eq!(options.fade_out_secs, 0.0);
        assert_eq!(options.start_secs, 0.0);
        assert_eq!(options.duration_secs, None);
        assert!(!options.looped);
    }

    #[test]
    fn engine_without_device_is_safe_to_call() {
        // We cannot assume a working audio device in CI. Opening must never
        // panic and every command must stay a no-op when the device is missing.
        let engine = AudioEngine::open();
        engine.stop_all();
        engine.fade_out_all(100);
        engine.stop("missing");
        engine.retain(&BTreeSet::new());
        assert!(!engine.is_playing("missing"));
    }
}
