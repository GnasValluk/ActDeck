//! Media detection and lightweight metadata.
//!
//! Real probing (duration, codecs, thumbnails) will use ffmpeg/libmpv in a
//! background worker. This module keeps the fast, dependency-free part: kind
//! detection, size, and deterministic waveform placeholders for the UI.

use std::path::Path;

use serde::{Deserialize, Serialize};
use thiserror::Error;

#[derive(Debug, Error)]
pub enum MediaError {
    #[error("không đọc được file media: {0}")]
    Io(#[from] std::io::Error),
    #[error("định dạng không hỗ trợ: {0}")]
    Unsupported(String),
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

/// Read basic metadata from disk. Duration is left empty until the prober runs.
pub fn probe(path: impl AsRef<Path>) -> Result<MediaInfo, MediaError> {
    let path = path.as_ref();
    let metadata = std::fs::metadata(path)?;
    let file_name = path
        .file_name()
        .and_then(|name| name.to_str())
        .unwrap_or_default()
        .to_string();

    Ok(MediaInfo {
        path: path.to_string_lossy().replace('\\', "/"),
        kind: MediaKind::from_path(path),
        file_name,
        size_bytes: metadata.len(),
        duration_hint_secs: None,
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
