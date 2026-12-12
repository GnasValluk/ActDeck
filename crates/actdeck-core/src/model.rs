//! Domain model for ActDeck shows.
//!
//! A `Show` contains `Act`s, each `Act` contains `Cue`s. A `Cue` is one action
//! (play audio, show image, run video, wait, ...). The model is serializable so
//! it can be stored as JSON inside an `.actdeck` package.

use serde::{Deserialize, Serialize};
use uuid::Uuid;

/// Create a new random identifier used by model entities.
pub fn new_id() -> String {
    Uuid::new_v4().to_string()
}

/// The kind of action a cue performs.
#[derive(Debug, Clone, Copy, PartialEq, Eq, Serialize, Deserialize, Default)]
#[serde(rename_all = "snake_case")]
pub enum CueKind {
    /// Music, sound effect, backing track.
    #[default]
    Audio,
    /// Video clip or background loop.
    Video,
    /// Still image, slide or logo.
    Image,
    /// Text / lyrics / lower-third.
    Text,
    /// Groups multiple cues.
    Group,
    /// Waits for a number of seconds.
    Wait,
    /// Fades a cue or master volume.
    Fade,
    /// Stops one cue or everything.
    Stop,
    /// Operator note, produces no output.
    Note,
    /// MIDI / OSC / HTTP control (future).
    Control,
}

impl CueKind {
    /// Stable machine name (also used by the UI and remote protocol).
    pub fn as_str(self) -> &'static str {
        match self {
            Self::Audio => "audio",
            Self::Video => "video",
            Self::Image => "image",
            Self::Text => "text",
            Self::Group => "group",
            Self::Wait => "wait",
            Self::Fade => "fade",
            Self::Stop => "stop",
            Self::Note => "note",
            Self::Control => "control",
        }
    }

    /// Human friendly Vietnamese label for the UI.
    pub fn label(self) -> &'static str {
        match self {
            Self::Audio => "Âm thanh",
            Self::Video => "Video",
            Self::Image => "Hình ảnh",
            Self::Text => "Chữ / Lời",
            Self::Group => "Nhóm",
            Self::Wait => "Chờ",
            Self::Fade => "Fade",
            Self::Stop => "Dừng",
            Self::Note => "Ghi chú",
            Self::Control => "Điều khiển",
        }
    }

    /// Accent color used by the UI when a cue does not define one.
    pub fn default_color(self) -> &'static str {
        match self {
            Self::Audio => "#F9A524",
            Self::Video => "#38BDF8",
            Self::Image => "#A78BFA",
            Self::Text => "#FACC15",
            Self::Group => "#2DD4BF",
            Self::Wait => "#94A3B8",
            Self::Fade => "#FB7185",
            Self::Stop => "#EF4444",
            Self::Note => "#64748B",
            Self::Control => "#22C55E",
        }
    }

    /// Default duration when the cue does not define one.
    pub fn default_duration_secs(self) -> f64 {
        match self {
            Self::Audio => 180.0,
            Self::Video => 30.0,
            Self::Image => 10.0,
            Self::Text => 10.0,
            Self::Wait => 5.0,
            Self::Note => 0.0,
            Self::Group | Self::Fade | Self::Stop | Self::Control => 0.0,
        }
    }

    /// Infer a cue kind from a media file extension.
    pub fn from_media_path(path: &str) -> Option<Self> {
        let ext = std::path::Path::new(path)
            .extension()
            .and_then(|e| e.to_str())
            .map(str::to_ascii_lowercase)?;
        match ext.as_str() {
            "mp3" | "wav" | "flac" | "m4a" | "aac" | "ogg" | "opus" => Some(Self::Audio),
            "mp4" | "mov" | "mkv" | "webm" | "avi" => Some(Self::Video),
            "jpg" | "jpeg" | "png" | "webp" | "bmp" | "gif" => Some(Self::Image),
            "txt" | "srt" | "vtt" => Some(Self::Text),
            _ => None,
        }
    }
}

/// How a cue is started.
#[derive(Debug, Clone, Copy, PartialEq, Eq, Serialize, Deserialize, Default)]
#[serde(rename_all = "snake_case")]
pub enum TriggerMode {
    /// Operator presses GO / click the pad.
    #[default]
    Manual,
    /// Next cue starts automatically `delay` seconds after this one starts.
    AutoContinue,
    /// Started by a hotkey.
    Hotkey,
    /// Started by a MIDI note.
    Midi,
    /// Started from the mobile remote.
    Remote,
    /// Started by timecode (future).
    Timecode,
}

impl TriggerMode {
    pub fn label(self) -> &'static str {
        match self {
            Self::Manual => "Thủ công",
            Self::AutoContinue => "Tự động tiếp",
            Self::Hotkey => "Phím tắt",
            Self::Midi => "MIDI",
            Self::Remote => "Remote",
            Self::Timecode => "Timecode",
        }
    }
}

/// What happens after a cue finishes.
#[derive(Debug, Clone, Copy, PartialEq, Eq, Serialize, Deserialize, Default)]
#[serde(rename_all = "snake_case")]
pub enum FollowMode {
    /// Stay on the current cue until the operator presses GO.
    #[default]
    None,
    /// Start the next cue automatically when this one finishes.
    AutoFollow,
}

/// Trigger configuration for a cue.
#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
pub struct Trigger {
    pub mode: TriggerMode,
    /// Delay in seconds (used by `AutoContinue`).
    pub delay: f64,
    /// Optional keyboard shortcut, e.g. `F1` or `Ctrl+1`.
    pub hotkey: Option<String>,
    /// Optional MIDI note number.
    pub midi_note: Option<u8>,
}

impl Default for Trigger {
    fn default() -> Self {
        Self {
            mode: TriggerMode::Manual,
            delay: 0.0,
            hotkey: None,
            midi_note: None,
        }
    }
}

/// Follow-up behavior after a cue finishes.
#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
pub struct FollowUp {
    pub mode: FollowMode,
    /// Delay in seconds before the next cue starts.
    pub delay: f64,
}

impl Default for FollowUp {
    fn default() -> Self {
        Self {
            mode: FollowMode::None,
            delay: 0.0,
        }
    }
}

/// Playback parameters shared by all cue kinds. Unused fields are ignored by
/// cue kinds that do not need them.
#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
pub struct CueParams {
    pub volume: f64,
    pub fade_in: f64,
    pub fade_out: f64,
    pub start_sec: f64,
    pub end_sec: Option<f64>,
    /// Explicit duration, useful for `Wait`, `Text`, `Image`, and images.
    pub duration_sec: Option<f64>,
    /// Text content for `Text` cues.
    pub text: Option<String>,
    /// Visual layer for video/image (higher is on top).
    pub layer: i32,
    /// Loop video / audio.
    pub looped: bool,
    /// Fade out other audio cues over this many seconds when this cue starts.
    #[serde(default)]
    pub crossfade_sec: f64,
    /// Lower other audio cues while this cue plays (ducking).
    #[serde(default)]
    pub duck_others: bool,
    /// Gain applied to other audio cues while this one plays (0..1).
    #[serde(default = "default_duck_level")]
    pub duck_level: f64,
    /// Render text as a lower-third bar instead of a full-screen slide.
    #[serde(default)]
    pub lower_third: bool,
    /// Child cue ids for a `Group` cue (started together).
    #[serde(default)]
    pub group: Vec<String>,
}

fn default_duck_level() -> f64 {
    0.35
}

impl Default for CueParams {
    fn default() -> Self {
        Self {
            volume: 1.0,
            fade_in: 0.0,
            fade_out: 0.0,
            start_sec: 0.0,
            end_sec: None,
            duration_sec: None,
            text: None,
            layer: 0,
            looped: false,
            crossfade_sec: 0.0,
            duck_others: false,
            duck_level: default_duck_level(),
            lower_third: false,
            group: Vec::new(),
        }
    }
}

/// One action inside an act.
#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
pub struct Cue {
    pub id: String,
    pub kind: CueKind,
    pub name: String,
    /// Path relative to the show package, e.g. `media/mua-mo-man.mp3`.
    pub media: Option<String>,
    pub color: String,
    pub notes: String,
    pub trigger: Trigger,
    pub follow_up: FollowUp,
    pub params: CueParams,
}

impl Cue {
    pub fn new(kind: CueKind, name: impl Into<String>) -> Self {
        Self {
            id: new_id(),
            kind,
            name: name.into(),
            media: None,
            color: kind.default_color().to_string(),
            notes: String::new(),
            trigger: Trigger::default(),
            follow_up: FollowUp::default(),
            params: CueParams::default(),
        }
    }

    pub fn audio(name: impl Into<String>, media: impl Into<String>) -> Self {
        Self::new(CueKind::Audio, name).with_media(media)
    }

    pub fn video(name: impl Into<String>, media: impl Into<String>) -> Self {
        Self::new(CueKind::Video, name).with_media(media)
    }

    pub fn image(name: impl Into<String>, media: impl Into<String>) -> Self {
        Self::new(CueKind::Image, name).with_media(media)
    }

    pub fn text(name: impl Into<String>, text: impl Into<String>) -> Self {
        let mut cue = Self::new(CueKind::Text, name);
        cue.params.text = Some(text.into());
        cue
    }

    pub fn wait(name: impl Into<String>, secs: f64) -> Self {
        Self::new(CueKind::Wait, name).with_duration(secs)
    }

    pub fn note(name: impl Into<String>) -> Self {
        Self::new(CueKind::Note, name)
    }

    /// A group cue that starts all `members` together.
    pub fn group(name: impl Into<String>, members: Vec<String>) -> Self {
        let mut cue = Self::new(CueKind::Group, name);
        cue.params.group = members;
        cue
    }

    pub fn with_media(mut self, media: impl Into<String>) -> Self {
        self.media = Some(media.into());
        self
    }

    pub fn with_duration(mut self, secs: f64) -> Self {
        self.params.duration_sec = Some(secs.max(0.0));
        self
    }

    pub fn with_volume(mut self, volume: f64) -> Self {
        self.params.volume = volume.clamp(0.0, 1.0);
        self
    }

    pub fn with_fades(mut self, fade_in: f64, fade_out: f64) -> Self {
        self.params.fade_in = fade_in.max(0.0);
        self.params.fade_out = fade_out.max(0.0);
        self
    }

    pub fn with_trigger(mut self, mode: TriggerMode, delay_secs: f64) -> Self {
        self.trigger.mode = mode;
        self.trigger.delay = delay_secs.max(0.0);
        self
    }

    pub fn with_follow(mut self, mode: FollowMode, delay_secs: f64) -> Self {
        self.follow_up.mode = mode;
        self.follow_up.delay = delay_secs.max(0.0);
        self
    }

    pub fn with_hotkey(mut self, key: impl Into<String>) -> Self {
        self.trigger.hotkey = Some(key.into());
        self
    }

    pub fn with_color(mut self, color: impl Into<String>) -> Self {
        self.color = color.into();
        self
    }

    pub fn with_notes(mut self, notes: impl Into<String>) -> Self {
        self.notes = notes.into();
        self
    }

    pub fn with_crossfade(mut self, secs: f64) -> Self {
        self.params.crossfade_sec = secs.max(0.0);
        self
    }

    pub fn with_ducking(mut self, level: f64) -> Self {
        self.params.duck_others = true;
        self.params.duck_level = level.clamp(0.0, 1.0);
        self
    }

    pub fn with_lower_third(mut self) -> Self {
        self.params.lower_third = true;
        self
    }

    pub fn with_group_members(mut self, members: Vec<String>) -> Self {
        self.params.group = members;
        self
    }

    /// Effective duration used by the engine, in seconds.
    pub fn duration_secs(&self) -> f64 {
        if let Some(duration) = self.params.duration_sec {
            return duration.max(0.0);
        }
        if let Some(end) = self.params.end_sec {
            return (end - self.params.start_sec).max(0.0);
        }
        self.kind.default_duration_secs()
    }

    /// Whether this cue produces audio/video that can stay active over time.
    pub fn is_timed(&self) -> bool {
        matches!(
            self.kind,
            CueKind::Audio
                | CueKind::Video
                | CueKind::Image
                | CueKind::Text
                | CueKind::Wait
                | CueKind::Group
        )
    }
}

/// One act / performance segment.
#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
pub struct Act {
    pub id: String,
    pub name: String,
    pub notes: String,
    /// Rough estimate in minutes, used for run sheets.
    pub estimated_minutes: u32,
    pub cues: Vec<Cue>,
}

impl Act {
    pub fn new(name: impl Into<String>) -> Self {
        Self {
            id: new_id(),
            name: name.into(),
            notes: String::new(),
            estimated_minutes: 0,
            cues: Vec::new(),
        }
    }

    pub fn with_notes(mut self, notes: impl Into<String>) -> Self {
        self.notes = notes.into();
        self
    }

    pub fn with_estimate(mut self, minutes: u32) -> Self {
        self.estimated_minutes = minutes;
        self
    }

    pub fn with_cue(mut self, cue: Cue) -> Self {
        self.cues.push(cue);
        self
    }
}

/// One page of soundboard pads.
#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
pub struct DeckPage {
    pub id: String,
    pub name: String,
    pub pads: Vec<Pad>,
}

impl DeckPage {
    pub fn new(name: impl Into<String>) -> Self {
        Self {
            id: new_id(),
            name: name.into(),
            pads: Vec::new(),
        }
    }

    pub fn with_pad(mut self, pad: Pad) -> Self {
        self.pads.push(pad);
        self
    }
}

/// A large button on the deck, mapped to a cue.
#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
pub struct Pad {
    pub id: String,
    pub label: String,
    pub cue_id: Option<String>,
    pub key: Option<String>,
    pub color: String,
}

impl Pad {
    pub fn new(label: impl Into<String>, cue_id: impl Into<String>) -> Self {
        Self {
            id: new_id(),
            label: label.into(),
            cue_id: Some(cue_id.into()),
            key: None,
            color: "#1E293B".to_string(),
        }
    }

    pub fn with_key(mut self, key: impl Into<String>) -> Self {
        self.key = Some(key.into());
        self
    }

    pub fn with_color(mut self, color: impl Into<String>) -> Self {
        self.color = color.into();
        self
    }
}

/// Deck configuration.
#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
pub struct Deck {
    pub pages: Vec<DeckPage>,
}

impl Default for Deck {
    fn default() -> Self {
        Self {
            pages: vec![DeckPage::new("Trang 1")],
        }
    }
}

/// One screen / projector output.
#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
pub struct ScreenOutput {
    /// `main`, `audience`, `stage`, ...
    pub role: String,
    /// Zero-based display index.
    pub display: i32,
    /// Stable OS display id (monitor device id). Lets the app find the same
    /// projector again if the display order changes between sessions.
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub display_id: Option<String>,
}

/// Output device configuration.
#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
pub struct Outputs {
    pub audio_device: String,
    pub screens: Vec<ScreenOutput>,
}

impl Default for Outputs {
    fn default() -> Self {
        Self {
            audio_device: "default".to_string(),
            screens: vec![ScreenOutput {
                role: "main".to_string(),
                display: 1,
                display_id: None,
            }],
        }
    }
}

/// A location of a cue inside a show.
#[derive(Debug, Clone, PartialEq, Eq)]
pub struct CueLocation {
    pub cue_id: String,
    pub act_index: usize,
    pub cue_index: usize,
}

/// The whole show / project.
#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
pub struct Show {
    pub id: String,
    pub name: String,
    pub version: u32,
    pub acts: Vec<Act>,
    pub deck: Deck,
    pub outputs: Outputs,
    /// Fade-out duration used by PANIC, in seconds.
    pub panic_fade_sec: f64,
}

impl Show {
    pub const CURRENT_VERSION: u32 = 1;

    pub fn new(name: impl Into<String>) -> Self {
        Self {
            id: new_id(),
            name: name.into(),
            version: Self::CURRENT_VERSION,
            acts: Vec::new(),
            deck: Deck::default(),
            outputs: Outputs::default(),
            panic_fade_sec: 1.5,
        }
    }

    pub fn with_act(mut self, act: Act) -> Self {
        self.acts.push(act);
        self
    }

    pub fn total_cues(&self) -> usize {
        self.acts.iter().map(|act| act.cues.len()).sum()
    }

    pub fn find_cue(&self, cue_id: &str) -> Option<&Cue> {
        self.acts
            .iter()
            .flat_map(|act| act.cues.iter())
            .find(|cue| cue.id == cue_id)
    }

    pub fn find_cue_mut(&mut self, cue_id: &str) -> Option<&mut Cue> {
        self.acts
            .iter_mut()
            .flat_map(|act| act.cues.iter_mut())
            .find(|cue| cue.id == cue_id)
    }

    /// Flattened cue order used by GO / Next / Previous.
    pub fn cue_locations(&self) -> Vec<CueLocation> {
        let mut locations = Vec::with_capacity(self.total_cues());
        for (act_index, act) in self.acts.iter().enumerate() {
            for (cue_index, cue) in act.cues.iter().enumerate() {
                locations.push(CueLocation {
                    cue_id: cue.id.clone(),
                    act_index,
                    cue_index,
                });
            }
        }
        locations
    }

    /// A ready-to-run demo show so the app is useful on first launch.
    pub fn demo() -> Self {
        let mut show = Show::new("Văn nghệ mừng Xuân 2027");
        show.panic_fade_sec = 1.5;

        let mut opening = Act::new("Mở màn")
            .with_notes("Nhạc múa mở màn, đèn mờ dần. MC chuẩn bị lên.")
            .with_estimate(8);
        let opening_music = Cue::audio("Nhạc múa mở màn", "media/mua-mo-man.mp3")
            .with_duration(240.0)
            .with_volume(0.9)
            .with_fades(1.5, 3.0)
            .with_color("#F97316");
        let mc_intro = Cue::text("MC giới thiệu", "Kính chào quý vị và các bạn…")
            .with_duration(12.0)
            .with_follow(FollowMode::AutoFollow, 0.5);
        opening = opening.with_cue(opening_music).with_cue(mc_intro);
        show.acts.push(opening);

        let mut performances = Act::new("Tiết mục")
            .with_notes("Song ca, video nền và logo trường.")
            .with_estimate(25);
        let duet = Cue::audio("Song ca: Mùa xuân ơi", "media/song-ca.mp3")
            .with_duration(210.0)
            .with_volume(0.85)
            .with_fades(2.0, 4.0)
            .with_trigger(TriggerMode::Manual, 0.0)
            .with_hotkey("F2");
        let stage_loop = Cue::video("Video nền sân khấu", "media/stage-loop.mp4")
            .with_duration(45.0)
            .with_color("#38BDF8");
        let costume_wait = Cue::wait("Chờ đổi trang phục", 8.0);
        let school_logo = Cue::image("Logo trường", "media/logo.png")
            .with_duration(10.0)
            .with_color("#A78BFA");
        performances = performances
            .with_cue(duet)
            .with_cue(stage_loop)
            .with_cue(costume_wait)
            .with_cue(school_logo);
        show.acts.push(performances);

        let mut closing = Act::new("Kết thúc").with_estimate(5);
        let closing_music = Cue::audio("Nhạc kết", "media/nhac-ket.mp3")
            .with_duration(180.0)
            .with_fades(2.0, 6.0)
            .with_color("#22C55E");
        let fade_out = Cue::new(CueKind::Fade, "Fade nhạc nền")
            .with_duration(3.0)
            .with_color("#FB7185");
        let thanks = Cue::note("MC cảm ơn và mời khách lên sân khấu");
        closing = closing
            .with_cue(closing_music)
            .with_cue(fade_out)
            .with_cue(thanks);
        show.acts.push(closing);

        let mut fx = Act::new("Hiệu ứng nhanh").with_notes("Bấm từ tab Deck khi cần.");
        let applause = Cue::audio("Vỗ tay", "media/applause.wav")
            .with_duration(6.0)
            .with_hotkey("F1");
        let drum = Cue::audio("Trống dồn", "media/drum-roll.wav")
            .with_duration(4.0)
            .with_hotkey("F3");
        let logo_pad = Cue::image("Logo (pad)", "media/logo.png").with_duration(8.0);
        fx = fx
            .with_cue(applause.clone())
            .with_cue(drum.clone())
            .with_cue(logo_pad.clone());
        show.acts.push(fx);

        let page = DeckPage::new("Trang 1")
            .with_pad(
                Pad::new("Vỗ tay", applause.id.clone())
                    .with_key("F1")
                    .with_color("#F97316"),
            )
            .with_pad(
                Pad::new("Trống dồn", drum.id.clone())
                    .with_key("F3")
                    .with_color("#EF4444"),
            )
            .with_pad(
                Pad::new("Logo", logo_pad.id.clone())
                    .with_key("F4")
                    .with_color("#A78BFA"),
            );
        show.deck = Deck { pages: vec![page] };
        show
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn infers_kind_from_extension() {
        assert_eq!(
            CueKind::from_media_path("a/b/song.mp3"),
            Some(CueKind::Audio)
        );
        assert_eq!(CueKind::from_media_path("clip.MP4"), Some(CueKind::Video));
        assert_eq!(CueKind::from_media_path("logo.png"), Some(CueKind::Image));
        assert_eq!(CueKind::from_media_path("readme.pdf"), None);
    }

    #[test]
    fn duration_uses_explicit_value_first() {
        let cue = Cue::audio("a", "a.mp3").with_duration(12.0);
        assert_eq!(cue.duration_secs(), 12.0);

        let mut cue = Cue::audio("a", "a.mp3");
        cue.params.start_sec = 10.0;
        cue.params.end_sec = Some(40.0);
        assert_eq!(cue.duration_secs(), 30.0);
    }

    #[test]
    fn demo_show_is_runnable() {
        let show = Show::demo();
        assert!(show.total_cues() >= 10);
        assert_eq!(show.cue_locations().len(), show.total_cues());
        assert!(!show.deck.pages[0].pads.is_empty());
    }

    #[test]
    fn cue_locations_follow_act_order() {
        let show = Show::new("x")
            .with_act(
                Act::new("a")
                    .with_cue(Cue::note("1"))
                    .with_cue(Cue::note("2")),
            )
            .with_act(Act::new("b").with_cue(Cue::note("3")));
        let locations = show.cue_locations();
        assert_eq!(locations.len(), 3);
        assert_eq!(locations[0].act_index, 0);
        assert_eq!(locations[1].cue_index, 1);
        assert_eq!(locations[2].act_index, 1);
    }
}
