//! Cue engine: the single source of truth for show playback state.
//!
//! The engine never reads the system clock. Every command receives `now_ms`
//! (monotonic milliseconds relative to app start), which makes timing
//! deterministic and easy to test with a fake clock.

use std::collections::HashMap;

use serde::{Deserialize, Serialize};

use crate::model::{Cue, CueKind, CueLocation, FollowMode, ScreenOutput, Show, TriggerMode};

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
    pub looped: bool,
    pub trigger_label: String,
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
                Some(runtime) if runtime.state == CueState::Playing => match runtime.ends_at_ms {
                    Some(ends_at) if now_ms >= ends_at => {
                        runtime.state = CueState::Done;
                        runtime.ends_at_ms = None;
                        true
                    }
                    _ => false,
                },
                _ => false,
            };
            if did_finish {
                finished.push(id);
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
        let duration = runtime
            .and_then(|runtime| runtime.duration_secs)
            .unwrap_or_else(|| cue.duration_secs());

        let (elapsed_secs, remaining_secs) = match runtime {
            Some(Runtime {
                state: CueState::Playing,
                started_at_ms: Some(started_at),
                ends_at_ms: Some(ends_at),
                ..
            }) => {
                let elapsed = now_ms.saturating_sub(*started_at) as f64 / 1000.0;
                let remaining = ends_at.saturating_sub(now_ms) as f64 / 1000.0;
                (elapsed.min(duration), remaining.min(duration))
            }
            _ => (0.0, duration),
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
            looped: cue.params.looped,
            trigger_label: cue.trigger.mode.label().to_string(),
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
            CueKind::Control | CueKind::Group => {
                // Groups/control cues will spawn child cues in a later milestone.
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

    fn stop_all_runtime(&mut self) {
        for runtime in self.runtime.values_mut() {
            if runtime.state.is_active() {
                runtime.state = CueState::Done;
            }
            runtime.ends_at_ms = None;
        }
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
}
