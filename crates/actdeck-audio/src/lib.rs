//! Audio primitives for ActDeck.
//!
//! This crate currently contains the deterministic parts (fade envelopes,
//! mixing, backend abstraction). The real low-latency backend (`cpal`/`kira`)
//! will implement [`AudioBackend`] in a later milestone, which keeps the core
//! engine testable without an audio device.

use std::collections::BTreeMap;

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
}
