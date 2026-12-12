//! Cue engine: the single source of truth for show playback state.
//!
//! The engine never reads the system clock. Every command receives `now_ms`
//! (monotonic milliseconds relative to app start), which makes timing
//! deterministic and easy to test with a fake clock.

use std::collections::HashMap;

use serde::{Deserialize, Serialize};

use crate::model::{
    Cue, CueKind, CueLocation, DeckPage, FollowMode, Pad, ScreenOutput, Show, TriggerMode,
};

/// Lifecycle of one cue.
#[derive(Debug, Clone, Copy, PartialEq, Eq, Serialize, Deserialize, Default)]
#[serde(rename_all = "snake_case")]
pub enum CueState {
    #[default]
    Idle,
    Loading,
    Ready,
    Playing,
    Paused,
    Finishing,
    Done,
}

impl CueState {
    pub fn as_str(self) -> &'static str {
        match self {
            Self::Idle => "idle",
            Self::Loading => "loading",
            Self::Ready => "ready",
            Self::Playing => "playing",
            Self::Paused => "paused",
            Self::Finishing => "finishing",
            Self::Done => "done",
        }
    }

    pub fn label(self) -> &'static str {
        match self {
            Self::Idle => "Chờ",
            Self::Loading => "Đang tải",
            Self::Ready => "Sẵn sàng",
            Self::Playing => "Đang chạy",
            Self::Paused => "Tạm dừng",
            Self::Finishing => "Đang kết thúc",
            Self::Done => "Xong",
        }
    }

    pub fn is_active(self) -> bool {
        matches!(self, Self::Playing | Self::Paused | Self::Finishing)
    }
}

#[derive(Debug, Clone, Default)]
struct Runtime {
    state: CueState,
    started_at_ms: Option<u32>,
    ends_at_ms: Option<u32>,
    /// Real duration reported by the media prober, replacing the configured
    /// estimate once the file has been opened.
    duration_secs: Option<f64>,
}

/// A cue plus its runtime state, ready for the UI.
#[derive(Debug, Clone, Serialize)]
pub struct CueSnapshot {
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
    pub hotkey: Option<String>,
    pub notes: String,
    pub text: Option<String>,
    pub volume: f64,
    pub fade_in: f64,
    pub fade_out: f64,
    /// Trim in/out points in seconds (media cues).
    pub start_sec: f64,
    pub end_sec: Option<f64>,
    pub looped: bool,
    /// Crossfade applied to other audio cues when this cue starts.
    pub crossfade_sec: f64,
    /// Ducking controls for audio cues.
    pub duck_others: bool,
    pub duck_level: f64,
    /// Text is rendered as a lower-third bar.
    pub lower_third: bool,
    /// Group members (ids and display names) for `Group` cues.
    pub group: Vec<String>,
    pub group_names: Vec<String>,
    /// Text cue split into non-empty lines, for lyric highlighting.
    pub lyrics: Vec<String>,
    /// Index of the highlighted lyric line (`-1` when the cue is not playing).
    pub lyric_index: i32,
    pub trigger_label: String,
    /// `manual` or `auto_continue`.
    pub trigger_mode: String,
    pub trigger_delay_sec: f64,
    /// `none` or `auto_follow`.
    pub follow_mode: String,
    pub follow_delay_sec: f64,
    pub is_next: bool,
}

#[derive(Debug, Clone, Serialize)]
pub struct ActSnapshot {
    pub id: String,
    pub name: String,
    pub notes: String,
    pub estimated_minutes: u32,
    pub cues: Vec<CueSnapshot>,
}

#[derive(Debug, Clone, Serialize)]
pub struct PadSnapshot {
    pub id: String,
    pub label: String,
    pub key: Option<String>,
    pub color: String,
    pub cue_id: Option<String>,
    pub cue_name: String,
    pub is_playing: bool,
}

#[derive(Debug, Clone, Serialize)]
pub struct DeckPageSnapshot {
    pub id: String,
    pub name: String,
    pub pads: Vec<PadSnapshot>,
}

#[derive(Debug, Clone, Serialize)]
pub struct ScreenSnapshot {
    pub role: String,
    pub display: i32,
    pub display_id: Option<String>,
}

#[derive(Debug, Clone, Serialize)]
pub struct OutputsSnapshot {
    pub audio_device: String,
    pub screens: Vec<ScreenSnapshot>,
}

/// Immutable view of the engine at a point in time.
#[derive(Debug, Clone, Serialize)]
pub struct EngineSnapshot {
    pub show_id: String,
    pub show_name: String,
    pub total_cues: u32,
    pub next_cue_id: Option<String>,
    pub next_cue_name: Option<String>,
    pub playing: Vec<String>,
    pub panic_active: bool,
    pub panic_fade_sec: f64,
    pub last_event: String,
    pub acts: Vec<ActSnapshot>,
    pub deck_pages: Vec<DeckPageSnapshot>,
    pub outputs: OutputsSnapshot,
}

/// The cue engine.
pub struct Engine {
    show: Show,
    locations: Vec<CueLocation>,
    /// Index into `locations` of the cue the next GO will run.
    cursor: usize,
    runtime: HashMap<String, Runtime>,
    /// When set, the engine will run the next cue automatically at that time.
    pending_auto_at: Option<u32>,
    panic_until_ms: Option<u32>,
    last_event: String,
}

impl Engine {
    pub fn new(show: Show) -> Self {
        let locations = show.cue_locations();
        let mut runtime = HashMap::with_capacity(locations.len());
        for location in &locations {
            runtime.insert(location.cue_id.clone(), Runtime::default());
        }
        let mut engine = Self {
            show,
            locations,
            cursor: 0,
            runtime,
            pending_auto_at: None,
            panic_until_ms: None,
            last_event: "Sẵn sàng. Bấm GO để bắt đầu.".to_string(),
        };
        engine.refresh_ready();
        engine
    }

    pub fn show(&self) -> &Show {
        &self.show
    }

    /// Mutable access for authoring commands. Callers must keep the cue order
    /// consistent afterwards; the engine mutation helpers below do that.
    pub fn show_mut(&mut self) -> &mut Show {
        &mut self.show
    }

    /// Rename the show.
    pub fn rename_show(&mut self, name: impl Into<String>) {
        let name = name.into();
        let name = name.trim();
        if !name.is_empty() {
            self.show.name = name.to_string();
        }
    }

    /// Append an act. Returns its id so the UI can target it right away.
    pub fn add_act(&mut self, name: impl Into<String>) -> String {
        let mut name = name.into();
        if name.trim().is_empty() {
            name = format!("Tiết mục {}", self.show.acts.len() + 1);
        }
        let act = crate::model::Act::new(name.trim());
        let id = act.id.clone();
        self.show.acts.push(act);
        self.resync_locations();
        id
    }

    pub fn rename_act(&mut self, act_id: &str, name: impl Into<String>) -> bool {
        let name = name.into();
        let name = name.trim();
        if name.is_empty() {
            return false;
        }
        match self.show.acts.iter_mut().find(|act| act.id == act_id) {
            Some(act) => {
                act.name = name.to_string();
                true
            }
            None => false,
        }
    }

    /// Add a deck page. Returns the new page id.
    pub fn add_deck_page(&mut self, name: impl Into<String>) -> String {
        let mut name = name.into();
        if name.trim().is_empty() {
            name = format!("Trang {}", self.show.deck.pages.len() + 1);
        }
        let page = DeckPage::new(name.trim());
        let id = page.id.clone();
        self.show.deck.pages.push(page);
        id
    }

    pub fn rename_deck_page(&mut self, page_id: &str, name: impl Into<String>) -> bool {
        let name = name.into();
        let name = name.trim();
        if name.is_empty() {
            return false;
        }
        match self
            .show
            .deck
            .pages
            .iter_mut()
            .find(|page| page.id == page_id)
        {
            Some(page) => {
                page.name = name.to_string();
                true
            }
            None => false,
        }
    }

    /// Remove a deck page. The last page is kept so the deck always has a home.
    pub fn delete_deck_page(&mut self, page_id: &str) -> bool {
        if self.show.deck.pages.len() <= 1 {
            return false;
        }
        let before = self.show.deck.pages.len();
        self.show.deck.pages.retain(|page| page.id != page_id);
        self.show.deck.pages.len() != before
    }

    /// Create or update a pad. When `pad_id` is `None` the pad is appended to
    /// the page. An empty label falls back to the cue name, and the pad colour
    /// follows the cue so the deck stays visually consistent. Returns the pad
    /// id, or `None` when the page does not exist.
    pub fn set_pad(
        &mut self,
        page_id: &str,
        pad_id: Option<&str>,
        label: &str,
        cue_id: Option<&str>,
    ) -> Option<String> {
        let cue = cue_id.and_then(|id| self.show.find_cue(id)).cloned();
        let label = if label.trim().is_empty() {
            cue.as_ref()
                .map(|cue| cue.name.clone())
                .unwrap_or_else(|| "Pad".to_string())
        } else {
            label.trim().to_string()
        };
        let color = cue
            .as_ref()
            .map(|cue| cue.color.clone())
            .unwrap_or_else(|| "#1E293B".to_string());

        let page = self
            .show
            .deck
            .pages
            .iter_mut()
            .find(|page| page.id == page_id)?;

        if let Some(id) = pad_id {
            if let Some(pad) = page.pads.iter_mut().find(|pad| pad.id == id) {
                pad.label = label;
                pad.cue_id = cue_id.map(str::to_string);
                pad.color = color;
                return Some(pad.id.clone());
            }
        }

        let mut pad = Pad::new(label, cue_id.unwrap_or_default());
        pad.cue_id = cue_id.map(str::to_string);
        pad.color = color;
        let id = pad.id.clone();
        page.pads.push(pad);
        Some(id)
    }

    /// Remove a pad from any page.
    pub fn delete_pad(&mut self, pad_id: &str) -> bool {
        let mut removed = false;
        for page in &mut self.show.deck.pages {
            let before = page.pads.len();
            page.pads.retain(|pad| pad.id != pad_id);
            if page.pads.len() != before {
                removed = true;
                break;
            }
        }
        removed
    }

    /// Remove an act and everything in it, stopping any cue it was running.
    pub fn delete_act(&mut self, act_id: &str) -> bool {
        let before = self.show.acts.len();
        self.show.acts.retain(|act| act.id != act_id);
        if self.show.acts.len() == before {
            return false;
        }
        self.resync_locations();
        true
    }

    /// Insert a cue into `act_id`, after `after_cue_id` when given, otherwise at
    /// the end of the act. Returns the new cue id.
    pub fn add_cue(
        &mut self,
        act_id: &str,
        cue: Cue,
        after_cue_id: Option<&str>,
    ) -> Option<String> {
        let act = self.show.acts.iter_mut().find(|act| act.id == act_id)?;
        let index = after_cue_id
            .and_then(|anchor| act.cues.iter().position(|cue| cue.id == anchor))
            .map(|index| index + 1)
            .unwrap_or(act.cues.len());
        let id = cue.id.clone();
        act.cues.insert(index, cue);
        self.resync_locations();
        Some(id)
    }

    /// Remove one cue, keeping the cursor on the same neighbouring cue.
    pub fn delete_cue(&mut self, cue_id: &str) -> bool {
        let mut removed = false;
        for act in &mut self.show.acts {
            let before = act.cues.len();
            act.cues.retain(|cue| cue.id != cue_id);
            if act.cues.len() != before {
                removed = true;
                break;
            }
        }
        if !removed {
            return false;
        }
        self.resync_locations();
        true
    }

    /// Point the main screen output at a display. `display_id` is the stable OS
    /// identifier; the index is the fallback when the id is missing.
    pub fn set_output_display(&mut self, display: i32, display_id: Option<String>) {
        if self.show.outputs.screens.is_empty() {
            self.show.outputs.screens.push(ScreenOutput {
                role: "main".to_string(),
                display,
                display_id,
            });
            return;
        }
        let screen = &mut self.show.outputs.screens[0];
        screen.display = display;
        screen.display_id = display_id;
    }

    pub fn next_cue_id(&self) -> Option<&str> {
        self.locations
            .get(self.cursor)
            .map(|location| location.cue_id.as_str())
    }

    pub fn next_cue_name(&self) -> Option<&str> {
        self.next_cue_id()
            .and_then(|id| self.show.find_cue(id))
            .map(|cue| cue.name.as_str())
    }

    pub fn cursor_index(&self) -> usize {
        self.cursor
    }

    pub fn state_of(&self, cue_id: &str) -> CueState {
        self.runtime
            .get(cue_id)
            .map(|runtime| runtime.state)
            .unwrap_or(CueState::Idle)
    }

    pub fn playing_ids(&self) -> Vec<String> {
        self.locations
            .iter()
            .filter(|location| self.state_of(&location.cue_id).is_active())
            .map(|location| location.cue_id.clone())
            .collect()
    }

    pub fn last_event(&self) -> &str {
        &self.last_event
    }

    pub fn panic_active(&self, now_ms: u32) -> bool {
        self.panic_until_ms
            .map(|until| now_ms < until)
            .unwrap_or(false)
    }

    /// Run the cue under the cursor and advance to the next one.
    pub fn go(&mut self, now_ms: u32) {
        self.clear_expired_panic(now_ms);
        if self.panic_active(now_ms) {
            self.last_event = "PANIC đang bật — chờ một nhịp rồi thử lại.".to_string();
            return;
        }
        self.pending_auto_at = None;

        let Some(location) = self.locations.get(self.cursor).cloned() else {
            self.last_event = "Đã hết danh sách cue.".to_string();
            return;
        };
        let Some(cue) = self.show.find_cue(&location.cue_id).cloned() else {
            self.last_event = "Không tìm thấy cue (show đã thay đổi?).".to_string();
            return;
        };

        self.start_cue(&cue, now_ms);
        self.cursor = (self.cursor + 1).min(self.locations.len());
        self.refresh_ready();

        if cue.is_timed() && cue.trigger.mode == TriggerMode::AutoContinue {
            let at = now_ms.saturating_add(secs_to_ms(cue.trigger.delay));
            self.pending_auto_at = Some(at);
        }
    }

    /// Select the next cue without playing it.
    pub fn next(&mut self) {
        self.pending_auto_at = None;
        if self.cursor < self.locations.len() {
            self.cursor = (self.cursor + 1).min(self.locations.len());
        }
        if let Some(name) = self.next_cue_name() {
            self.last_event = format!("Chọn tiếp: {name}");
        } else {
            self.last_event = "Đã ở cuối danh sách cue.".to_string();
        }
        self.refresh_ready();
    }

    /// Select the previous cue without playing it.
    pub fn previous(&mut self) {
        self.pending_auto_at = None;
        if self.cursor > 0 {
            self.cursor -= 1;
        }
        if let Some(name) = self.next_cue_name() {
            self.last_event = format!("Chọn lại: {name}");
        } else {
            self.last_event = "Đã ở đầu danh sách cue.".to_string();
        }
        self.refresh_ready();
    }

    /// Replace the running cue's estimated duration with the real media
    /// duration reported by the audio prober. Only affects a cue that is
    /// currently playing; the end time is moved accordingly.
    pub fn set_playing_duration(&mut self, cue_id: &str, duration_secs: f64) {
        let Some(runtime) = self.runtime.get_mut(cue_id) else {
            return;
        };
        if runtime.state != CueState::Playing {
            return;
        }
        let duration = duration_secs.max(0.0);
        runtime.duration_secs = Some(duration);
        if let Some(started_at) = runtime.started_at_ms {
            runtime.ends_at_ms = Some(started_at.saturating_add(secs_to_ms(duration)));
        }
    }

    /// Jump to a specific cue.
    pub fn select(&mut self, cue_id: &str) -> bool {
        let Some(index) = self
            .locations
            .iter()
            .position(|location| location.cue_id == cue_id)
        else {
            return false;
        };
        self.pending_auto_at = None;
        self.cursor = index;
        if let Some(name) = self.next_cue_name() {
            self.last_event = format!("Chọn: {name}");
        }
        self.refresh_ready();
        true
    }

    /// Stop everything immediately and enter the 2 second panic lockout.
    pub fn panic(&mut self, now_ms: u32) {
        self.stop_all_runtime();
        self.pending_auto_at = None;
        self.panic_until_ms = Some(now_ms.saturating_add(2_000));
        self.last_event = "PANIC — đã dừng tất cả.".to_string();
        self.refresh_ready();
    }

    /// Advance time: finish cues, run auto-follow/auto-continue.
    pub fn tick(&mut self, now_ms: u32) {
        self.clear_expired_panic(now_ms);

        let ids: Vec<String> = self.runtime.keys().cloned().collect();
        let mut finished = Vec::new();
        for id in ids {
            let did_finish = match self.runtime.get_mut(&id) {
                Some(runtime)
                    if matches!(runtime.state, CueState::Playing | CueState::Finishing) =>
                {
                    match runtime.ends_at_ms {
                        Some(ends_at) if now_ms >= ends_at => {
                            let was_playing = runtime.state == CueState::Playing;
                            runtime.state = CueState::Done;
                            runtime.ends_at_ms = None;
                            was_playing
                        }
                        _ => false,
                    }
                }
                _ => false,
            };
            if did_finish {
                finished.push(id);
            }
        }

        // A group is done once every child cue has finished.
        let groups: Vec<String> = self
            .runtime
            .iter()
            .filter(|(id, runtime)| {
                runtime.state == CueState::Playing
                    && self
                        .show
                        .find_cue(id)
                        .map(|cue| cue.kind == CueKind::Group)
                        .unwrap_or(false)
            })
            .map(|(id, _)| id.clone())
            .collect();
        for group_id in groups {
            let members = self
                .show
                .find_cue(&group_id)
                .map(|cue| cue.params.group.clone())
                .unwrap_or_default();
            let any_active = members
                .iter()
                .filter(|id| id.as_str() != group_id)
                .any(|id| self.state_of(id).is_active());
            if !any_active {
                let group_name = self
                    .show
                    .find_cue(&group_id)
                    .map(|cue| cue.name.clone())
                    .unwrap_or_default();
                let mut completed = false;
                if let Some(runtime) = self.runtime.get_mut(&group_id) {
                    runtime.state = CueState::Done;
                    runtime.ends_at_ms = None;
                    completed = true;
                }
                if completed {
                    self.last_event = format!("Nhóm xong: {group_name}");
                    // Let a group with auto-follow advance the cursor like any
                    // other cue.
                    finished.push(group_id);
                }
            }
        }

        for cue_id in finished {
            if let Some(cue) = self.show.find_cue(&cue_id) {
                if cue.follow_up.mode == FollowMode::AutoFollow {
                    let at = now_ms.saturating_add(secs_to_ms(cue.follow_up.delay));
                    self.pending_auto_at =
                        Some(self.pending_auto_at.map_or(at, |previous| previous.min(at)));
                }
            }
        }

        if let Some(at) = self.pending_auto_at {
            if now_ms >= at {
                self.pending_auto_at = None;
                self.go(now_ms);
            }
        }
    }

    /// Build a complete snapshot for the UI.
    pub fn snapshot(&self, now_ms: u32) -> EngineSnapshot {
        let next_id = self.next_cue_id().map(str::to_string);
        let next_cue_name = self.next_cue_name().map(str::to_string);

        let acts = self
            .show
            .acts
            .iter()
            .map(|act| ActSnapshot {
                id: act.id.clone(),
                name: act.name.clone(),
                notes: act.notes.clone(),
                estimated_minutes: act.estimated_minutes,
                cues: act
                    .cues
                    .iter()
                    .map(|cue| self.cue_snapshot(cue, now_ms, next_id.as_deref()))
                    .collect(),
            })
            .collect();

        let deck_pages = self
            .show
            .deck
            .pages
            .iter()
            .map(|page| DeckPageSnapshot {
                id: page.id.clone(),
                name: page.name.clone(),
                pads: page
                    .pads
                    .iter()
                    .map(|pad| {
                        let cue = pad.cue_id.as_deref().and_then(|id| self.show.find_cue(id));
                        PadSnapshot {
                            id: pad.id.clone(),
                            label: pad.label.clone(),
                            key: pad.key.clone(),
                            color: pad.color.clone(),
                            cue_id: pad.cue_id.clone(),
                            cue_name: cue.map(|cue| cue.name.clone()).unwrap_or_default(),
                            is_playing: pad
                                .cue_id
                                .as_deref()
                                .map(|id| self.state_of(id).is_active())
                                .unwrap_or(false),
                        }
                    })
                    .collect(),
            })
            .collect();

        let outputs = OutputsSnapshot {
            audio_device: self.show.outputs.audio_device.clone(),
            screens: self
                .show
                .outputs
                .screens
                .iter()
                .map(|screen: &ScreenOutput| ScreenSnapshot {
                    role: screen.role.clone(),
                    display: screen.display,
                    display_id: screen.display_id.clone(),
                })
                .collect(),
        };

        EngineSnapshot {
            show_id: self.show.id.clone(),
            show_name: self.show.name.clone(),
            total_cues: self.show.total_cues() as u32,
            next_cue_id: next_id,
            next_cue_name,
            playing: self.playing_ids(),
            panic_active: self.panic_active(now_ms),
            panic_fade_sec: self.show.panic_fade_sec,
            last_event: self.last_event.clone(),
            acts,
            deck_pages,
            outputs,
        }
    }

    fn cue_snapshot(&self, cue: &Cue, now_ms: u32, next_id: Option<&str>) -> CueSnapshot {
        let runtime = self.runtime.get(&cue.id);
        let state = runtime.map(|r| r.state).unwrap_or(CueState::Idle);
        let group_ids: Vec<String> = if cue.kind == CueKind::Group {
            cue.params.group.clone()
        } else {
            Vec::new()
        };
        let group_names: Vec<String> = group_ids
            .iter()
            .filter_map(|id| self.show.find_cue(id))
            .map(|member| member.name.clone())
            .collect();

        let mut duration = runtime
            .and_then(|runtime| runtime.duration_secs)
            .unwrap_or_else(|| cue.duration_secs());
        let mut elapsed_secs;
        let mut remaining_secs;

        if cue.kind == CueKind::Group {
            // A group runs as long as its longest child; its progress follows
            // the child that still has the most time left.
            let children: Vec<&Cue> = group_ids
                .iter()
                .filter_map(|id| self.show.find_cue(id))
                .collect();
            duration = children
                .iter()
                .map(|child| {
                    self.runtime
                        .get(&child.id)
                        .and_then(|runtime| runtime.duration_secs)
                        .unwrap_or_else(|| child.duration_secs())
                })
                .fold(0.0, f64::max);
            remaining_secs = children
                .iter()
                .map(|child| {
                    self.runtime
                        .get(&child.id)
                        .and_then(|runtime| runtime.ends_at_ms)
                        .map(|ends_at| ends_at.saturating_sub(now_ms) as f64 / 1000.0)
                        .unwrap_or(0.0)
                })
                .fold(0.0, f64::max);
            elapsed_secs = runtime
                .and_then(|runtime| runtime.started_at_ms)
                .map(|started| now_ms.saturating_sub(started) as f64 / 1000.0)
                .unwrap_or(0.0)
                .min(duration);
        } else {
            match runtime {
                Some(Runtime {
                    state: CueState::Playing,
                    started_at_ms: Some(started_at),
                    ends_at_ms: Some(ends_at),
                    ..
                }) => {
                    elapsed_secs = now_ms.saturating_sub(*started_at) as f64 / 1000.0;
                    remaining_secs = ends_at.saturating_sub(now_ms) as f64 / 1000.0;
                    elapsed_secs = elapsed_secs.min(duration);
                    remaining_secs = remaining_secs.min(duration);
                }
                _ => {
                    elapsed_secs = 0.0;
                    remaining_secs = duration;
                }
            }
        }

        let lyrics: Vec<String> = cue
            .params
            .text
            .as_deref()
            .map(|text| {
                text.lines()
                    .map(str::trim)
                    .filter(|line| !line.is_empty())
                    .map(str::to_string)
                    .collect()
            })
            .unwrap_or_default();
        let lyric_index = if state.is_active() && !lyrics.is_empty() && duration > 0.0 {
            let progress = (elapsed_secs / duration).clamp(0.0, 1.0);
            ((progress * lyrics.len() as f64).floor() as usize).min(lyrics.len() - 1) as i32
        } else {
            -1
        };

        CueSnapshot {
            id: cue.id.clone(),
            name: cue.name.clone(),
            kind: cue.kind.as_str().to_string(),
            kind_label: cue.kind.label().to_string(),
            color: cue.color.clone(),
            state: state.as_str().to_string(),
            state_label: state.label().to_string(),
            duration_secs: duration,
            elapsed_secs,
            remaining_secs,
            media: cue.media.clone(),
            hotkey: cue.trigger.hotkey.clone(),
            notes: cue.notes.clone(),
            text: cue.params.text.clone(),
            volume: cue.params.volume,
            fade_in: cue.params.fade_in,
            fade_out: cue.params.fade_out,
            start_sec: cue.params.start_sec,
            end_sec: cue.params.end_sec,
            looped: cue.params.looped,
            crossfade_sec: cue.params.crossfade_sec,
            duck_others: cue.params.duck_others,
            duck_level: cue.params.duck_level,
            lower_third: cue.params.lower_third,
            group: group_ids,
            group_names,
            lyrics,
            lyric_index,
            trigger_label: cue.trigger.mode.label().to_string(),
            trigger_mode: match cue.trigger.mode {
                TriggerMode::AutoContinue => "auto_continue",
                _ => "manual",
            }
            .to_string(),
            trigger_delay_sec: cue.trigger.delay,
            follow_mode: match cue.follow_up.mode {
                FollowMode::AutoFollow => "auto_follow",
                FollowMode::None => "none",
            }
            .to_string(),
            follow_delay_sec: cue.follow_up.delay,
            is_next: next_id == Some(cue.id.as_str()),
        }
    }

    fn start_cue(&mut self, cue: &Cue, now_ms: u32) {
        if cue.kind == CueKind::Stop {
            self.stop_all_runtime();
            let runtime = self.runtime.entry(cue.id.clone()).or_default();
            runtime.state = CueState::Done;
            runtime.started_at_ms = None;
            runtime.ends_at_ms = None;
            self.last_event = format!("Dừng: {}", cue.name);
            return;
        }

        if cue.kind == CueKind::Group {
            self.start_group(cue, now_ms);
            return;
        }

        // Crossfade: the other audio voices keep playing while they fade out,
        // so the engine marks them `Finishing` until the fade completes.
        if cue.params.crossfade_sec > 0.0 && matches!(cue.kind, CueKind::Audio | CueKind::Fade) {
            self.fade_out_other_audio(&cue.id, now_ms);
        }

        let duration_ms = secs_to_ms(cue.duration_secs());
        let runtime = self.runtime.entry(cue.id.clone()).or_default();
        runtime.started_at_ms = Some(now_ms);
        runtime.duration_secs = None;

        match cue.kind {
            CueKind::Note => {
                runtime.state = CueState::Done;
                runtime.ends_at_ms = None;
                self.last_event = format!("Ghi chú: {}", cue.name);
            }
            CueKind::Control => {
                runtime.state = CueState::Done;
                runtime.ends_at_ms = None;
                self.last_event = format!("Đã chạy: {}", cue.name);
            }
            _ if duration_ms == 0 => {
                runtime.state = CueState::Done;
                runtime.ends_at_ms = None;
                self.last_event = format!("Đã chạy: {}", cue.name);
            }
            _ => {
                runtime.state = CueState::Playing;
                runtime.ends_at_ms = Some(now_ms.saturating_add(duration_ms));
                self.last_event = format!("Đang chạy: {}", cue.name);
            }
        }
    }

    /// Start every member of a group at the same instant. The group itself
    /// stays `Playing` until all timed members have finished.
    fn start_group(&mut self, group: &Cue, now_ms: u32) {
        let members: Vec<Cue> = group
            .params
            .group
            .iter()
            .filter(|id| id.as_str() != group.id)
            .filter_map(|id| self.show.find_cue(id).cloned())
            .filter(|cue| !matches!(cue.kind, CueKind::Group | CueKind::Stop))
            .collect();

        for member in &members {
            self.start_cue(member, now_ms);
        }

        let timed = members
            .iter()
            .any(|member| self.state_of(&member.id).is_active());
        let runtime = self.runtime.entry(group.id.clone()).or_default();
        runtime.started_at_ms = Some(now_ms);
        runtime.duration_secs = None;
        runtime.ends_at_ms = None;
        runtime.state = if timed {
            CueState::Playing
        } else {
            CueState::Done
        };
        self.last_event = format!("Nhóm: {} ({} cue)", group.name, members.len());
    }

    /// Fade every other active audio cue out over this cue's crossfade time.
    fn fade_out_other_audio(&mut self, keep_id: &str, now_ms: u32) {
        let duration_ms = self
            .show
            .find_cue(keep_id)
            .map(|cue| secs_to_ms(cue.params.crossfade_sec))
            .unwrap_or(0);
        let ids: Vec<String> = self
            .runtime
            .iter()
            .filter(|(id, runtime)| id.as_str() != keep_id && runtime.state.is_active())
            .map(|(id, _)| id.clone())
            .collect();
        for id in ids {
            let is_audio = self
                .show
                .find_cue(&id)
                .map(|cue| matches!(cue.kind, CueKind::Audio | CueKind::Fade))
                .unwrap_or(false);
            if !is_audio {
                continue;
            }
            if let Some(runtime) = self.runtime.get_mut(&id) {
                runtime.state = CueState::Finishing;
                runtime.ends_at_ms = Some(now_ms.saturating_add(duration_ms));
            }
        }
    }

    fn stop_all_runtime(&mut self) {
        for runtime in self.runtime.values_mut() {
            if runtime.state.is_active() {
                runtime.state = CueState::Done;
            }
            runtime.ends_at_ms = None;
        }
    }

    /// Rebuild the flattened cue order after a show edit and keep the cursor on
    /// the same cue id (or the closest valid index when that cue was deleted).
    fn resync_locations(&mut self) {
        let anchor = self.locations.get(self.cursor).map(|l| l.cue_id.clone());
        let locations = self.show.cue_locations();
        let ids: std::collections::HashSet<String> = locations
            .iter()
            .map(|location| location.cue_id.clone())
            .collect();
        self.runtime.retain(|id, _| ids.contains(id));
        for location in &locations {
            self.runtime.entry(location.cue_id.clone()).or_default();
        }
        self.cursor = anchor
            .and_then(|id| locations.iter().position(|location| location.cue_id == id))
            .unwrap_or_else(|| self.cursor.min(locations.len()));
        self.locations = locations;
        self.refresh_ready();
    }

    /// Keep exactly one cue in `Ready`: the cue under the cursor.
    fn refresh_ready(&mut self) {
        for runtime in self.runtime.values_mut() {
            if runtime.state == CueState::Ready {
                runtime.state = CueState::Idle;
            }
        }
        let Some(cue_id) = self.next_cue_id().map(str::to_string) else {
            return;
        };
        let runtime = self.runtime.entry(cue_id).or_default();
        if matches!(runtime.state, CueState::Idle | CueState::Done) {
            runtime.state = CueState::Ready;
        }
    }

    fn clear_expired_panic(&mut self, now_ms: u32) {
        if let Some(until) = self.panic_until_ms {
            if now_ms >= until {
                self.panic_until_ms = None;
            }
        }
    }
}

fn secs_to_ms(secs: f64) -> u32 {
    (secs.max(0.0) * 1000.0).round().clamp(0.0, u32::MAX as f64) as u32
}

#[cfg(test)]
mod tests {
    use super::*;
    use crate::model::Act;

    fn show_with(cues: Vec<Cue>) -> Show {
        let mut act = Act::new("Test act");
        for cue in cues {
            act = act.with_cue(cue);
        }
        Show::new("Test show").with_act(act)
    }

    fn two_cues() -> (Show, String, String) {
        let first = Cue::audio("One", "one.mp3").with_duration(1.0);
        let second = Cue::audio("Two", "two.mp3").with_duration(1.0);
        let first_id = first.id.clone();
        let second_id = second.id.clone();
        (show_with(vec![first, second]), first_id, second_id)
    }

    #[test]
    fn first_cue_is_ready() {
        let (show, first, _) = two_cues();
        let engine = Engine::new(show);
        assert_eq!(engine.state_of(&first), CueState::Ready);
        assert_eq!(engine.next_cue_id(), Some(first.as_str()));
    }

    #[test]
    fn go_plays_cue_and_advances() {
        let (show, first, second) = two_cues();
        let mut engine = Engine::new(show);

        engine.go(0);

        assert_eq!(engine.state_of(&first), CueState::Playing);
        assert_eq!(engine.state_of(&second), CueState::Ready);
        assert_eq!(engine.next_cue_id(), Some(second.as_str()));
        assert_eq!(engine.playing_ids(), vec![first.clone()]);
    }

    #[test]
    fn tick_finishes_timed_cue() {
        let (show, first, _) = two_cues();
        let mut engine = Engine::new(show);
        engine.go(0);

        engine.tick(999);
        assert_eq!(engine.state_of(&first), CueState::Playing);

        engine.tick(1000);
        assert_eq!(engine.state_of(&first), CueState::Done);
        assert!(engine.playing_ids().is_empty());
    }

    #[test]
    fn auto_follow_starts_next_cue() {
        let first = Cue::audio("One", "one.mp3")
            .with_duration(1.0)
            .with_follow(FollowMode::AutoFollow, 0.0);
        let second = Cue::audio("Two", "two.mp3").with_duration(5.0);
        let first_id = first.id.clone();
        let second_id = second.id.clone();
        let mut engine = Engine::new(show_with(vec![first, second]));

        engine.go(0);
        engine.tick(1000);

        assert_eq!(engine.state_of(&first_id), CueState::Done);
        assert_eq!(engine.state_of(&second_id), CueState::Playing);
    }

    #[test]
    fn auto_continue_starts_next_after_delay() {
        let first = Cue::audio("One", "one.mp3")
            .with_duration(10.0)
            .with_trigger(TriggerMode::AutoContinue, 2.0);
        let second = Cue::audio("Two", "two.mp3").with_duration(5.0);
        let first_id = first.id.clone();
        let second_id = second.id.clone();
        let mut engine = Engine::new(show_with(vec![first, second]));

        engine.go(0);
        engine.tick(1999);
        assert_eq!(engine.state_of(&second_id), CueState::Ready);

        engine.tick(2000);
        assert_eq!(engine.state_of(&first_id), CueState::Playing);
        assert_eq!(engine.state_of(&second_id), CueState::Playing);
    }

    #[test]
    fn real_media_duration_replaces_the_estimate() {
        let (show, first, _) = two_cues();
        let mut engine = Engine::new(show);
        engine.go(0);

        engine.set_playing_duration(&first, 2.5);
        assert_eq!(engine.snapshot(0).acts[0].cues[0].duration_secs, 2.5);

        engine.tick(2_499);
        assert_eq!(engine.state_of(&first), CueState::Playing);
        engine.tick(2_500);
        assert_eq!(engine.state_of(&first), CueState::Done);
    }

    #[test]
    fn panic_stops_everything_and_then_expires() {
        let (show, first, _) = two_cues();
        let mut engine = Engine::new(show);
        engine.go(0);

        engine.panic(500);
        assert_eq!(engine.state_of(&first), CueState::Done);
        assert!(engine.panic_active(500));
        assert!(engine.playing_ids().is_empty());

        engine.tick(2600);
        assert!(!engine.panic_active(2600));
    }

    #[test]
    fn next_and_previous_move_cursor() {
        let (show, first, second) = two_cues();
        let mut engine = Engine::new(show);

        engine.next();
        assert_eq!(engine.next_cue_id(), Some(second.as_str()));
        engine.previous();
        assert_eq!(engine.next_cue_id(), Some(first.as_str()));
        engine.previous();
        assert_eq!(engine.next_cue_id(), Some(first.as_str()));
    }

    #[test]
    fn select_jumps_to_cue() {
        let (show, _, second) = two_cues();
        let mut engine = Engine::new(show);

        assert!(engine.select(&second));
        assert_eq!(engine.next_cue_id(), Some(second.as_str()));
        assert!(!engine.select("missing"));
    }

    #[test]
    fn note_cue_is_done_immediately() {
        let note = Cue::note("Call the host");
        let note_id = note.id.clone();
        let mut engine = Engine::new(show_with(vec![note]));

        engine.go(0);

        assert_eq!(engine.state_of(&note_id), CueState::Done);
        assert!(engine.next_cue_id().is_none());
    }

    #[test]
    fn snapshot_contains_show_and_deck() {
        let engine = Engine::new(Show::demo());
        let snapshot = engine.snapshot(0);

        assert_eq!(snapshot.total_cues, engine.show().total_cues() as u32);
        assert!(!snapshot.acts.is_empty());
        assert!(!snapshot.deck_pages.is_empty());
        assert!(snapshot.next_cue_id.is_some());
        assert_eq!(snapshot.last_event, "Sẵn sàng. Bấm GO để bắt đầu.");
    }

    #[test]
    fn deck_pages_and_pads_can_be_managed() {
        let mut engine = Engine::new(Show::new("Deck"));
        let act_id = engine.add_act("Act");
        let cue = Cue::audio("Nhạc mở màn", "media/open.mp3").with_duration(3.0);
        let cue_id = cue.id.clone();
        let cue_color = cue.color.clone();
        engine.add_cue(&act_id, cue, None).unwrap();

        let page_id = engine.add_deck_page("Trang phụ");
        let pad_id = engine
            .set_pad(&page_id, None, "", Some(&cue_id))
            .expect("page exists");

        let page = engine
            .snapshot(0)
            .deck_pages
            .into_iter()
            .find(|page| page.id == page_id)
            .unwrap();
        assert_eq!(page.pads.len(), 1);
        assert_eq!(page.pads[0].label, "Nhạc mở màn");
        assert_eq!(page.pads[0].cue_name, "Nhạc mở màn");
        assert_eq!(page.pads[0].color, cue_color);

        // Updating keeps the pad id and can rename it.
        assert_eq!(
            engine.set_pad(&page_id, Some(&pad_id), "Mở màn", Some(&cue_id)),
            Some(pad_id.clone())
        );
        let page = engine
            .snapshot(0)
            .deck_pages
            .into_iter()
            .find(|page| page.id == page_id)
            .unwrap();
        assert_eq!(page.pads[0].label, "Mở màn");

        assert!(engine.delete_pad(&pad_id));
        assert!(!engine.delete_pad(&pad_id));
        assert!(engine.delete_deck_page(&page_id));

        // The last page always stays.
        let last_page = engine.snapshot(0).deck_pages[0].id.clone();
        assert!(!engine.delete_deck_page(&last_page));
    }

    #[test]
    fn adding_and_deleting_cues_keeps_the_cursor_valid() {
        let (show, first, second) = two_cues();
        let mut engine = Engine::new(show);

        // Cursor is on the first cue; inserting after it must not move it.
        let inserted = Cue::audio("Inserted", "inserted.mp3").with_duration(3.0);
        let inserted_id = inserted.id.clone();
        assert_eq!(
            engine.add_cue(
                engine.show().acts[0].id.clone().as_str(),
                inserted,
                Some(&first)
            ),
            Some(inserted_id.clone())
        );
        assert_eq!(engine.next_cue_id(), Some(first.as_str()));

        // The new cue sits between the first and the second cue.
        let order: Vec<String> = engine
            .snapshot(0)
            .acts
            .into_iter()
            .flat_map(|act| act.cues.into_iter().map(|cue| cue.id))
            .collect();
        assert_eq!(
            order,
            vec![first.clone(), inserted_id.clone(), second.clone()]
        );

        // Deleting the cue under the cursor moves it to the next cue.
        assert!(engine.delete_cue(&first));
        assert_eq!(engine.next_cue_id(), Some(inserted_id.as_str()));
        assert_eq!(engine.state_of(&inserted_id), CueState::Ready);
        assert!(!engine.delete_cue(&first));
    }

    #[test]
    fn deleting_a_playing_cue_stops_it() {
        let (show, first, _) = two_cues();
        let mut engine = Engine::new(show);
        engine.go(0);
        assert_eq!(engine.state_of(&first), CueState::Playing);

        assert!(engine.delete_cue(&first));
        assert!(engine.playing_ids().is_empty());
        assert!(engine.show().find_cue(&first).is_none());
    }

    #[test]
    fn acts_can_be_added_renamed_and_deleted() {
        let mut engine = Engine::new(Show::new("Empty"));
        assert!(engine.snapshot(0).acts.is_empty());

        let act_id = engine.add_act("Mở màn");
        assert_eq!(engine.snapshot(0).acts[0].name, "Mở màn");

        let cue = Cue::audio("Song", "media/song.mp3").with_duration(5.0);
        let cue_id = cue.id.clone();
        engine.add_cue(&act_id, cue, None).unwrap();
        assert_eq!(engine.next_cue_id(), Some(cue_id.as_str()));

        assert!(engine.rename_act(&act_id, "Khai mạc"));
        assert_eq!(engine.snapshot(0).acts[0].name, "Khai mạc");
        assert!(!engine.rename_act("missing", "x"));
        assert!(!engine.rename_act(&act_id, "   "));

        assert!(engine.delete_act(&act_id));
        assert!(engine.snapshot(0).acts.is_empty());
        assert!(engine.next_cue_id().is_none());
        assert!(!engine.delete_act(&act_id));
    }

    #[test]
    fn show_can_be_renamed() {
        let mut engine = Engine::new(Show::demo());
        engine.rename_show("  Văn nghệ 2027  ");
        assert_eq!(engine.snapshot(0).show_name, "Văn nghệ 2027");
        engine.rename_show("   ");
        assert_eq!(engine.snapshot(0).show_name, "Văn nghệ 2027");
    }

    #[test]
    fn output_display_is_saved_in_the_show() {
        let mut engine = Engine::new(Show::demo());
        engine.set_output_display(2, Some("MONITOR\\TEST".to_string()));

        let screen = &engine.snapshot(0).outputs.screens[0];
        assert_eq!(screen.display, 2);
        assert_eq!(screen.display_id.as_deref(), Some("MONITOR\\TEST"));

        let serialized = serde_json::to_string(engine.show()).unwrap();
        let restored: Show = serde_json::from_str(&serialized).unwrap();
        assert_eq!(restored.outputs.screens[0].display, 2);
        assert_eq!(
            restored.outputs.screens[0].display_id.as_deref(),
            Some("MONITOR\\TEST")
        );
    }

    #[test]
    fn group_starts_all_members_and_finishes_with_the_longest() {
        let music = Cue::audio("Music", "music.mp3").with_duration(4.0);
        let lyrics = Cue::text("Lyrics", "line").with_duration(1.0);
        let group = Cue::group("Opening", vec![music.id.clone(), lyrics.id.clone()]);
        let group_id = group.id.clone();
        let music_id = music.id.clone();
        let lyrics_id = lyrics.id.clone();
        let mut engine = Engine::new(show_with(vec![group, music, lyrics]));

        engine.go(0);

        assert_eq!(engine.state_of(&group_id), CueState::Playing);
        assert_eq!(engine.state_of(&music_id), CueState::Playing);
        assert_eq!(engine.state_of(&lyrics_id), CueState::Playing);

        engine.tick(1_000);
        // The group follows the music, which is still running.
        assert_eq!(engine.state_of(&group_id), CueState::Playing);
        engine.tick(4_000);
        assert_eq!(engine.state_of(&group_id), CueState::Done);
    }

    #[test]
    fn crossfade_keeps_the_old_audio_alive_until_it_fades() {
        let first = Cue::audio("One", "one.mp3").with_duration(10.0);
        let second = Cue::audio("Two", "two.mp3")
            .with_duration(5.0)
            .with_crossfade(2.0);
        let first_id = first.id.clone();
        let second_id = second.id.clone();
        let mut engine = Engine::new(show_with(vec![first, second]));

        engine.go(0);
        engine.go(1_000);

        assert_eq!(engine.state_of(&first_id), CueState::Finishing);
        assert_eq!(engine.state_of(&second_id), CueState::Playing);
        assert!(engine.playing_ids().contains(&first_id));

        engine.tick(2_999);
        assert_eq!(engine.state_of(&first_id), CueState::Finishing);
        engine.tick(3_000);
        assert_eq!(engine.state_of(&first_id), CueState::Done);
    }

    #[test]
    fn ducking_and_lower_third_are_visible_in_the_snapshot() {
        let voice = Cue::audio("MC", "mic.wav")
            .with_duration(3.0)
            .with_ducking(0.25);
        let title = Cue::text("Lower third", "Host name").with_lower_third();
        let engine = Engine::new(show_with(vec![voice, title]));
        let snapshot = engine.snapshot(0);

        assert!(snapshot.acts[0].cues[0].duck_others);
        assert_eq!(snapshot.acts[0].cues[0].duck_level, 0.25);
        assert!(snapshot.acts[0].cues[1].lower_third);
    }

    #[test]
    fn lyrics_highlight_advances_with_time() {
        let cue = Cue::text("Song", "line one\nline two\nline three").with_duration(9.0);
        let cue_id = cue.id.clone();
        let mut engine = Engine::new(show_with(vec![cue]));
        engine.go(0);

        let first = engine.snapshot(0);
        let lyric = &first.acts[0].cues[0];
        assert_eq!(lyric.lyrics.len(), 3);
        assert_eq!(lyric.lyric_index, 0);
        assert_eq!(engine.state_of(&cue_id), CueState::Playing);

        let second = engine.snapshot(6_000);
        assert_eq!(second.acts[0].cues[0].lyric_index, 2);
    }
}
