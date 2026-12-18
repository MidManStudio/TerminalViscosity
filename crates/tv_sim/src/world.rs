// ============================================================================
// NOTICE: Full documentation, design decisions, and fix history for this file
// live in docs/tv_sim.md, section "world.rs"
// ============================================================================

//! The authoritative world: players walking a round arena, balloons in flight, a
//! fixed tick, and the events each tick produces.

use crate::balloon::{dominant_compound, impact_outcome, total_volume_ml, validate_recipe};
use crate::chem::ChemBackend;
use crate::rng::SplitMix64;
use tv_proto::wire::{
    q_to_yaw, status_bit, BalloonState, BurstClass, Command, Event, Harm, PlayerId, PlayerState,
    Snapshot, StatusHit, STATUS_BURNING, STATUS_CHOKING, STATUS_CORRODING, STATUS_DROWSY,
};
use tv_proto::{
    BalloonId, Recipe, BUTTON_DASH_BACK, BUTTON_DASH_FORWARD, BUTTON_DASH_LEFT, BUTTON_DASH_RIGHT,
    BUTTON_JET, BUTTON_JUMP, DEATH_BURNED, DEATH_MELTED, MAX_BALLOONS_PER_SNAPSHOT, MAX_HEALTH,
    MAX_PLAYERS, MAX_STATUSES, MOVE_DASHING, MOVE_JETTING,
};

/// Simulation ticks per second.
pub const TICK_HZ: u32 = 60;
/// Seconds per tick.
pub const DT: f32 = 1.0 / 60.0;
/// Downward acceleration in metres per second squared.
pub const GRAVITY: f32 = 9.81;

/// Radius of the round arena floor in metres. The client draws its walls here, and a
/// self-test in the client checks that both sides agree on the number.
pub const ARENA_RADIUS_M: f32 = 20.0;
/// Walking speed at full stick, in metres per second. Placeholder, same as the lab.
pub const WALK_SPEED_MS: f32 = 3.2;
/// How far from the arena wall the centre of a player has to stay, in metres.
pub const PLAYER_RADIUS_M: f32 = 0.3;
/// Upward speed of a jump in metres per second, the lab's: about a 46 cm jump, over in 0.6 s.
pub const JUMP_SPEED_MS: f32 = 3.0;
/// Ticks without an input command after which a walking player stops, so a client that
/// goes quiet does not leave its player running.
pub const INPUT_TIMEOUT_TICKS: u8 = 30;
/// How far from the vertical line through a player a balloon has to be to hit them, in
/// metres. A little more than the round belly of the lab-coat character. A first guess.
pub const PLAYER_BODY_RADIUS_M: f32 = 0.4;
/// How high a player's body reaches above the feet, in metres: the character is 1.94 m tall.
pub const PLAYER_BODY_HEIGHT_M: f32 = 1.9;
/// Hit points a direct hit takes off when the balloon has no volatility. A first guess:
/// five plain balloons knock a player out.
pub const DAMAGE_BASE_HP: f32 = 20.0;
/// Hit points that full volatility adds to a direct hit, on top of [`DAMAGE_BASE_HP`], so
/// the worst balloon takes off a full set of hit points. Volatility is 0 until compounds
/// are shared with the server, so for now nothing adds it.
pub const DAMAGE_VOLATILE_HP: f32 = 80.0;
/// Hit points per second that a burning or a corroding status takes off at full power. A first guess:
/// the worst status, sulfuric acid at 0.6 for 6 seconds, takes off 36.
pub const STATUS_DRAIN_HP_PER_S: f32 = 10.0;
/// The state of a balloon that has turned to gas, as the wire counts it.
const GAS_STATE: u8 = 2;
/// How much of the walking speed a drowsy status at full power takes away: half. A first guess.
pub const DROWSY_SLOW: f32 = 0.5;
/// Seconds of flight a full tank gives. A first guess.
pub const JET_FUEL_SECONDS: f32 = 3.0;
/// Seconds on the floor it takes to fill an empty tank. The tank fills only while the player stands on the floor.
/// A first guess.
pub const JET_RECHARGE_SECONDS: f32 = 2.5;
/// How hard the jetpack pushes up, in metres a second each second, on top of what gravity takes away. A first guess.
pub const JET_ACCEL_MS2: f32 = 18.0;
/// The fastest the jetpack climbs, in metres a second. A first guess.
pub const JET_CLIMB_MS: f32 = 4.0;
/// The height of the feet above which the jetpack does not push, in metres. A first guess.
pub const JET_CEILING_M: f32 = 8.0;
/// How fast a dash goes, in metres a second. A first guess.
pub const DASH_SPEED_MS: f32 = 12.0;
/// How many ticks a dash lasts: a fifth of a second, which at the speed above is 2.4 m. A first guess.
pub const DASH_TICKS: u8 = 12;
/// Ticks from the start of a dash to the next one that can start: 1.2 seconds. A first guess.
pub const DASH_COOLDOWN_TICKS: u8 = 72;
/// Ticks a knocked-out player stays down before coming back at their spawn point with
/// full hit points: three seconds. A first guess.
pub const RESPAWN_TICKS: u16 = 180;
/// How long a cloud of gas stays where it burst, in ticks: 4 seconds. The client draws it for as long. A first guess.
pub const CLOUD_TICKS: u16 = 240;
/// Ticks from one time a cloud puts its statuses on the players inside it to the next: half a second. A first guess.
pub const CLOUD_PERIOD_TICKS: u16 = 30;
/// Clouds at once. A gas that bursts when there are this many takes the place of the oldest.
pub const MAX_CLOUDS: usize = 6;

// Placeholder launch rules: where a balloon leaves the hand, and how fast it goes.
const THROW_HEIGHT_M: f32 = 1.5;
const THROW_REACH_M: f32 = 0.5;
const SPEED_PER_POWER: f32 = 0.1;

// Where each player slot starts: eight points on a ring of 14 m, facing the middle.
// Constants instead of sine and cosine, so spawning cannot differ between machines.
const SPAWN_POINTS: [([f32; 2], u16); MAX_PLAYERS] = [
    ([0.0, 14.0], 0),
    ([9.8995, 9.8995], 57_344),
    ([14.0, 0.0], 49_152),
    ([9.8995, -9.8995], 40_960),
    ([0.0, -14.0], 32_768),
    ([-9.8995, -9.8995], 24_576),
    ([-14.0, 0.0], 16_384),
    ([-9.8995, 9.8995], 8_192),
];

#[derive(Debug, Clone)]
struct Balloon {
    id: BalloonId,
    owner: PlayerId,
    slot: u8,
    /// What it becomes when it lands, as its thrower said. Carried to the burst. Only whether it is a gas is read.
    burst: BurstClass,
    /// What it does to a player it bursts on, as its thrower said.
    harm: Harm,
    recipe: Recipe,
    pos: [f32; 3],
    vel: [f32; 3],
}

/// A cloud of gas that is left where a gas balloon burst. For its time it puts the statuses of the balloon on every
/// player who is not knocked out and is inside its reach, again and again.
#[derive(Debug, Clone, Copy)]
struct Cloud {
    pos: [f32; 3],
    /// How far from `pos` a player is reached, in metres.
    reach: f32,
    /// Ticks left before it is gone.
    left: u16,
    statuses: [StatusHit; MAX_STATUSES],
}

#[derive(Debug, Clone, Copy)]
struct Player {
    /// Position on the floor: x, then z.
    pos: [f32; 2],
    /// Height of the feet above the floor, in metres, and how fast it is changing.
    y: f32,
    vy: f32,
    yaw_q: u16,
    forward: i8,
    strafe: i8,
    /// The buttons held, see [`BUTTON_JUMP`].
    buttons: u8,
    /// Ticks since the last input command, saturating.
    quiet: u8,
    /// Hit points left. At 0 the player is knocked out: they cannot walk, jump or throw, and
    /// balloons do not hit them.
    hp: u8,
    /// Ticks left before a knocked-out player returns, 0 while standing.
    down: u16,
    /// How the player was knocked out, `DEATH_NONE` to `DEATH_SUFFOCATED`. It means something only while `hp` is 0.
    cause: u8,
    /// The statuses on the player, one place for each kind of status.
    status: [StatusState; 4],
    /// Hit points taken off by statuses that are not a whole one yet. It is not cleared when the player is knocked out:
    /// a part of a hit point that is left over is of no account.
    drain: f32,
    /// Fuel in the jetpack, from 0 (empty) to 1 (full). The last tick of a burn can leave it a hair under 0, which is
    /// empty as well.
    fuel: f32,
    /// Ticks left before a dash can start, 0 when one can.
    dash_cd: u8,
    /// Ticks of the dash that are left, 0 when not dashing.
    dash_left: u8,
    /// How fast the dash moves the player along the floor, in metres a second. It is fixed when the dash starts, so
    /// turning during a dash does not bend it.
    dash_vel: [f32; 2],
    /// What the jetpack and the legs did this tick, see [`MOVE_JETTING`].
    moves: u8,
}

/// A status on a player: how strong, from 0 to 255, and the ticks that it has left. No ticks left is no status.
#[derive(Debug, Clone, Copy, Default)]
struct StatusState {
    power_q: u8,
    left: u16,
}

impl Player {
    /// The strength of a kind of status on the player, from 0 to 1, and 0 when it is not on them: a status that has
    /// run out has no strength left.
    fn status_power(&self, kind: u8) -> f32 {
        self.status[(kind - STATUS_BURNING) as usize].power_q as f32 / 255.0
    }

    /// Jumps from the floor, flies on the jetpack and falls, for one tick. The jetpack pushes only while the
    /// button is held, there is fuel and the feet are under the ceiling; it burns fuel while it pushes, and the
    /// tank fills again on the floor.
    fn fly(&mut self) {
        let jetting = self.buttons & BUTTON_JET != 0 && self.fuel > 0.0 && self.y < JET_CEILING_M;
        if jetting {
            self.moves |= MOVE_JETTING;
            self.fuel -= DT / JET_FUEL_SECONDS;
        } else if self.y <= 0.0 {
            self.fuel = (self.fuel + DT / JET_RECHARGE_SECONDS).min(1.0);
        }
        if self.buttons & BUTTON_JUMP != 0 && self.y <= 0.0 {
            self.vy = JUMP_SPEED_MS;
        }
        if self.vy != 0.0 || self.y > 0.0 || jetting {
            self.vy -= GRAVITY * DT;
            if jetting {
                self.vy = (self.vy + JET_ACCEL_MS2 * DT).min(JET_CLIMB_MS);
            }
            self.y += self.vy * DT;
            if self.y <= 0.0 {
                self.y = 0.0;
                self.vy = 0.0;
            }
        }
    }

    /// Counts the wait for the dash down, and starts a dash if a dash button is held and the wait is over. The dash
    /// goes the way the buttons say, as seen from where the player faces, and not faster along a diagonal.
    fn start_dash(&mut self) {
        self.dash_cd = self.dash_cd.saturating_sub(1);
        if self.dash_cd > 0 {
            return;
        }
        let held = |bit: u8| f32::from(self.buttons & bit != 0);
        let ahead_by = held(BUTTON_DASH_FORWARD) - held(BUTTON_DASH_BACK);
        let right_by = held(BUTTON_DASH_RIGHT) - held(BUTTON_DASH_LEFT);
        let len = (ahead_by * ahead_by + right_by * right_by).sqrt();
        if len == 0.0 {
            return;
        }
        let (sin, cos) = q_to_yaw(self.yaw_q).sin_cos();
        let (ahead, right) = ([sin, -cos], [cos, sin]);
        let speed = DASH_SPEED_MS * (1.0 - DROWSY_SLOW * self.status_power(STATUS_DROWSY)) / len;
        self.dash_vel = [
            (right[0] * right_by + ahead[0] * ahead_by) * speed,
            (right[1] * right_by + ahead[1] * ahead_by) * speed,
        ];
        self.dash_left = DASH_TICKS;
        self.dash_cd = DASH_COOLDOWN_TICKS;
    }

    /// How fast the stick walks the player along the floor, in metres a second, and slower when drowsy.
    fn walk_velocity(&self) -> [f32; 2] {
        if self.forward == 0 && self.strafe == 0 {
            return [0.0; 2];
        }
        let (sin, cos) = q_to_yaw(self.yaw_q).sin_cos();
        // Yaw 0 looks toward -z and a quarter turn looks toward +x.
        let ahead = [sin, -cos];
        let right = [cos, sin];
        let f = self.forward as f32 / 127.0;
        let s = self.strafe as f32 / 127.0;
        let wish = [right[0] * s + ahead[0] * f, right[1] * s + ahead[1] * f];
        let len = (wish[0] * wish[0] + wish[1] * wish[1]).sqrt();
        let scale = if len > 1.0 { 1.0 / len } else { 1.0 };
        let speed = WALK_SPEED_MS * (1.0 - DROWSY_SLOW * self.status_power(STATUS_DROWSY));
        [wish[0] * scale * speed, wish[1] * scale * speed]
    }

    /// The statuses on the player, one bit each.
    fn status_bits(&self) -> u8 {
        let mut bits = 0;
        for kind in STATUS_BURNING..=STATUS_DROWSY {
            if self.status_power(kind) > 0.0 {
                bits |= status_bit(kind);
            }
        }
        bits
    }

    /// Puts a status on the player. One that is on them already becomes the stronger of the two and lasts the longer.
    fn add_status(&mut self, kind: u8, power_q: u8, ticks: u16) {
        let s = &mut self.status[(kind - STATUS_BURNING) as usize];
        s.power_q = s.power_q.max(power_q);
        s.left = s.left.max(ticks);
    }

    /// One tick of what is on the player: burning and corroding take hit points off, a second at a time, and each
    /// status runs down. A status that takes the last hit point knocks the player out. A player who is knocked out has
    /// no status, because none is put on one who is.
    fn tick_status(&mut self) {
        let was_up = self.hp > 0;
        let power = self.status_power(STATUS_BURNING) + self.status_power(STATUS_CORRODING);
        self.drain += power * STATUS_DRAIN_HP_PER_S * DT;
        let whole = self.drain.floor();
        if whole >= 1.0 {
            self.drain -= whole;
            self.hp = self.hp.saturating_sub(whole.min(255.0) as u8);
        }
        for s in &mut self.status {
            s.left = s.left.saturating_sub(1);
            if s.left == 0 {
                s.power_q = 0;
            }
        }
        if was_up && self.hp == 0 {
            self.down = RESPAWN_TICKS;
            // Burned if the fire was the stronger of the two, melted if the acid was.
            self.cause = if self.status_power(STATUS_BURNING) >= self.status_power(STATUS_CORRODING)
            {
                DEATH_BURNED
            } else {
                DEATH_MELTED
            };
            self.status = [StatusState::default(); 4];
        }
    }
}

/// A throw, as the world takes it from a command.
struct Throw<'a> {
    slot: u8,
    burst: BurstClass,
    harm: Harm,
    recipe: &'a Recipe,
    dir: [i16; 3],
    power: u8,
}

/// Authoritative simulation state, generic over the chemistry backend.
#[derive(Debug)]
pub struct World<C: ChemBackend> {
    tick: u32,
    rng: SplitMix64,
    next_id: BalloonId,
    players: [Option<Player>; MAX_PLAYERS],
    balloons: Vec<Balloon>,
    clouds: Vec<Cloud>,
    events: Vec<Event>,
    rejected: u32,
    chem: C,
}

/// How far `at` is from the body of a player, in metres: 0 inside it. The body is a
/// cylinder of [`PLAYER_BODY_RADIUS_M`] standing on the feet, [`PLAYER_BODY_HEIGHT_M`] high.
fn body_distance(p: &Player, at: [f32; 3]) -> f32 {
    let dx = at[0] - p.pos[0];
    let dz = at[2] - p.pos[1];
    let side = ((dx * dx + dz * dz).sqrt() - PLAYER_BODY_RADIUS_M).max(0.0);
    let top = p.y + PLAYER_BODY_HEIGHT_M;
    let up = if at[1] < p.y {
        p.y - at[1]
    } else if at[1] > top {
        at[1] - top
    } else {
        0.0
    };
    (side * side + up * up).sqrt()
}

fn mm(metres: f32) -> i32 {
    (metres * 1000.0).round() as i32
}

fn cms(metres_per_s: f32) -> i16 {
    ((metres_per_s * 100.0).round() as i32).clamp(i16::MIN as i32, i16::MAX as i32) as i16
}

impl<C: ChemBackend> World<C> {
    /// Creates an empty world. The seed feeds the RNG that chemistry backends may draw from.
    pub fn new(seed: u64, chem: C) -> Self {
        Self {
            tick: 0,
            rng: SplitMix64::new(seed),
            next_id: 0,
            players: [None; MAX_PLAYERS],
            balloons: Vec::new(),
            clouds: Vec::new(),
            events: Vec::new(),
            rejected: 0,
            chem,
        }
    }

    /// Ticks completed so far.
    pub fn tick(&self) -> u32 {
        self.tick
    }

    /// Balloons currently in flight.
    pub fn balloon_count(&self) -> usize {
        self.balloons.len()
    }

    /// Players that have joined, which happens on the first command a player sends.
    pub fn player_count(&self) -> usize {
        self.players.iter().flatten().count()
    }

    /// Commands refused so far (bad recipe, zero aim, too many balloons, or a player id
    /// beyond [`MAX_PLAYERS`]).
    pub fn rejected(&self) -> u32 {
        self.rejected
    }

    /// Mutable access to the RNG, for chemistry backends that need randomness.
    pub fn rng_mut(&mut self) -> &mut SplitMix64 {
        &mut self.rng
    }

    /// Applies `commands` in order, then advances the world by one tick.
    pub fn step(&mut self, commands: &[(PlayerId, Command)]) {
        for (player, cmd) in commands {
            if !self.join(*player) {
                self.rejected += 1;
                continue;
            }
            match cmd {
                Command::Throw {
                    slot,
                    burst,
                    harm,
                    recipe,
                    dir,
                    power,
                } => self.throw(
                    *player,
                    Throw {
                        slot: *slot,
                        burst: *burst,
                        harm: *harm,
                        recipe,
                        dir: *dir,
                        power: *power,
                    },
                ),
                Command::Input {
                    forward,
                    strafe,
                    yaw_q,
                    buttons,
                } => {
                    if let Some(p) = self.players[*player as usize].as_mut() {
                        p.forward = *forward;
                        p.strafe = *strafe;
                        p.yaw_q = *yaw_q;
                        p.buttons = *buttons;
                        p.quiet = 0;
                    }
                }
            }
        }
        self.walk();
        self.integrate();
        self.clouds_step();
        self.tick = self.tick.wrapping_add(1);
    }

    /// Makes sure `id` is in the match, putting a new player on the spawn point of that
    /// slot, facing the middle of the arena. Every command joins its sender this way, so
    /// calling it first is only needed to learn where the player starts. Returns false for
    /// an id the match has no room for.
    pub fn join(&mut self, id: PlayerId) -> bool {
        let Some(slot) = self.players.get_mut(id as usize) else {
            return false;
        };
        if slot.is_none() {
            let (pos, yaw_q) = SPAWN_POINTS[id as usize];
            *slot = Some(Player {
                pos,
                y: 0.0,
                vy: 0.0,
                yaw_q,
                forward: 0,
                strafe: 0,
                buttons: 0,
                quiet: INPUT_TIMEOUT_TICKS,
                hp: MAX_HEALTH,
                down: 0,
                status: [StatusState::default(); 4],
                drain: 0.0,
                fuel: 1.0,
                cause: 0,
                dash_cd: 0,
                dash_left: 0,
                dash_vel: [0.0; 2],
                moves: 0,
            });
        }
        true
    }

    /// Moves every player by the stick and buttons they last sent: a jump if the button is held
    /// on the floor, which cannot be repeated in the air, the jetpack, a dash, and a walk, which goes on in the air
    /// as on the floor but gives way to a dash while it lasts. Keeps them inside the arena. A knocked-out player does not move on
    /// their own, and when their time is up they come back at their spawn point.
    fn walk(&mut self) {
        for (id, slot) in self.players.iter_mut().enumerate() {
            let Some(p) = slot else {
                continue;
            };
            p.quiet = p.quiet.saturating_add(1);
            if p.quiet >= INPUT_TIMEOUT_TICKS || p.hp == 0 {
                p.forward = 0;
                p.strafe = 0;
                p.buttons = 0;
            }
            if p.hp == 0 {
                p.down = p.down.saturating_sub(1);
                if p.down == 0 {
                    p.pos = SPAWN_POINTS[id].0;
                    p.hp = MAX_HEALTH;
                }
            }
            p.tick_status();
            p.moves = 0;
            p.fly();
            p.start_dash();
            let vel = if p.dash_left > 0 {
                p.moves |= MOVE_DASHING;
                p.dash_left -= 1;
                p.dash_vel
            } else {
                p.walk_velocity()
            };
            if vel == [0.0; 2] {
                continue;
            }
            p.pos[0] += vel[0] * DT;
            p.pos[1] += vel[1] * DT;
            let limit = ARENA_RADIUS_M - PLAYER_RADIUS_M;
            let dist = (p.pos[0] * p.pos[0] + p.pos[1] * p.pos[1]).sqrt();
            if dist > limit {
                p.pos[0] *= limit / dist;
                p.pos[1] *= limit / dist;
            }
        }
    }

    fn throw(&mut self, owner: PlayerId, t: Throw) {
        let Throw {
            slot,
            burst,
            harm,
            recipe,
            dir,
            power,
        } = t;
        let len = {
            let [x, y, z] = dir.map(|d| d as f32);
            (x * x + y * y + z * z).sqrt()
        };
        if validate_recipe(recipe).is_err()
            || !burst.is_valid()
            || !harm.is_valid()
            || len == 0.0
            || self.balloons.len() >= MAX_BALLOONS_PER_SNAPSHOT
        {
            self.rejected += 1;
            return;
        }
        let Some(thrower) = self.players[owner as usize] else {
            self.rejected += 1;
            return;
        };
        // A knocked-out player cannot throw, and neither can one who is choking.
        if thrower.hp == 0 || thrower.status_power(STATUS_CHOKING) > 0.0 {
            self.rejected += 1;
            return;
        }
        let aim = dir.map(|d| d as f32 / len);
        let speed = power as f32 * SPEED_PER_POWER;
        let id = self.next_id;
        self.next_id = self.next_id.wrapping_add(1);
        self.balloons.push(Balloon {
            id,
            owner,
            slot,
            burst,
            harm,
            recipe: recipe.clone(),
            pos: [
                thrower.pos[0] + aim[0] * THROW_REACH_M,
                thrower.y + THROW_HEIGHT_M + aim[1] * THROW_REACH_M,
                thrower.pos[1] + aim[2] * THROW_REACH_M,
            ],
            vel: aim.map(|a| a * speed),
        });
    }

    fn integrate(&mut self) {
        let Self {
            balloons,
            events,
            chem,
            players,
            clouds,
            ..
        } = self;
        balloons.retain_mut(|b| {
            // Semi-implicit Euler: update velocity first, then position.
            b.vel[1] -= GRAVITY * DT;
            for axis in 0..3 {
                b.pos[axis] += b.vel[axis] * DT;
            }
            // A balloon that reaches the wall bursts on it, at the height it hit.
            let dist = (b.pos[0] * b.pos[0] + b.pos[2] * b.pos[2]).sqrt();
            let hit_wall = dist > ARENA_RADIUS_M;
            // A balloon that reaches a standing player bursts on them. Its own thrower is never
            // hit by it, and a knocked-out player is not either.
            let hit_player = !hit_wall
                && b.pos[1] > 0.0
                && players.iter().enumerate().any(|(id, p)| {
                    id != b.owner as usize
                        && p.is_some_and(|p| p.hp > 0 && body_distance(&p, b.pos) <= 0.0)
                });
            if !hit_wall && !hit_player && b.pos[1] > 0.0 {
                return true;
            }
            if hit_wall {
                b.pos[0] *= ARENA_RADIUS_M / dist;
                b.pos[2] *= ARENA_RADIUS_M / dist;
            }
            let outcome = impact_outcome(&b.recipe, chem);
            // The volatility is the larger of what the world works out and what the thrower said.
            let volatility = outcome
                .volatility
                .max(b.harm.volatility_q as f32 / 255.0)
                .clamp(0.0, 1.0);
            // Placeholder area-of-effect rule: base radius plus volume scaled by volatility.
            let radius = 500.0 + total_volume_ml(&b.recipe) as f32 * (1.0 + 4.0 * volatility);
            let height = if hit_wall || hit_player {
                b.pos[1].max(0.0)
            } else {
                0.0
            };
            // Everyone near enough, bar the thrower, loses hit points: the most at the point of
            // the burst, down to nothing at the edge of its radius.
            let at = [b.pos[0], height, b.pos[2]];
            let reach = radius / 1000.0;
            // A gas takes off no hit points at the burst: what it does is its statuses.
            let most = if b.burst.state == GAS_STATE {
                0.0
            } else {
                b.harm.damage as f32 + DAMAGE_VOLATILE_HP * volatility
            };
            for (id, slot) in players.iter_mut().enumerate() {
                let Some(p) = slot else {
                    continue;
                };
                if id == b.owner as usize || p.hp == 0 {
                    continue;
                }
                let d = body_distance(p, at);
                if d >= reach {
                    continue;
                }
                let dealt = (most * (1.0 - d / reach)).round() as u8;
                p.hp = p.hp.saturating_sub(dealt);
                if p.hp == 0 {
                    p.down = RESPAWN_TICKS;
                    p.cause = b.harm.death;
                    p.status = [StatusState::default(); 4];
                } else {
                    // Whoever is in reach has the statuses put on them, at full strength.
                    for hit in b.harm.statuses {
                        if hit.kind != 0 && hit.tenths > 0 {
                            let ticks = hit.tenths as u16 * (TICK_HZ as u16) / 10;
                            p.add_status(hit.kind, hit.power_q, ticks);
                        }
                    }
                }
            }
            // A gas stays where it burst, and goes on putting its statuses on whoever is in it.
            if b.burst.state == GAS_STATE {
                if clouds.len() >= MAX_CLOUDS {
                    clouds.remove(0);
                }
                clouds.push(Cloud {
                    pos: at,
                    reach,
                    left: CLOUD_TICKS,
                    statuses: b.harm.statuses,
                });
            }
            events.push(Event::Detonate {
                balloon: b.id,
                compound: dominant_compound(&b.recipe),
                volatility_q: (volatility * 255.0).round() as u8,
                burst: b.burst,
                pos_mm: [mm(b.pos[0]), mm(height), mm(b.pos[2])],
                radius_mm: radius as u32,
            });
            false
        });
    }

    /// Runs the clouds of gas on by a tick: every `CLOUD_PERIOD_TICKS` each puts its statuses on every player inside its
    /// reach who is not knocked out, the thrower included, and when its time is up it is gone.
    fn clouds_step(&mut self) {
        let Self {
            clouds, players, ..
        } = self;
        for c in clouds.iter_mut() {
            c.left -= 1;
            if c.left % CLOUD_PERIOD_TICKS != 0 {
                continue;
            }
            for p in players.iter_mut().flatten() {
                if p.hp == 0 || body_distance(p, c.pos) >= c.reach {
                    continue;
                }
                for hit in c.statuses {
                    if hit.kind != 0 && hit.tenths > 0 {
                        let ticks = hit.tenths as u16 * (TICK_HZ as u16) / 10;
                        p.add_status(hit.kind, hit.power_q, ticks);
                    }
                }
            }
        }
        clouds.retain(|c| c.left > 0);
    }

    /// How many clouds of gas there are.
    pub fn cloud_count(&self) -> usize {
        self.clouds.len()
    }

    /// Takes the events produced since the last call.
    pub fn drain_events(&mut self) -> Vec<Event> {
        std::mem::take(&mut self.events)
    }

    /// Current state in wire form.
    pub fn snapshot(&self) -> Snapshot {
        Snapshot {
            tick: self.tick,
            players: self
                .players
                .iter()
                .enumerate()
                .filter_map(|(id, p)| {
                    p.map(|p| PlayerState {
                        id: id as PlayerId,
                        pos_mm: [mm(p.pos[0]), mm(p.y), mm(p.pos[1])],
                        yaw_q: p.yaw_q,
                        hp: p.hp,
                        statuses: p.status_bits(),
                        moves: p.moves,
                        fuel_q: (p.fuel * 255.0).round() as u8,
                        dash_q: ((p.dash_cd as u32 * 255 + DASH_COOLDOWN_TICKS as u32 - 1)
                            / DASH_COOLDOWN_TICKS as u32) as u8,
                        death: if p.hp == 0 { p.cause } else { 0 },
                    })
                })
                .collect(),
            balloons: self
                .balloons
                .iter()
                .map(|b| BalloonState {
                    id: b.id,
                    owner: b.owner,
                    compound: dominant_compound(&b.recipe),
                    pos_mm: b.pos.map(mm),
                    vel_cms: b.vel.map(cms),
                    flags: b.slot,
                })
                .collect(),
        }
    }

    /// FNV-1a hash of everything that defines the simulation state. Two runs
    /// with the same seed and commands must produce the same value.
    pub fn state_hash(&self) -> u64 {
        let mut h = Fnv::new();
        h.u64(self.tick as u64);
        h.u64(self.rng.state());
        h.u64(self.next_id as u64);
        h.u64(self.rejected as u64);
        for (id, p) in self.players.iter().enumerate() {
            if let Some(p) = p {
                h.u64(id as u64);
                h.u64(p.yaw_q as u64);
                h.u64(p.forward as u8 as u64);
                h.u64(p.strafe as u8 as u64);
                h.u64(p.quiet as u64);
                h.u64(p.buttons as u64);
                h.u64(p.hp as u64);
                h.u64(p.down as u64);
                h.u64(p.cause as u64);
                for s in p.status {
                    h.u64(s.power_q as u64);
                    h.u64(s.left as u64);
                }
                h.u64(p.drain.to_bits() as u64);
                h.u64(p.fuel.to_bits() as u64);
                h.u64(p.dash_cd as u64);
                h.u64(p.dash_left as u64);
                h.u64(p.dash_vel[0].to_bits() as u64);
                h.u64(p.dash_vel[1].to_bits() as u64);
                // The speed up is hashed with the height: with the jetpack the one no longer follows from the other.
                h.u64(p.vy.to_bits() as u64);
                h.u64(p.y.to_bits() as u64);
                h.u64(p.pos[0].to_bits() as u64);
                h.u64(p.pos[1].to_bits() as u64);
            }
        }
        for c in &self.clouds {
            h.u64(c.left as u64);
            for v in c.pos {
                h.u64(v.to_bits() as u64);
            }
            h.u64(c.reach.to_bits() as u64);
            for s in c.statuses {
                h.u64(s.kind as u64);
                h.u64(s.power_q as u64);
                h.u64(s.tenths as u64);
            }
        }
        for b in &self.balloons {
            h.u64(b.id as u64);
            h.u64(b.owner as u64);
            h.u64(b.slot as u64);
            // The kind says its state, so the state is not hashed on its own.
            h.u64(b.burst.kind as u64);
            for c in &b.recipe.chambers {
                h.u64(c.compound as u64);
                h.u64(c.volume_ml as u64);
            }
            for v in b.pos.iter().chain(b.vel.iter()) {
                h.u64(v.to_bits() as u64);
            }
        }
        h.finish()
    }
}

struct Fnv(u64);

impl Fnv {
    fn new() -> Self {
        Fnv(0xcbf2_9ce4_8422_2325)
    }

    fn u64(&mut self, v: u64) {
        for byte in v.to_le_bytes() {
            self.0 ^= byte as u64;
            self.0 = self.0.wrapping_mul(0x0000_0100_0000_01B3);
        }
    }

    fn finish(&self) -> u64 {
        self.0
    }
}
