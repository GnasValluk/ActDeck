//! ActDeck core: domain model, cue engine and snapshots.
//!
//! This crate has no UI, audio or OS dependencies so it can be tested quickly
//! and reused by the FFI layer, CLI and remote server.

pub mod engine;
pub mod model;

pub use engine::{
    ActSnapshot, CueSnapshot, CueState, DeckPageSnapshot, Engine, EngineSnapshot, OutputsSnapshot,
    PadSnapshot, ScreenSnapshot,
};
pub use model::*;
