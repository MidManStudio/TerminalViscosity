// ============================================================================
// NOTICE: Full documentation, design decisions, and fix history for this file
// live in docs/tv_proto.md, section "wire.rs"
// ============================================================================

//! Commands, events, and snapshots as they travel between client and server.
//!
//! Positions are fixed-point millimetres and velocities are centimetres per
//! second, so a balloon costs a fixed 24 bytes in a snapshot.

use crate::codec::{DecodeError, EncodeError, Reader, Writer};
use crate::{MAX_BALLOONS_PER_SNAPSHOT, MAX_CHAMBERS, MAX_PLAYERS};

/// Index of a connected player.
pub type PlayerId = u8;
/// Server-assigned balloon identifier.
pub type BalloonId = u16;
/// Index into the compound table.
pub type CompoundId = u16;

const TAG_SNAPSHOT: u8 = 0x01;
const TAG_CMD_THROW: u8 = 0x10;
const TAG_CMD_INPUT: u8 = 0x11;

/// A bit of the `buttons` byte of an input command: the jump button is held.
pub const BUTTON_JUMP: u8 = 1;
/// A bit of the `buttons` byte: the jetpack is held, which the client asks for by a second tap of the jump button
/// that is not let go. Flying needs fuel, and the simulation does not read this bit without it.
pub const BUTTON_JET: u8 = 2;
/// A bit of the `buttons` byte: dash forward, the way the player faces. A dash is one event, and the client holds
/// its bit for a single tick.
pub const BUTTON_DASH_FORWARD: u8 = 4;
/// A bit of the `buttons` byte: dash backward.
pub const BUTTON_DASH_BACK: u8 = 8;
/// A bit of the `buttons` byte: dash to the left.
pub const BUTTON_DASH_LEFT: u8 = 16;
/// A bit of the `buttons` byte: dash to the right.
pub const BUTTON_DASH_RIGHT: u8 = 32;

/// A bit of the `moves` byte of a player in a snapshot: the jetpack is burning.
pub const MOVE_JETTING: u8 = 1;
/// A bit of the `moves` byte: the player is in a dash.
pub const MOVE_DASHING: u8 = 2;
const TAG_EVT_DETONATE: u8 = 0x20;
const TAG_EVENT_LIST: u8 = 0x21;

/// Bytes one balloon occupies inside a snapshot.
pub const BALLOON_STATE_BYTES: usize = 24;
/// Bytes one player occupies inside a snapshot.
pub const PLAYER_STATE_BYTES: usize = 21;
/// Bytes of snapshot header (tag, tick, player count, balloon count).
pub const SNAPSHOT_HEADER_BYTES: usize = 7;

/// Turns a heading in radians into the wire form: a full turn is 65536, so the
/// resolution is about 0.005 degrees and the value wraps by itself.
pub fn yaw_to_q(radians: f32) -> u16 {
    let turns = radians / std::f32::consts::TAU;
    let wrapped = turns - turns.floor();
    ((wrapped * 65536.0) as u32 & 0xFFFF) as u16
}

/// The heading of a wire value, in radians from 0 up to a full turn.
pub fn q_to_yaw(q: u16) -> f32 {
    q as f32 / 65536.0 * std::f32::consts::TAU
}

/// How many states a balloon can burst as: it splashes, explodes or turns to gas.
pub const BURST_STATES: u8 = 3;
/// How many kinds there are across the states. The kinds of each state follow those of the one before it.
pub const BURST_KINDS: u8 = 15;
/// Where the kinds of each state begin: five splash kinds, four exploder kinds and six gas kinds.
pub const BURST_KIND_FIRST: [u8; BURST_STATES as usize] = [0, 5, 9];

/// What a balloon will do when it lands, as the thrower's client worked it out from the mixture in it: a state and
/// one of the kinds of that state. The simulation reads only whether it is a gas, which takes no hit
/// points off at the burst, and carries the rest to the burst event.
#[derive(Debug, Clone, Copy, PartialEq, Eq, Default)]
pub struct BurstClass {
    /// 0 splash, 1 explode, 2 gas.
    pub state: u8,
    /// The kind, counted across all the states, see [`BURST_KIND_FIRST`].
    pub kind: u8,
}

impl BurstClass {
    /// A splash of the plain kind, which is what a balloon of water is.
    pub const PLAIN: BurstClass = BurstClass { state: 0, kind: 0 };

    /// Whether the state is one there is and the kind is one of that state's, which also says that it is a kind
    /// there is, because the kinds of the last state end at `BURST_KINDS`.
    pub fn is_valid(&self) -> bool {
        if self.state >= BURST_STATES {
            return false;
        }
        let first = BURST_KIND_FIRST[self.state as usize];
        let end = BURST_KIND_FIRST
            .get(self.state as usize + 1)
            .copied()
            .unwrap_or(BURST_KINDS);
        (first..end).contains(&self.kind)
    }

    fn write(&self, w: &mut Writer) {
        w.u8(self.state);
        w.u8(self.kind);
    }

    fn read(r: &mut Reader<'_>) -> Result<Self, DecodeError> {
        let class = BurstClass {
            state: r.u8()?,
            kind: r.u8()?,
        };
        if !class.is_valid() {
            return Err(DecodeError::BadValue("burst class"));
        }
        Ok(class)
    }
}

/// Kinds of status, as they go on the wire. 0 is no status, and fills an unused place.
pub const STATUS_NONE: u8 = 0;
/// Drains hit points while it lasts.
pub const STATUS_BURNING: u8 = 1;
/// Drains hit points while it lasts.
pub const STATUS_CORRODING: u8 = 2;
/// Stops the player throwing while it lasts.
pub const STATUS_CHOKING: u8 = 3;
/// Slows the player's walk while it lasts.
pub const STATUS_DROWSY: u8 = 4;
/// How many kinds of status there are, counting none.
pub const STATUS_KINDS: u8 = 5;

/// How a balloon kills, or how a player was knocked out: none in particular.
pub const DEATH_NONE: u8 = 0;
/// Knocked out by being soaked, as a balloon of water does.
pub const DEATH_SOAKED: u8 = 1;
/// Knocked out by being melted, as an acid does.
pub const DEATH_MELTED: u8 = 2;
/// Knocked out by being burned.
pub const DEATH_BURNED: u8 = 3;
/// Knocked out by a blast.
pub const DEATH_BLOWN: u8 = 4;
/// Knocked out by being suffocated, as a gas does.
pub const DEATH_SUFFOCATED: u8 = 5;
/// The number of ways there are, one more than the last.
pub const DEATH_KINDS: u8 = 6;
/// Most statuses one balloon carries.
pub const MAX_STATUSES: usize = 2;

/// The bit of a kind of status in the set of them that a snapshot carries for a player: burning is the first bit and
/// drowsy the fourth. No status has a bit.
pub fn status_bit(kind: u8) -> u8 {
    if (STATUS_BURNING..STATUS_KINDS).contains(&kind) {
        1 << (kind - STATUS_BURNING)
    } else {
        0
    }
}

/// A status that a balloon puts on a player it bursts on, as the thrower's client worked it out.
#[derive(Debug, Clone, Copy, PartialEq, Eq, Default)]
pub struct StatusHit {
    /// Which status, one of the `STATUS_` kinds. 0 means this place is not used.
    pub kind: u8,
    /// How strong, from 0 to 255 for 0 to 1.
    pub power_q: u8,
    /// How long it lasts, in tenths of a second.
    pub tenths: u8,
}

/// What a balloon does to a player it bursts on, as the thrower's client worked it out from the mixture in it:
/// the hit points it takes off at a point blank, how volatile it is, and up to [`MAX_STATUSES`] statuses. The
/// simulation has no table of the compounds, and does what a throw says.
#[derive(Debug, Clone, Copy, PartialEq, Eq, Default)]
pub struct Harm {
    /// Hit points taken off at a point blank, before volatility adds to it.
    pub damage: u8,
    /// 0 to 255 for 0 to 1, which adds to the damage and to the reach of the burst.
    pub volatility_q: u8,
    /// How it kills a player whose last hit points it takes, `DEATH_NONE` to `DEATH_SUFFOCATED`.
    pub death: u8,
    /// The statuses, in the places that are used.
    pub statuses: [StatusHit; MAX_STATUSES],
}

impl Harm {
    /// What a balloon of water does: 20 hit points, which is the simulation's `DAMAGE_BASE_HP`, and nothing else.
    pub const PLAIN: Harm = Harm {
        damage: 20,
        volatility_q: 0,
        death: DEATH_NONE,
        statuses: [StatusHit {
            kind: 0,
            power_q: 0,
            tenths: 0,
        }; MAX_STATUSES],
    };

    /// Whether every status is one of the kinds there are, and the way it kills is one of the ways.
    pub fn is_valid(&self) -> bool {
        self.death < DEATH_KINDS && self.statuses.iter().all(|s| s.kind < STATUS_KINDS)
    }

    fn write(&self, w: &mut Writer) {
        w.u8(self.damage);
        w.u8(self.volatility_q);
        w.u8(self.death);
        for s in &self.statuses {
            w.u8(s.kind);
            w.u8(s.power_q);
            w.u8(s.tenths);
        }
    }

    fn read(r: &mut Reader<'_>) -> Result<Self, DecodeError> {
        let damage = r.u8()?;
        let volatility_q = r.u8()?;
        let death = r.u8()?;
        let mut statuses = [StatusHit::default(); MAX_STATUSES];
        for s in &mut statuses {
            *s = StatusHit {
                kind: r.u8()?,
                power_q: r.u8()?,
                tenths: r.u8()?,
            };
        }
        let harm = Harm {
            damage,
            volatility_q,
            death,
            statuses,
        };
        if !harm.is_valid() {
            return Err(DecodeError::BadValue("status kind or death"));
        }
        Ok(harm)
    }
}

/// One sealed compartment of a balloon.
#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub struct Chamber {
    /// What the compartment holds.
    pub compound: CompoundId,
    /// Fill volume in millilitres.
    pub volume_ml: u16,
}

/// The crafted contents of one balloon. Membranes sit between neighbouring chambers.
#[derive(Debug, Clone, PartialEq, Eq)]
pub struct Recipe {
    /// One to [`MAX_CHAMBERS`] chambers.
    pub chambers: Vec<Chamber>,
}

impl Recipe {
    fn write(&self, w: &mut Writer) {
        w.u8(self.chambers.len() as u8);
        for c in &self.chambers {
            w.u16(c.compound);
            w.u16(c.volume_ml);
        }
    }

    fn read(r: &mut Reader<'_>) -> Result<Self, DecodeError> {
        let n = r.u8()? as usize;
        if n == 0 {
            return Err(DecodeError::BadValue("chamber count"));
        }
        if n > MAX_CHAMBERS {
            return Err(DecodeError::TooMany {
                got: n,
                max: MAX_CHAMBERS,
            });
        }
        let mut chambers = Vec::with_capacity(n);
        for _ in 0..n {
            chambers.push(Chamber {
                compound: r.u16()?,
                volume_ml: r.u16()?,
            });
        }
        Ok(Self { chambers })
    }
}

/// Client to server.
#[derive(Debug, Clone, PartialEq, Eq)]
pub enum Command {
    /// Throw a balloon. The recipe travels with the throw until an inventory design exists.
    Throw {
        /// Which slot of the thrower's loadout the balloon came from. It comes back in the
        /// balloon's `flags`, so every client can pick the drawing that goes with it.
        slot: u8,
        /// What the balloon becomes when it lands, as the thrower worked it out from its whole mixture.
        burst: BurstClass,
        /// What it does to a player it bursts on, as the thrower worked it out from its whole mixture.
        harm: Harm,
        /// Contents of the balloon.
        recipe: Recipe,
        /// Aim direction, not required to be normalized.
        dir: [i16; 3],
        /// 0 to 255, mapped to launch speed by the simulation.
        power: u8,
    },
    /// What the player is doing with the walking controls this tick. The simulation moves
    /// the player, so the client only says where it wants to go and which way it faces.
    Input {
        /// Stick forward, from -127 (back) to 127 (forward).
        forward: i8,
        /// Stick sideways, from -127 (left) to 127 (right).
        strafe: i8,
        /// Heading, see [`yaw_to_q`]. Zero faces -z and a quarter turn faces +x.
        yaw_q: u16,
        /// The buttons held, one bit each, see [`BUTTON_JUMP`]. Bits nobody has given a meaning
        /// are ignored.
        buttons: u8,
    },
}

impl Command {
    /// Encodes the command to wire bytes.
    pub fn encode(&self) -> Vec<u8> {
        let mut w = Writer::with_capacity(32);
        match self {
            Command::Throw {
                slot,
                burst,
                harm,
                recipe,
                dir,
                power,
            } => {
                w.u8(TAG_CMD_THROW);
                w.u8(*slot);
                burst.write(&mut w);
                harm.write(&mut w);
                recipe.write(&mut w);
                for d in dir {
                    w.i16(*d);
                }
                w.u8(*power);
            }
            Command::Input {
                forward,
                strafe,
                yaw_q,
                buttons,
            } => {
                w.u8(TAG_CMD_INPUT);
                w.i8(*forward);
                w.i8(*strafe);
                w.u16(*yaw_q);
                w.u8(*buttons);
            }
        }
        w.finish()
    }

    /// Decodes one command, rejecting truncated, malformed, or trailing bytes.
    pub fn decode(bytes: &[u8]) -> Result<Self, DecodeError> {
        let mut r = Reader::new(bytes);
        let out = match r.u8()? {
            TAG_CMD_THROW => {
                let slot = r.u8()?;
                let burst = BurstClass::read(&mut r)?;
                let harm = Harm::read(&mut r)?;
                let recipe = Recipe::read(&mut r)?;
                let dir = [r.i16()?, r.i16()?, r.i16()?];
                let power = r.u8()?;
                Command::Throw {
                    slot,
                    burst,
                    harm,
                    recipe,
                    dir,
                    power,
                }
            }
            TAG_CMD_INPUT => Command::Input {
                forward: r.i8()?,
                strafe: r.i8()?,
                yaw_q: r.u16()?,
                buttons: r.u8()?,
            },
            t => return Err(DecodeError::BadTag(t)),
        };
        r.finish()?;
        Ok(out)
    }
}

/// Server to client, once per occurrence.
#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum Event {
    /// A balloon burst.
    Detonate {
        /// Which balloon.
        balloon: BalloonId,
        /// Dominant compound, used to pick effect colors.
        compound: CompoundId,
        /// 0 to 255, where 255 is fully volatile.
        volatility_q: u8,
        /// What the balloon became, as its thrower said.
        burst: BurstClass,
        /// Impact point in millimetres.
        pos_mm: [i32; 3],
        /// Area-of-effect radius in millimetres.
        radius_mm: u32,
    },
}

impl Event {
    fn write(&self, w: &mut Writer) {
        match self {
            Event::Detonate {
                balloon,
                compound,
                volatility_q,
                burst,
                pos_mm,
                radius_mm,
            } => {
                w.u8(TAG_EVT_DETONATE);
                w.u16(*balloon);
                w.u16(*compound);
                w.u8(*volatility_q);
                burst.write(w);
                for p in pos_mm {
                    w.i32(*p);
                }
                w.u32(*radius_mm);
            }
        }
    }

    fn read(r: &mut Reader<'_>) -> Result<Self, DecodeError> {
        match r.u8()? {
            TAG_EVT_DETONATE => Ok(Event::Detonate {
                balloon: r.u16()?,
                compound: r.u16()?,
                volatility_q: r.u8()?,
                burst: BurstClass::read(r)?,
                pos_mm: [r.i32()?, r.i32()?, r.i32()?],
                radius_mm: r.u32()?,
            }),
            t => Err(DecodeError::BadTag(t)),
        }
    }
}

/// Encodes a batch of events into one datagram payload.
pub fn encode_events(events: &[Event]) -> Result<Vec<u8>, EncodeError> {
    if events.len() > u8::MAX as usize {
        return Err(EncodeError::TooMany {
            got: events.len(),
            max: u8::MAX as usize,
        });
    }
    let mut w = Writer::with_capacity(2 + events.len() * 22);
    w.u8(TAG_EVENT_LIST);
    w.u8(events.len() as u8);
    for e in events {
        e.write(&mut w);
    }
    Ok(w.finish())
}

/// Decodes a batch produced by [`encode_events`].
pub fn decode_events(bytes: &[u8]) -> Result<Vec<Event>, DecodeError> {
    let mut r = Reader::new(bytes);
    match r.u8()? {
        TAG_EVENT_LIST => {}
        t => return Err(DecodeError::BadTag(t)),
    }
    let n = r.u8()? as usize;
    // Each event needs at least one byte, so a count beyond the remainder is hostile.
    if n > r.remaining() {
        return Err(DecodeError::UnexpectedEnd);
    }
    let mut out = Vec::with_capacity(n);
    for _ in 0..n {
        out.push(Event::read(&mut r)?);
    }
    r.finish()?;
    Ok(out)
}

/// High-level state of one balloon in flight. Soft-body nodes are never sent.
#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub struct BalloonState {
    /// Balloon identifier.
    pub id: BalloonId,
    /// Who threw it.
    pub owner: PlayerId,
    /// Dominant compound, for rendering.
    pub compound: CompoundId,
    /// Position in millimetres.
    pub pos_mm: [i32; 3],
    /// Velocity in centimetres per second.
    pub vel_cms: [i16; 3],
    /// The loadout slot the balloon was thrown from.
    pub flags: u8,
}

/// One player as the other clients see them.
#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub struct PlayerState {
    /// Player index.
    pub id: PlayerId,
    /// Position of the feet in millimetres.
    pub pos_mm: [i32; 3],
    /// Heading, see [`yaw_to_q`].
    pub yaw_q: u16,
    /// Hit points left, from [`crate::MAX_HEALTH`] down to 0. A player at 0 is knocked out.
    pub hp: u8,
    /// The statuses on the player, one bit each, see [`status_bit`].
    pub statuses: u8,
    /// What the jetpack is doing, one bit each, see [`MOVE_JETTING`]. Bits nobody has given a meaning are refused.
    pub moves: u8,
    /// Fuel left in the jetpack, from 0 (empty) to 255 (full).
    pub fuel_q: u8,
    /// How much of the dash wait is left, from 0 (ready to dash) to 255 (just dashed).
    pub dash_q: u8,
    /// How a knocked-out player was knocked out, `DEATH_NONE` to `DEATH_SUFFOCATED`, and `DEATH_NONE` while standing.
    pub death: u8,
}

/// Authoritative world state sent at the snapshot rate.
#[derive(Debug, Clone, PartialEq, Eq)]
pub struct Snapshot {
    /// Simulation tick this snapshot describes.
    pub tick: u32,
    /// Players in the match, ordered by id.
    pub players: Vec<PlayerState>,
    /// Balloons in flight, in creation order.
    pub balloons: Vec<BalloonState>,
}

impl Snapshot {
    /// Encodes the snapshot. Fails if it would not fit one datagram.
    pub fn encode(&self) -> Result<Vec<u8>, EncodeError> {
        if self.balloons.len() > MAX_BALLOONS_PER_SNAPSHOT {
            return Err(EncodeError::TooMany {
                got: self.balloons.len(),
                max: MAX_BALLOONS_PER_SNAPSHOT,
            });
        }
        if self.players.len() > MAX_PLAYERS {
            return Err(EncodeError::TooMany {
                got: self.players.len(),
                max: MAX_PLAYERS,
            });
        }
        let mut w = Writer::with_capacity(
            SNAPSHOT_HEADER_BYTES
                + self.players.len() * PLAYER_STATE_BYTES
                + self.balloons.len() * BALLOON_STATE_BYTES,
        );
        w.u8(TAG_SNAPSHOT);
        w.u32(self.tick);
        w.u8(self.players.len() as u8);
        w.u8(self.balloons.len() as u8);
        for p in &self.players {
            w.u8(p.id);
            for c in p.pos_mm {
                w.i32(c);
            }
            w.u16(p.yaw_q);
            w.u8(p.hp);
            w.u8(p.statuses);
            w.u8(p.moves);
            w.u8(p.fuel_q);
            w.u8(p.dash_q);
            w.u8(p.death);
        }
        for b in &self.balloons {
            w.u16(b.id);
            w.u8(b.owner);
            w.u16(b.compound);
            for p in b.pos_mm {
                w.i32(p);
            }
            for v in b.vel_cms {
                w.i16(v);
            }
            w.u8(b.flags);
        }
        Ok(w.finish())
    }

    /// Decodes a snapshot, rejecting truncated, oversized, or trailing input.
    pub fn decode(bytes: &[u8]) -> Result<Self, DecodeError> {
        let mut r = Reader::new(bytes);
        match r.u8()? {
            TAG_SNAPSHOT => {}
            t => return Err(DecodeError::BadTag(t)),
        }
        let tick = r.u32()?;
        let players_n = r.u8()? as usize;
        let n = r.u8()? as usize;
        if players_n > MAX_PLAYERS {
            return Err(DecodeError::TooMany {
                got: players_n,
                max: MAX_PLAYERS,
            });
        }
        if n > MAX_BALLOONS_PER_SNAPSHOT {
            return Err(DecodeError::TooMany {
                got: n,
                max: MAX_BALLOONS_PER_SNAPSHOT,
            });
        }
        let mut players = Vec::with_capacity(players_n);
        for _ in 0..players_n {
            players.push(PlayerState {
                id: r.u8()?,
                pos_mm: [r.i32()?, r.i32()?, r.i32()?],
                yaw_q: r.u16()?,
                hp: r.u8()?,
                statuses: {
                    let bits = r.u8()?;
                    if bits > 0b1111 {
                        return Err(DecodeError::BadValue("player statuses"));
                    }
                    bits
                },
                moves: {
                    let bits = r.u8()?;
                    if bits > MOVE_JETTING | MOVE_DASHING {
                        return Err(DecodeError::BadValue("player moves"));
                    }
                    bits
                },
                fuel_q: r.u8()?,
                dash_q: r.u8()?,
                death: {
                    let kind = r.u8()?;
                    if kind >= DEATH_KINDS {
                        return Err(DecodeError::BadValue("player death"));
                    }
                    kind
                },
            });
        }
        let mut balloons = Vec::with_capacity(n);
        for _ in 0..n {
            balloons.push(BalloonState {
                id: r.u16()?,
                owner: r.u8()?,
                compound: r.u16()?,
                pos_mm: [r.i32()?, r.i32()?, r.i32()?],
                vel_cms: [r.i16()?, r.i16()?, r.i16()?],
                flags: r.u8()?,
            });
        }
        r.finish()?;
        Ok(Self {
            tick,
            players,
            balloons,
        })
    }
}
