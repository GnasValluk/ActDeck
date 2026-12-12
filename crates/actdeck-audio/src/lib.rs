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
use rodio::source::SeekError;
use rodio::{ChannelCount, DeviceSinkBuilder, MixerDeviceSink, Player, Sample, SampleRate, Source};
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

/// A fully decoded audio file kept in RAM so GO starts without disk I/O or
/// decoder setup. Only the cue under the engine cursor is preloaded.
#[derive(Debug, Clone)]
struct Preloaded {
    path: PathBuf,
    data: Arc<[Sample]>,
    channels: ChannelCount,
    sample_rate: SampleRate,
    duration: Option<Duration>,
}

impl Preloaded {
    /// Wrap the cached samples in a fresh [`MemorySource`] for playback.
    fn source(&self) -> MemorySource {
        MemorySource {
            data: Arc::clone(&self.data),
            pos: 0,
            channels: self.channels,
            sample_rate: self.sample_rate,
            duration: self.duration,
        }
    }
}

/// In-memory source over preloaded samples. Unlike `SamplesBuffer::new` it
/// borrows the cached `Arc` instead of copying the whole track per playback.
struct MemorySource {
    data: Arc<[Sample]>,
    pos: usize,
    channels: ChannelCount,
    sample_rate: SampleRate,
    duration: Option<Duration>,
}

impl Iterator for MemorySource {
    type Item = Sample;

    fn next(&mut self) -> Option<Self::Item> {
        let sample = self.data.get(self.pos).copied();
        if sample.is_some() {
            self.pos += 1;
        }
        sample
    }

    fn size_hint(&self) -> (usize, Option<usize>) {
        let remaining = self.data.len().saturating_sub(self.pos);
        (remaining, Some(remaining))
    }
}

impl Source for MemorySource {
    fn current_span_len(&self) -> Option<usize> {
        if self.pos >= self.data.len() {
            Some(0)
        } else {
            Some(self.data.len())
        }
    }

    fn channels(&self) -> ChannelCount {
        self.channels
    }

    fn sample_rate(&self) -> SampleRate {
        self.sample_rate
    }

    fn total_duration(&self) -> Option<Duration> {
        self.duration
    }

    fn try_seek(&mut self, pos: Duration) -> Result<(), SeekError> {
        let frame = (pos.as_secs_f64() * self.sample_rate.get() as f64) as usize;
        let channels = self.channels.get() as usize;
        self.pos = frame.saturating_mul(channels).min(self.data.len());
        Ok(())
    }
}

/// Decode a whole file into memory. Runs on a dedicated thread so a long track
/// never blocks playback commands such as PANIC.
fn decode_to_memory(path: &Path) -> Result<Preloaded, String> {
    if !path.is_file() {
        return Err(format!("thiếu file media: {}", path.display()));
    }
    let file = std::fs::File::open(path)
        .map_err(|error| format!("không mở được {}: {error}", path.display()))?;
    let decoder = rodio::Decoder::try_from(file)
        .map_err(|error| format!("không giải mã được {}: {error}", path.display()))?;

    let channels = decoder.channels();
    let sample_rate = decoder.sample_rate();
    let duration = decoder.total_duration();
    let data: Vec<Sample> = decoder.collect();
    if data.is_empty() {
        return Err(format!("file rỗng: {}", path.display()));
    }

    Ok(Preloaded {
        path: path.to_path_buf(),
        data: data.into(),
        channels,
        sample_rate,
        duration,
    })
}

/// Peak amplitude per horizontal bucket for a waveform. Values are normalized
/// to 0..1 so the UI can draw them directly.
fn waveform_peaks(samples: &[Sample], channels: usize, buckets: usize) -> Vec<f32> {
    let buckets = buckets.clamp(1, 512);
    let channels = channels.max(1);
    if samples.is_empty() {
        return vec![0.0; buckets];
    }

    let frames = samples.len() / channels;
    let mut peaks = Vec::with_capacity(buckets);
    for bucket in 0..buckets {
        let start = bucket * frames / buckets;
        let end = ((bucket + 1) * frames / buckets).max(start + 1).min(frames);
        let mut peak = 0.0_f32;
        for frame in start..end {
            for channel in 0..channels {
                peak = peak.max(samples[frame * channels + channel].abs());
            }
        }
        peaks.push(peak);
    }

    let max = peaks.iter().copied().fold(0.0_f32, f32::max);
    if max > 0.0 {
        for peak in &mut peaks {
            *peak = (*peak / max).clamp(0.0, 1.0);
        }
    }
    peaks
}

/// Decode a file and return normalized waveform peaks. Callers should cache the
/// result: decoding a long track is not cheap.
pub fn waveform(path: impl AsRef<Path>, buckets: usize) -> Result<Vec<f32>, String> {
    let preloaded = decode_to_memory(path.as_ref())?;
    Ok(waveform_peaks(
        &preloaded.data,
        preloaded.channels.get() as usize,
        buckets,
    ))
}

/// Preload bookkeeping shared between the audio thread and its decoder threads.
#[derive(Default)]
struct PreloadState {
    /// File the engine asked for, even while an older decode is still running.
    requested: Option<PathBuf>,
    /// Newest request received while a decode was already in flight.
    pending: Option<PathBuf>,
    running: bool,
    loaded: Option<Preloaded>,
}

/// Decode `path` on a dedicated thread and report the result to the audio
/// thread. Returns `false` when the thread could not be spawned.
fn spawn_preload(path: PathBuf, sender: Sender<(PathBuf, Result<Preloaded, String>)>) -> bool {
    let spawn = thread::Builder::new()
        .name("actdeck-preload".to_string())
        .spawn(move || {
            let started = Instant::now();
            let result = decode_to_memory(&path);
            if let Ok(audio) = &result {
                eprintln!(
                    "ActDeck audio: preloaded {} ({} samples) in {} ms",
                    path.display(),
                    audio.data.len(),
                    started.elapsed().as_millis()
                );
            }
            let _ = sender.send((path, result));
        });
    match spawn {
        Ok(_) => true,
        Err(error) => {
            eprintln!("ActDeck audio: không tạo được preload thread: {error}");
            false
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
    /// Fade out every voice except `keep` over `duration_ms` (crossfade).
    CrossfadeExcept {
        keep: String,
        duration_ms: u64,
    },
    /// Lower all voices in `ducked` to `level` gain, smoothly. Voices not in
    /// the list return to full volume.
    Duck {
        ducked: Vec<String>,
        level: f64,
    },
    SetVolume {
        id: String,
        volume: f64,
    },
    /// Decode a file into RAM in the background. The next `Play` for the same
    /// path starts from the cache.
    Preload {
        path: PathBuf,
    },
    ClearPreload,
    /// Play a short sine tone to verify the output path end to end.
    TestTone {
        requested_at: Instant,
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

    /// Fade every active voice except `keep` out, so a new cue can fade in on
    /// top of the old one (crossfade).
    pub fn crossfade_except(&self, keep: &str, duration_ms: u64) {
        self.send(Command::CrossfadeExcept {
            keep: keep.to_string(),
            duration_ms,
        });
    }

    /// Duck every voice in `ducked` to `level` (0..1) and restore the others.
    pub fn duck(&self, ducked: &BTreeSet<String>, level: f64) {
        self.send(Command::Duck {
            ducked: ducked.iter().cloned().collect(),
            level,
        });
    }

    pub fn set_volume(&self, id: &str, volume: f64) {
        self.send(Command::SetVolume {
            id: id.to_string(),
            volume,
        });
    }

    /// Decode `path` into RAM ahead of GO. Safe to call repeatedly: the audio
    /// thread ignores a request for a file that is already being preloaded.
    pub fn preload(&self, path: impl AsRef<Path>) {
        self.send(Command::Preload {
            path: path.as_ref().to_path_buf(),
        })
    }

    /// Drop the cached track, e.g. when the next cue changes to non-audio.
    pub fn clear_preload(&self) {
        self.send(Command::ClearPreload);
    }

    /// Play a short 440 Hz tone so the operator can confirm the speakers or
    /// the interface feed actually carry ActDeck audio. Returns `false` when
    /// the audio thread is unavailable.
    pub fn test_tone(&self) -> bool {
        match &self.tx {
            Some(tx) => tx
                .send(Command::TestTone {
                    requested_at: Instant::now(),
                })
                .is_ok(),
            None => false,
        }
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
    /// Smooth gain target/current value used for ducking.
    target_scale: f32,
    gain_scale: f32,
    applied_volume: f32,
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
            if progress >= 1.0 {
                self.player.stop();
                self.finished = true;
                return;
            }
        } else if let Some(end_at) = self.end_at {
            if self.fade_out_secs > 0.0 {
                let remaining = end_at.saturating_duration_since(now).as_secs_f64();
                if remaining <= self.fade_out_secs {
                    self.start_fade_out(now, self.fade_out_secs);
                }
            }
        }

        // Ducking ramps over a few audio cycles instead of jumping, which
        // would click on stage.
        let delta = self.target_scale - self.gain_scale;
        if delta.abs() > 0.001 {
            self.gain_scale += delta * 0.18;
        } else {
            self.gain_scale = self.target_scale;
        }

        let volume = self.base_volume * self.current_gain(now) * self.gain_scale;
        if (volume - self.applied_volume).abs() > 0.001 {
            self.player.set_volume(volume);
            self.applied_volume = volume;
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

    let (preload_tx, preload_rx) = mpsc::channel::<(PathBuf, Result<Preloaded, String>)>();
    let mut preload = PreloadState::default();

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
            Ok(command) => handle_command(
                command,
                &mixer,
                &mut voices,
                &shared,
                &preload_tx,
                &mut preload,
            ),
            Err(RecvTimeoutError::Timeout) => {}
            Err(RecvTimeoutError::Disconnected) => break,
        }

        while let Ok((path, result)) = preload_rx.try_recv() {
            preload.running = false;
            if preload.requested.as_deref() == Some(path.as_path()) {
                match result {
                    Ok(audio) => preload.loaded = Some(audio),
                    Err(error) => {
                        eprintln!("ActDeck audio: preload failed: {error}");
                        preload.loaded = None;
                    }
                }
            }

            // A newer cue was selected while the decoder was busy. Start the
            // latest request now instead of letting a pile of threads build up.
            if let Some(next) = preload.pending.take() {
                if preload.requested.as_deref() == Some(next.as_path()) {
                    preload.running = spawn_preload(next, preload_tx.clone());
                }
            }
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
    preload_tx: &Sender<(PathBuf, Result<Preloaded, String>)>,
    preload: &mut PreloadState,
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

            match start_voice(mixer, &path, &options, preload.loaded.as_ref()) {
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
                            target_scale: 1.0,
                            gain_scale: 1.0,
                            applied_volume: base_volume,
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
        Command::CrossfadeExcept { keep, duration_ms } => {
            let now = Instant::now();
            let duration_secs = duration_ms as f64 / 1000.0;
            for (id, voice) in voices.iter_mut() {
                if id != &keep {
                    voice.start_fade_out(now, duration_secs);
                }
            }
        }
        Command::Duck { ducked, level } => {
            let level = level.clamp(0.0, 1.0) as f32;
            let ducked: BTreeSet<String> = ducked.into_iter().collect();
            for (id, voice) in voices.iter_mut() {
                voice.target_scale = if ducked.contains(id) { level } else { 1.0 };
            }
        }
        Command::SetVolume { id, volume } => {
            if let Some(voice) = voices.get_mut(&id) {
                voice.base_volume = volume.clamp(0.0, 1.0) as f32;
                voice.applied_volume = -1.0;
            }
        }
        Command::Preload { path } => {
            if preload.requested.as_deref() != Some(path.as_path()) {
                preload.requested = Some(path.clone());
                if preload.running {
                    // Keep only the newest request; the running decode is not
                    // cancellable, but it will be discarded when it finishes.
                    preload.pending = Some(path);
                } else {
                    preload.running = spawn_preload(path, preload_tx.clone());
                }
            }
        }
        Command::ClearPreload => {
            preload.requested = None;
            preload.pending = None;
            preload.loaded = None;
        }
        Command::TestTone { requested_at } => {
            use rodio::source::SineWave;
            mixer.add(
                SineWave::new(440.0)
                    .take_duration(Duration::from_millis(650))
                    .amplify(0.18),
            );
            if let Ok(mut latency) = shared.latency_ms.lock() {
                *latency = requested_at.elapsed().as_secs_f64() * 1000.0;
            }
            if let Ok(mut error) = shared.error.lock() {
                *error = None;
            }
        }
    }
}

fn start_voice(
    mixer: &rodio::mixer::Mixer,
    path: &Path,
    options: &PlayOptions,
    preloaded: Option<&Preloaded>,
) -> Result<(Player, Option<Duration>), String> {
    let cached = preloaded.filter(|cached| cached.path == path);
    if cached.is_none() && !path.is_file() {
        return Err(format!("thiếu file media: {}", path.display()));
    }

    let (mut source, media_duration): (Box<dyn Source + Send>, Option<Duration>) =
        if let Some(cached) = cached {
            (Box::new(cached.source()), cached.duration)
        } else {
            let file = std::fs::File::open(path)
                .map_err(|error| format!("không mở được {}: {error}", path.display()))?;
            let decoder = rodio::Decoder::try_from(file)
                .map_err(|error| format!("không giải mã được {}: {error}", path.display()))?;
            let duration = decoder.total_duration();
            (Box::new(decoder), duration)
        };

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
    fn decodes_wav_into_memory() {
        let path = std::env::temp_dir().join(format!(
            "actdeck-preload-{}-{}.wav",
            std::process::id(),
            std::time::SystemTime::now()
                .duration_since(std::time::UNIX_EPOCH)
                .unwrap()
                .as_nanos()
        ));
        write_silent_wav(&path, 0.5, 8000);

        let preloaded = decode_to_memory(&path).unwrap();
        assert_eq!(preloaded.sample_rate.get(), 8000);
        assert_eq!(preloaded.channels.get(), 1);
        assert_eq!(preloaded.data.len(), 4000);
        assert!(preloaded.duration.is_some());

        std::fs::remove_file(path).ok();
    }

    #[test]
    fn waveform_peaks_normalizes_and_buckets() {
        // Four stereo frames; the first half contains the loudest sample.
        let samples = [0.0, 0.5, -1.0, 0.25, 0.0, -0.5, 0.75, 0.0];
        let peaks = waveform_peaks(&samples, 2, 2);
        assert_eq!(peaks.len(), 2);
        assert_eq!(peaks[0], 1.0);
        assert!((peaks[1] - 0.75).abs() < f32::EPSILON);
    }

    #[test]
    fn memory_source_reports_and_seeks() {
        let data: Arc<[Sample]> = vec![0.1, 0.2, 0.3, 0.4].into();
        let mut source = MemorySource {
            data,
            pos: 0,
            channels: ChannelCount::new(1).unwrap(),
            sample_rate: SampleRate::new(4).unwrap(),
            duration: Some(Duration::from_secs(1)),
        };

        assert_eq!(source.channels().get(), 1);
        assert_eq!(source.current_span_len(), Some(4));
        assert_eq!(source.next(), Some(0.1));

        source.try_seek(Duration::from_millis(500)).unwrap();
        assert_eq!(source.next(), Some(0.3));
    }

    fn write_silent_wav(path: &Path, seconds: f64, sample_rate: u32) {
        let frames = (seconds * sample_rate as f64).round() as u32;
        let data_len = frames * 2; // mono, 16-bit
        let mut bytes = Vec::with_capacity(44 + data_len as usize);
        bytes.extend_from_slice(b"RIFF");
        bytes.extend_from_slice(&(36 + data_len).to_le_bytes());
        bytes.extend_from_slice(b"WAVEfmt ");
        bytes.extend_from_slice(&16u32.to_le_bytes());
        bytes.extend_from_slice(&1u16.to_le_bytes()); // PCM
        bytes.extend_from_slice(&1u16.to_le_bytes()); // mono
        bytes.extend_from_slice(&sample_rate.to_le_bytes());
        bytes.extend_from_slice(&(sample_rate * 2).to_le_bytes());
        bytes.extend_from_slice(&2u16.to_le_bytes());
        bytes.extend_from_slice(&16u16.to_le_bytes());
        bytes.extend_from_slice(b"data");
        bytes.extend_from_slice(&data_len.to_le_bytes());
        bytes.resize(44 + data_len as usize, 0);
        std::fs::write(path, bytes).unwrap();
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
