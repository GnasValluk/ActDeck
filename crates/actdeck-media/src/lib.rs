//! Media detection and lightweight metadata.
//!
//! Audio files are probed with Symphonia (the same decoder stack used for
//! playback), so cue durations come from the real file instead of a guess.
//! Video/image thumbnails will be added together with the video output window.

use std::path::Path;

use serde::{Deserialize, Serialize};
use symphonia::core::formats::FormatOptions;
use symphonia::core::io::MediaSourceStream;
use symphonia::core::meta::MetadataOptions;
use symphonia::core::probe::Hint;
use thiserror::Error;

#[derive(Debug, Error)]
pub enum MediaError {
    #[error("không đọc được file media: {0}")]
    Io(#[from] std::io::Error),
    #[error("định dạng không hỗ trợ: {0}")]
    Unsupported(String),
}

/// Metadata read from an audio container/codec header.
#[derive(Debug, Clone, PartialEq)]
pub struct AudioInfo {
    /// Duration in seconds when the container exposes it.
    pub duration_secs: Option<f64>,
    pub sample_rate: u32,
    pub channels: u16,
    pub codec: String,
}

/// Read duration, sample rate and channel count from an audio file.
///
/// Only the header is parsed, so this is cheap enough to call when a cue
/// starts. Files whose container does not expose a frame count report
/// `duration_secs: None`; the engine then keeps the cue's configured duration.
pub fn probe_audio(path: impl AsRef<Path>) -> Result<AudioInfo, MediaError> {
    let path = path.as_ref();
    let file = std::fs::File::open(path)?;
    let stream = MediaSourceStream::new(Box::new(file), Default::default());

    let mut hint = Hint::new();
    if let Some(extension) = path.extension().and_then(|extension| extension.to_str()) {
        hint.with_extension(extension);
    }

    let probed = symphonia::default::get_probe()
        .format(
            &hint,
            stream,
            &FormatOptions::default(),
            &MetadataOptions::default(),
        )
        .map_err(|error| MediaError::Unsupported(error.to_string()))?;
    let format = probed.format;
    let track = format
        .default_track()
        .ok_or_else(|| MediaError::Unsupported("không có track âm thanh".to_string()))?;

    let params = &track.codec_params;
    let sample_rate = params.sample_rate.unwrap_or(0);
    let channels = params
        .channels
        .map(|channels| channels.count())
        .unwrap_or(0) as u16;
    let codec = path
        .extension()
        .and_then(|extension| extension.to_str())
        .unwrap_or_default()
        .to_ascii_lowercase();

    let duration_secs = match (params.n_frames, sample_rate) {
        (Some(frames), rate) if rate > 0 => Some(frames as f64 / rate as f64),
        (Some(frames), _) => params.time_base.map(|time_base| {
            let time = time_base.calc_time(frames);
            time.seconds as f64 + time.frac
        }),
        _ => None,
    };

    Ok(AudioInfo {
        duration_secs,
        sample_rate,
        channels,
        codec,
    })
}

/// Duration of any media container, read from its default track. Works for
/// video-only MP4/MOV files too: the container exposes frame timing even when
/// the track has no audio parameters.
pub fn probe_duration(path: impl AsRef<Path>) -> Result<Option<f64>, MediaError> {
    let path = path.as_ref();
    let file = std::fs::File::open(path)?;
    let stream = MediaSourceStream::new(Box::new(file), Default::default());

    let mut hint = Hint::new();
    if let Some(extension) = path.extension().and_then(|extension| extension.to_str()) {
        hint.with_extension(extension);
    }

    let probed = symphonia::default::get_probe()
        .format(
            &hint,
            stream,
            &FormatOptions::default(),
            &MetadataOptions::default(),
        )
        .map_err(|error| MediaError::Unsupported(error.to_string()))?;
    let track = probed
        .format
        .default_track()
        .ok_or_else(|| MediaError::Unsupported("không có track media".to_string()))?;
    let params = &track.codec_params;

    let duration_secs = match (params.n_frames, params.sample_rate) {
        (Some(frames), Some(rate)) if rate > 0 => Some(frames as f64 / rate as f64),
        (Some(frames), _) => params.time_base.map(|time_base| {
            let time = time_base.calc_time(frames);
            time.seconds as f64 + time.frac
        }),
        _ => None,
    };
    Ok(duration_secs)
}

#[derive(Debug, Clone, Copy, PartialEq, Eq, Serialize, Deserialize)]
#[serde(rename_all = "snake_case")]
pub enum MediaKind {
    Audio,
    Video,
    Image,
    Text,
    Unknown,
}

impl MediaKind {
    pub fn from_extension(extension: &str) -> Self {
        match extension
            .trim_start_matches('.')
            .to_ascii_lowercase()
            .as_str()
        {
            "mp3" | "wav" | "flac" | "m4a" | "aac" | "ogg" | "opus" => Self::Audio,
            "mp4" | "mov" | "mkv" | "webm" | "avi" => Self::Video,
            "jpg" | "jpeg" | "png" | "webp" | "bmp" | "gif" => Self::Image,
            "txt" | "srt" | "vtt" => Self::Text,
            _ => Self::Unknown,
        }
    }

    pub fn from_path(path: impl AsRef<Path>) -> Self {
        path.as_ref()
            .extension()
            .and_then(|ext| ext.to_str())
            .map(Self::from_extension)
            .unwrap_or(Self::Unknown)
    }

    pub fn as_str(self) -> &'static str {
        match self {
            Self::Audio => "audio",
            Self::Video => "video",
            Self::Image => "image",
            Self::Text => "text",
            Self::Unknown => "unknown",
        }
    }
}

#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
pub struct MediaInfo {
    pub path: String,
    pub file_name: String,
    pub kind: MediaKind,
    pub size_bytes: u64,
    pub duration_hint_secs: Option<f64>,
}

/// Read basic metadata from disk. Audio duration is probed from the header.
pub fn probe(path: impl AsRef<Path>) -> Result<MediaInfo, MediaError> {
    let path = path.as_ref();
    let metadata = std::fs::metadata(path)?;
    let file_name = path
        .file_name()
        .and_then(|name| name.to_str())
        .unwrap_or_default()
        .to_string();
    let kind = MediaKind::from_path(path);
    let duration_hint_secs = if kind == MediaKind::Audio {
        probe_audio(path).ok().and_then(|info| info.duration_secs)
    } else {
        None
    };

    Ok(MediaInfo {
        path: path.to_string_lossy().replace('\\', "/"),
        kind,
        file_name,
        size_bytes: metadata.len(),
        duration_hint_secs,
    })
}

/// Build deterministic fake waveform peaks for a media path.
///
/// Same path always produces the same shape. Real peaks will replace this once
/// decoding is wired up.
pub fn waveform_placeholder(seed: &str, buckets: usize) -> Vec<f32> {
    let buckets = buckets.clamp(8, 512);
    let mut state = 0x9E37_79B9_u32;
    for byte in seed.bytes() {
        state = state.wrapping_mul(31).wrapping_add(byte as u32);
    }

    (0..buckets)
        .map(|index| {
            state = state.wrapping_mul(1_664_525).wrapping_add(1_013_904_223);
            let noise = (state >> 8) as f32 / (u32::MAX >> 8) as f32;
            let envelope = ((index as f32 + 1.0) / buckets as f32)
                .sin()
                .abs()
                .max(0.18);
            (0.25 + noise * 0.75) * envelope
        })
        .collect()
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn detects_common_extensions() {
        assert_eq!(MediaKind::from_path("song.MP3"), MediaKind::Audio);
        assert_eq!(MediaKind::from_path("clip.mp4"), MediaKind::Video);
        assert_eq!(MediaKind::from_path("logo.webp"), MediaKind::Image);
        assert_eq!(MediaKind::from_path("lyrics.srt"), MediaKind::Text);
        assert_eq!(MediaKind::from_path("archive.zip"), MediaKind::Unknown);
    }

    #[test]
    fn probes_duration_of_a_wav_file() {
        let path = std::env::temp_dir().join(format!(
            "actdeck-probe-{}-{}.wav",
            std::process::id(),
            std::time::SystemTime::now()
                .duration_since(std::time::UNIX_EPOCH)
                .unwrap()
                .as_nanos()
        ));
        write_silent_wav(&path, 1.0, 8000);

        let info = probe_audio(&path).unwrap();
        assert_eq!(info.sample_rate, 8000);
        assert_eq!(info.channels, 1);
        assert!(
            (info.duration_secs.unwrap() - 1.0).abs() < 0.01,
            "duration was {:?}",
            info.duration_secs
        );

        let media = probe(&path).unwrap();
        assert_eq!(media.kind, MediaKind::Audio);
        assert!(media.duration_hint_secs.unwrap() > 0.9);

        let duration = probe_duration(&path).unwrap().unwrap();
        assert!((duration - 1.0).abs() < 0.01, "duration was {duration}");

        std::fs::remove_file(path).ok();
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
    fn waveform_is_deterministic_and_in_range() {
        let a = waveform_placeholder("media/song.mp3", 64);
        let b = waveform_placeholder("media/song.mp3", 64);
        let c = waveform_placeholder("media/other.mp3", 64);
        assert_eq!(a, b);
        assert_ne!(a, c);
        assert_eq!(a.len(), 64);
        assert!(a.iter().all(|peak| (0.0..=1.0).contains(peak)));
    }
}
