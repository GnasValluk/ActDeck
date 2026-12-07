//! Show package storage.
//!
//! An `.actdeck` package is a directory containing `show.json` and a `media/`
//! folder. Copying the directory to another machine keeps the show runnable.

use std::ffi::OsStr;
use std::fs;
use std::io;
use std::path::{Path, PathBuf};

use actdeck_core::Show;

pub const SHOW_FILE: &str = "show.json";
pub const MEDIA_DIR: &str = "media";
pub const PACKAGE_EXTENSION: &str = "actdeck";

#[derive(Debug, thiserror::Error)]
pub enum StorageError {
    #[error("lỗi đọc/ghi file: {0}")]
    Io(#[from] io::Error),
    #[error("show.json không hợp lệ: {0}")]
    Json(#[from] serde_json::Error),
    #[error("thư mục không phải show package (thiếu show.json): {0}")]
    NotAPackage(PathBuf),
    #[error("phiên bản show {found} mới hơn phiên bản app hỗ trợ ({supported})")]
    UnsupportedVersion { found: u32, supported: u32 },
}

/// Handle to one show package directory.
#[derive(Debug, Clone)]
pub struct ShowPackage {
    root: PathBuf,
}

impl ShowPackage {
    /// Create (or open) a package and write the initial show.
    pub fn create(root: impl Into<PathBuf>, show: &Show) -> Result<Self, StorageError> {
        let package = Self { root: root.into() };
        fs::create_dir_all(package.media_dir())?;
        package.save(show)?;
        Ok(package)
    }

    /// Open an existing package, validating its manifest.
    pub fn open(root: impl Into<PathBuf>) -> Result<Self, StorageError> {
        let package = Self { root: root.into() };
        if !package.show_path().is_file() {
            return Err(StorageError::NotAPackage(package.root));
        }
        // Validate eagerly so the UI can show a useful error.
        let show = package.load()?;
        if show.version > Show::CURRENT_VERSION {
            return Err(StorageError::UnsupportedVersion {
                found: show.version,
                supported: Show::CURRENT_VERSION,
            });
        }
        Ok(package)
    }

    pub fn root(&self) -> &Path {
        &self.root
    }

    pub fn show_path(&self) -> PathBuf {
        self.root.join(SHOW_FILE)
    }

    pub fn media_dir(&self) -> PathBuf {
        self.root.join(MEDIA_DIR)
    }

    /// Save atomically: write a temporary file, then rename it over `show.json`.
    pub fn save(&self, show: &Show) -> Result<(), StorageError> {
        fs::create_dir_all(self.media_dir())?;
        let json = serde_json::to_vec_pretty(show)?;
        let temp_path = self.root.join("show.json.tmp");
        {
            use std::io::Write;
            let mut file = fs::File::create(&temp_path)?;
            file.write_all(&json)?;
            file.sync_all()?;
        }
        let show_path = self.show_path();
        if show_path.exists() {
            fs::remove_file(&show_path)?;
        }
        fs::rename(&temp_path, &show_path)?;
        Ok(())
    }

    pub fn load(&self) -> Result<Show, StorageError> {
        let bytes = fs::read(self.show_path())?;
        let show: Show = serde_json::from_slice(&bytes)?;
        Ok(show)
    }

    /// Copy a media file into `media/` and return the relative path to store in
    /// the show. Existing files with the same name get a numeric suffix.
    pub fn import_media(&self, source: impl AsRef<Path>) -> Result<String, StorageError> {
        let source = source.as_ref();
        fs::create_dir_all(self.media_dir())?;

        let file_name = source.file_name().and_then(OsStr::to_str).ok_or_else(|| {
            io::Error::new(io::ErrorKind::InvalidInput, "đường dẫn media không hợp lệ")
        })?;

        let mut candidate = self.media_dir().join(file_name);
        if candidate.exists() {
            let stem = source
                .file_stem()
                .and_then(OsStr::to_str)
                .unwrap_or("media");
            let extension = source.extension().and_then(OsStr::to_str).unwrap_or("");
            let mut index = 1;
            loop {
                let name = if extension.is_empty() {
                    format!("{stem}-{index}")
                } else {
                    format!("{stem}-{index}.{extension}")
                };
                candidate = self.media_dir().join(name);
                if !candidate.exists() {
                    break;
                }
                index += 1;
            }
        }

        fs::copy(source, &candidate)?;
        let relative = candidate
            .strip_prefix(&self.root)
            .unwrap_or(&candidate)
            .to_string_lossy()
            .replace('\\', "/");
        Ok(relative)
    }

    /// Copy media referenced by relative paths from `source_root` into this
    /// package. Files already present are skipped, so saving in place is cheap.
    /// Absolute media paths are left untouched (machine-local by nature).
    pub fn import_missing_media(
        &self,
        source_root: impl AsRef<Path>,
        show: &Show,
    ) -> Result<usize, StorageError> {
        let source_root = source_root.as_ref();
        let mut copied = 0;
        for cue in show.acts.iter().flat_map(|act| act.cues.iter()) {
            let Some(media) = &cue.media else { continue };
            let media_path = Path::new(media);
            if media_path.is_absolute() {
                continue;
            }
            let destination = self.root.join(media_path);
            if destination.is_file() {
                continue;
            }
            let source = source_root.join(media_path);
            if !source.is_file() {
                continue;
            }
            if let Some(parent) = destination.parent() {
                fs::create_dir_all(parent)?;
            }
            fs::copy(&source, &destination)?;
            copied += 1;
        }
        Ok(copied)
    }

    /// Media paths referenced by the show that do not exist in the package.
    pub fn missing_media(&self, show: &Show) -> Vec<String> {
        let mut missing = Vec::new();
        for cue in show.acts.iter().flat_map(|act| act.cues.iter()) {
            let Some(media) = &cue.media else { continue };
            let path = self.root.join(media);
            if !path.is_file() {
                missing.push(media.clone());
            }
        }
        missing
    }
}

#[cfg(test)]
mod tests {
    use super::*;
    use actdeck_core::{Act, Cue, Show};

    fn temp_dir(name: &str) -> PathBuf {
        let dir = std::env::temp_dir().join(format!(
            "actdeck-test-{}-{}-{}",
            name,
            std::process::id(),
            std::time::SystemTime::now()
                .duration_since(std::time::UNIX_EPOCH)
                .unwrap()
                .as_nanos()
        ));
        fs::create_dir_all(&dir).unwrap();
        dir
    }

    #[test]
    fn roundtrip_preserves_show() {
        let dir = temp_dir("roundtrip");
        let mut show = Show::new("Roundtrip");
        show.acts.push(
            Act::new("Act 1").with_cue(Cue::audio("Song", "media/song.mp3").with_duration(12.0)),
        );

        let package = ShowPackage::create(&dir, &show).unwrap();
        let loaded = package.load().unwrap();

        assert_eq!(loaded.name, "Roundtrip");
        assert_eq!(loaded.acts.len(), 1);
        assert_eq!(loaded.acts[0].cues[0].name, "Song");
        assert!(package.show_path().is_file());
        assert!(!dir.join("show.json.tmp").exists());
        fs::remove_dir_all(dir).ok();
    }

    #[test]
    fn open_rejects_missing_manifest() {
        let dir = temp_dir("missing");
        let result = ShowPackage::open(&dir);
        assert!(matches!(result, Err(StorageError::NotAPackage(_))));
        fs::remove_dir_all(dir).ok();
    }

    #[test]
    fn open_rejects_future_version() {
        let dir = temp_dir("future");
        let mut show = Show::new("Future");
        show.version = Show::CURRENT_VERSION + 1;
        fs::write(
            dir.join(SHOW_FILE),
            serde_json::to_vec_pretty(&show).unwrap(),
        )
        .unwrap();

        let result = ShowPackage::open(&dir);
        assert!(matches!(
            result,
            Err(StorageError::UnsupportedVersion { .. })
        ));
        fs::remove_dir_all(dir).ok();
    }

    #[test]
    fn import_media_avoids_overwrite() {
        let dir = temp_dir("media");
        let package = ShowPackage::create(&dir, &Show::new("Media")).unwrap();
        let source = dir.join("applause.wav");
        fs::write(&source, b"fake audio").unwrap();

        let first = package.import_media(&source).unwrap();
        let second = package.import_media(&source).unwrap();

        assert_eq!(first, "media/applause.wav");
        assert_eq!(second, "media/applause-1.wav");
        assert!(dir.join(&first).is_file());
        assert!(dir.join(&second).is_file());
        fs::remove_dir_all(dir).ok();
    }

    #[test]
    fn import_missing_media_copies_into_a_new_package() {
        let source = temp_dir("media-source");
        fs::create_dir_all(source.join("media")).unwrap();
        fs::write(source.join("media/song.mp3"), b"audio").unwrap();

        let destination = temp_dir("media-destination");
        let mut show = Show::new("Portable");
        show.acts.push(
            Act::new("Act").with_cue(Cue::audio("Song", "media/song.mp3").with_duration(5.0)),
        );
        let package = ShowPackage::create(&destination, &show).unwrap();

        assert_eq!(package.import_missing_media(&source, &show).unwrap(), 1);
        assert_eq!(
            fs::read(destination.join("media/song.mp3")).unwrap(),
            b"audio"
        );
        // Second call is a no-op because the file is already in the package.
        assert_eq!(package.import_missing_media(&source, &show).unwrap(), 0);

        fs::remove_dir_all(source).ok();
        fs::remove_dir_all(destination).ok();
    }

    #[test]
    fn reports_missing_media() {
        let dir = temp_dir("missing-media");
        let mut show = Show::new("Missing");
        show.acts
            .push(Act::new("Act").with_cue(Cue::audio("Gone", "media/gone.mp3")));
        let package = ShowPackage::create(&dir, &show).unwrap();

        let missing = package.missing_media(&show);
        assert_eq!(missing, vec!["media/gone.mp3".to_string()]);
        fs::remove_dir_all(dir).ok();
    }
}
