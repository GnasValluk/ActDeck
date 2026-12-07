//! MIDI / OSC integration skeleton.
//!
//! Real device I/O lands after v1.0. These types define the mapping layer so the
//! UI and engine can already "think" in trigger sources.

use serde::{Deserialize, Serialize};

#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
#[serde(tag = "kind", rename_all = "snake_case")]
pub enum MidiMessage {
    NoteOn {
        channel: u8,
        note: u8,
        velocity: u8,
    },
    NoteOff {
        channel: u8,
        note: u8,
    },
    ControlChange {
        channel: u8,
        controller: u8,
        value: u8,
    },
}

impl MidiMessage {
    pub fn note_on(channel: u8, note: u8, velocity: u8) -> Self {
        Self::NoteOn {
            channel: channel & 0x0F,
            note,
            velocity,
        }
    }

    pub fn is_trigger(&self) -> bool {
        matches!(
            self,
            Self::NoteOn {
                velocity: 1..=127,
                ..
            }
        )
    }
}

#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
#[serde(untagged)]
pub enum OscValue {
    Float(f32),
    Int(i32),
    Text(String),
}

#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
pub struct OscMessage {
    pub address: String,
    pub args: Vec<OscValue>,
}

impl OscMessage {
    pub fn new(address: impl Into<String>) -> Self {
        Self {
            address: address.into(),
            args: Vec::new(),
        }
    }

    pub fn trigger(address: impl Into<String>) -> Self {
        Self {
            address: address.into(),
            args: vec![OscValue::Int(1)],
        }
    }

    pub fn is_trigger(&self) -> bool {
        match self.args.first() {
            Some(OscValue::Int(value)) => *value > 0,
            Some(OscValue::Float(value)) => *value > 0.0,
            _ => false,
        }
    }
}

#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
#[serde(tag = "source", rename_all = "snake_case")]
pub enum MappingSource {
    MidiNote { channel: u8, note: u8 },
    MidiControl { channel: u8, controller: u8 },
    Osc { address: String },
    Hotkey { key: String },
}

#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
pub struct Mapping {
    pub source: MappingSource,
    pub cue_id: String,
    pub label: String,
}

impl Mapping {
    pub fn new(source: MappingSource, cue_id: impl Into<String>) -> Self {
        Self {
            source,
            cue_id: cue_id.into(),
            label: String::new(),
        }
    }

    pub fn matches_midi(&self, message: &MidiMessage) -> bool {
        match (&self.source, message) {
            (
                MappingSource::MidiNote { channel, note },
                MidiMessage::NoteOn {
                    channel: msg_channel,
                    note: msg_note,
                    velocity,
                },
            ) => channel == msg_channel && note == msg_note && *velocity > 0,
            (
                MappingSource::MidiControl {
                    channel,
                    controller,
                },
                MidiMessage::ControlChange {
                    channel: msg_channel,
                    controller: msg_controller,
                    value,
                },
            ) => channel == msg_channel && controller == msg_controller && *value > 0,
            _ => false,
        }
    }

    pub fn matches_osc(&self, message: &OscMessage) -> bool {
        matches!(
            (&self.source, message),
            (MappingSource::Osc { address }, OscMessage { address: msg_address, .. })
                if address == msg_address
        )
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn note_on_triggers_mapping() {
        let mapping = Mapping::new(
            MappingSource::MidiNote {
                channel: 1,
                note: 36,
            },
            "cue-1",
        );
        assert!(mapping.matches_midi(&MidiMessage::note_on(1, 36, 100)));
        assert!(!mapping.matches_midi(&MidiMessage::note_on(1, 36, 0)));
        assert!(!mapping.matches_midi(&MidiMessage::note_on(2, 36, 100)));
    }

    #[test]
    fn osc_trigger() {
        let mapping = Mapping::new(
            MappingSource::Osc {
                address: "/actdeck/go".to_string(),
            },
            "cue-1",
        );
        assert!(mapping.matches_osc(&OscMessage::trigger("/actdeck/go")));
        assert!(!mapping.matches_osc(&OscMessage::trigger("/other")));
    }
}
