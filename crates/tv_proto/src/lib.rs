// ============================================================================
// NOTICE: Full documentation, design decisions, and fix history for this file
// live in docs/tv_proto.md, section "lib.rs"
// ============================================================================

//! Wire protocol and balloon art codec for Terminal Viscosity.
//!
//! No dependencies. Every decoder returns an error on bad input and never
//! panics, so it is safe to point at untrusted network bytes.

pub mod art;
pub mod codec;
pub mod wire;

pub use codec::DecodeError;
pub use wire::{
    q_to_yaw, status_bit, yaw_to_q, BalloonId, BalloonState, BurstClass, Chamber, Command,
    CompoundId, Event, Harm, PlayerId, PlayerState, Recipe, Snapshot, StatusHit, BURST_KINDS,
    BURST_KIND_FIRST, BURST_STATES, BUTTON_DASH_BACK, BUTTON_DASH_FORWARD, BUTTON_DASH_LEFT,
    BUTTON_DASH_RIGHT, BUTTON_JET, BUTTON_JUMP, DEATH_BLOWN, DEATH_BURNED, DEATH_KINDS,
    DEATH_MELTED, DEATH_NONE, DEATH_SOAKED, DEATH_SUFFOCATED, MAX_STATUSES, MOVE_DASHING,
    MOVE_JETTING, STATUS_BURNING, STATUS_CHOKING, STATUS_CORRODING, STATUS_DROWSY, STATUS_KINDS,
    STATUS_NONE,
};

/// Bumped whenever an encoded layout changes.
pub const PROTOCOL_VERSION: u16 = 8;

/// Largest datagram payload the snapshot encoder is allowed to produce.
/// 1200 bytes stays under the usual path MTU once IP and UDP/QUIC headers are added.
pub const MAX_PAYLOAD_BYTES: usize = 1200;

/// Most balloons that fit in one snapshot datagram next to a full player list:
/// 7 header bytes + 8 players * 21 + 40 balloons * 24 = 1135 bytes.
pub const MAX_BALLOONS_PER_SNAPSHOT: usize = 40;

/// Most players one match holds, and so the most in one snapshot.
pub const MAX_PLAYERS: usize = 8;

/// Most chambers one balloon recipe may carry.
pub const MAX_CHAMBERS: usize = 4;

/// Hit points a player starts with and is brought back to after a knock-out. A first guess.
/// A snapshot carries a player's hit points as one byte, and zero means knocked out.
pub const MAX_HEALTH: u8 = 100;
