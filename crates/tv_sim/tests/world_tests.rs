// ============================================================================
// NOTICE: Full documentation, design decisions, and fix history for this file
// live in docs/tv_sim.md, section "world_tests.rs"
// ============================================================================

//! World tests: determinism, players walking, balloon flight, rejected commands, and the
//! snapshot budget.
use tv_proto::{
    status_bit, DEATH_BLOWN, DEATH_BURNED, DEATH_KINDS, DEATH_MELTED, DEATH_NONE, DEATH_SOAKED,
    DEATH_SUFFOCATED, STATUS_BURNING, STATUS_CHOKING, STATUS_CORRODING,
};
use tv_proto::{
    Chamber, Command, Event, Recipe, Snapshot, BUTTON_DASH_BACK, BUTTON_DASH_FORWARD,
    BUTTON_DASH_LEFT, BUTTON_DASH_RIGHT, BUTTON_JET, BUTTON_JUMP, MAX_BALLOONS_PER_SNAPSHOT,
    MAX_HEALTH, MAX_PAYLOAD_BYTES, MAX_PLAYERS, MOVE_DASHING, MOVE_JETTING, STATUS_DROWSY,
};
use tv_sim::testkit::{scripted_commands, synthetic_chem};
use tv_sim::{
    ChemBackend, NullChem, Outcome, SplitMix64, TableChem, World, ARENA_RADIUS_M,
    CLOUD_PERIOD_TICKS, CLOUD_TICKS, DAMAGE_BASE_HP, DASH_COOLDOWN_TICKS, DASH_SPEED_MS,
    DASH_TICKS, INPUT_TIMEOUT_TICKS, JET_ACCEL_MS2, JET_CEILING_M, JET_CLIMB_MS, JET_FUEL_SECONDS,
    JET_RECHARGE_SECONDS, JUMP_SPEED_MS, MAX_CLOUDS, PLAYER_RADIUS_M, RESPAWN_TICKS, TICK_HZ,
    WALK_SPEED_MS,
};

fn simple_recipe() -> Recipe {
    Recipe {
        chambers: vec![Chamber {
            compound: 1,
            volume_ml: 100,
        }],
    }
}

fn throw(slot: u8, dir: [i16; 3], power: u8) -> Command {
    Command::Throw {
        slot,
        burst: tv_proto::BurstClass::PLAIN,
        harm: tv_proto::Harm::PLAIN,
        recipe: simple_recipe(),
        dir,
        power,
    }
}

fn lob(power: u8) -> Command {
    throw(0, [0, 1000, 0], power)
}

fn walk(forward: i8, strafe: i8, yaw_q: u16) -> Command {
    Command::Input {
        forward,
        strafe,
        yaw_q,
        buttons: 0,
    }
}

/// A player standing still with the jump button held.
fn jump() -> Command {
    Command::Input {
        forward: 0,
        strafe: 0,
        yaw_q: 0,
        buttons: BUTTON_JUMP,
    }
}

/// Where the feet of player `id` are above the floor, in millimetres.
fn height<C: ChemBackend>(w: &World<C>, id: u8) -> i32 {
    w.snapshot()
        .players
        .into_iter()
        .find(|p| p.id == id)
        .expect("player has not joined")
        .pos_mm[1]
}

/// Where player `id` is, in millimetres on the floor (x, z).
fn at<C: ChemBackend>(w: &World<C>, id: u8) -> [i32; 2] {
    let p = w
        .snapshot()
        .players
        .into_iter()
        .find(|p| p.id == id)
        .expect("player has not joined");
    [p.pos_mm[0], p.pos_mm[2]]
}

fn run_script(seed: u64, ticks: u32) -> (Vec<u64>, usize) {
    let mut world = World::new(seed, synthetic_chem(16, 7));
    let mut script_rng = SplitMix64::new(seed ^ 0xA5A5);
    let mut hashes = Vec::new();
    let mut detonations = 0;
    for t in 0..ticks {
        let cmds = scripted_commands(&mut script_rng, t, 4, 16);
        world.step(&cmds);
        detonations += world.drain_events().len();
        hashes.push(world.state_hash());
    }
    (hashes, detonations)
}

#[test]
fn same_seed_gives_identical_state_every_tick() {
    let (a, da) = run_script(42, 1200);
    let (b, db) = run_script(42, 1200);
    assert_eq!(a, b);
    assert_eq!(da, db);
    assert!(
        da > 0,
        "script never detonated anything, test proves nothing"
    );
}

#[test]
fn different_seed_gives_different_state() {
    let (a, _) = run_script(1, 300);
    let (b, _) = run_script(2, 300);
    assert_ne!(a.last(), b.last());
}

#[test]
fn scripted_match_moves_players_and_keeps_them_in_the_arena() {
    let mut world = World::new(5, synthetic_chem(16, 7));
    let mut script_rng = SplitMix64::new(5 ^ 0xA5A5);
    for t in 0..2400 {
        world.step(&scripted_commands(&mut script_rng, t, 4, 16));
        for p in world.snapshot().players {
            let [x, z] = [p.pos_mm[0] as f32 / 1000.0, p.pos_mm[2] as f32 / 1000.0];
            assert!(
                (x * x + z * z).sqrt() <= ARENA_RADIUS_M - PLAYER_RADIUS_M + 0.002,
                "player {} left the arena at tick {t}",
                p.id
            );
        }
    }
    assert_eq!(world.player_count(), 4);
    let moved = (0..4u8)
        .filter(|&i| at(&world, i) != at(&fresh_spawn(i), i))
        .count();
    assert!(moved >= 3, "the script barely moved anyone");
}

/// A world where only `id` has joined, so its spawn point can be read back. It joins by
/// throwing, because an input command would replace the heading it spawned with.
fn fresh_spawn(id: u8) -> World<NullChem> {
    let mut w = World::new(0, NullChem);
    w.step(&[(id, lob(10))]);
    w
}

#[test]
fn player_joins_on_the_first_command_at_its_spawn_point() {
    let mut w = World::new(0, NullChem);
    assert_eq!(w.player_count(), 0);
    w.step(&[(3, lob(10))]);
    assert_eq!(w.player_count(), 1);
    let p = w.snapshot().players[0];
    assert_eq!(p.id, 3);
    assert_eq!(p.pos_mm, [9900, 0, -9900]);
    // Facing the middle of the arena, which for this spawn is a heading of 135 degrees.
    assert_eq!(p.yaw_q, 40_960);
    // An input command carries its own heading, which replaces the spawn heading.
    w.step(&[(3, walk(0, 0, 777))]);
    assert_eq!(w.snapshot().players[0].yaw_q, 777);
}

#[test]
fn joining_puts_a_player_on_the_spawn_point_without_any_command() {
    let mut w = World::new(0, NullChem);
    assert!(w.join(6));
    assert_eq!(w.player_count(), 1);
    let p = w.snapshot().players[0];
    assert_eq!((p.id, p.pos_mm, p.yaw_q), (6, [-14_000, 0, 0], 16_384));
    // Joining again changes nothing, and a walking player is not put back.
    for _ in 0..30 {
        w.step(&[(6, walk(127, 0, 16_384))]);
    }
    let moved = w.snapshot().players[0].pos_mm;
    assert!(w.join(6));
    assert_eq!(w.snapshot().players[0].pos_mm, moved);
    // There is no room beyond the player limit.
    assert!(!w.join(MAX_PLAYERS as u8));
    assert_eq!(w.player_count(), 1);
}

#[test]
fn every_spawn_point_is_on_the_ring_facing_the_middle() {
    for id in 0..MAX_PLAYERS as u8 {
        let w = fresh_spawn(id);
        let p = w.snapshot().players[0];
        let (x, z) = (p.pos_mm[0] as f32 / 1000.0, p.pos_mm[2] as f32 / 1000.0);
        assert!(
            ((x * x + z * z).sqrt() - 14.0).abs() < 0.01,
            "spawn {id} is off the ring"
        );
        // The direction the heading looks in, from the sim's own convention.
        let yaw = tv_proto::q_to_yaw(p.yaw_q);
        let (fx, fz) = (yaw.sin(), -yaw.cos());
        let toward_middle = -(x * fx + z * fz) / (x * x + z * z).sqrt();
        assert!(toward_middle > 0.999, "spawn {id} does not face the middle");
    }
}

#[test]
fn walking_forward_goes_at_walking_speed() {
    let mut w = World::new(0, NullChem);
    for _ in 0..TICK_HZ {
        w.step(&[(0, walk(127, 0, 0))]);
    }
    // Player 0 starts at z = 14 m facing -z, so one second forward is 3.2 m toward the middle.
    let [x, z] = at(&w, 0);
    assert_eq!(x, 0);
    let walked = 14_000 - z;
    let want = (WALK_SPEED_MS * 1000.0) as i32;
    assert!(
        (walked - want).abs() < 20,
        "walked {walked} mm, wanted about {want}"
    );
}

#[test]
fn strafing_and_diagonals_are_not_faster() {
    let mut a = World::new(0, NullChem);
    let mut b = World::new(0, NullChem);
    for _ in 0..TICK_HZ {
        // Heading 0 looks along -z, so a strafe to the right is toward +x.
        a.step(&[(0, walk(0, 127, 0))]);
        b.step(&[(0, walk(127, 127, 0))]);
    }
    let [ax, az] = at(&a, 0);
    assert!(
        ax > 3100 && ax < 3300 && az == 14_000,
        "strafe went to ({ax}, {az})"
    );
    let [bx, bz] = at(&b, 0);
    let dist = (((bx * bx) + (bz - 14_000) * (bz - 14_000)) as f32).sqrt();
    assert!(
        (dist - 3200.0).abs() < 30.0,
        "a diagonal covered {dist} mm in a second"
    );
}

#[test]
fn walking_follows_the_heading() {
    let mut w = World::new(0, NullChem);
    // A quarter turn faces +x.
    for _ in 0..TICK_HZ {
        w.step(&[(0, walk(127, 0, 16_384))]);
    }
    let [x, z] = at(&w, 0);
    assert!((x - 3200).abs() < 30, "x = {x}");
    assert!((z - 14_000).abs() < 30, "z = {z}");
}

#[test]
fn a_quiet_client_stops_walking() {
    let mut w = World::new(0, NullChem);
    w.step(&[(0, walk(127, 0, 0))]);
    for _ in 0..(INPUT_TIMEOUT_TICKS as u32 * 3) {
        w.step(&[]);
    }
    let [_, z] = at(&w, 0);
    let walked = (14_000 - z) as f32;
    let most = WALK_SPEED_MS * 1000.0 * INPUT_TIMEOUT_TICKS as f32 / TICK_HZ as f32;
    assert!(walked <= most + 5.0, "kept walking: {walked} mm");
    assert!(walked >= most * 0.9, "stopped too early: {walked} mm");
    let before = at(&w, 0);
    w.step(&[]);
    assert_eq!(at(&w, 0), before);
}

#[test]
fn the_wall_stops_players() {
    let mut w = World::new(0, NullChem);
    // Backwards from z = 14 m, away from the middle, for ten seconds.
    for _ in 0..(TICK_HZ * 10) {
        w.step(&[(0, walk(-127, 0, 0))]);
    }
    let [x, z] = at(&w, 0);
    let limit = ((ARENA_RADIUS_M - PLAYER_RADIUS_M) * 1000.0) as i32;
    assert_eq!(x, 0);
    assert!((z - limit).abs() <= 1, "z = {z}, wall at {limit}");
}

#[test]
fn sliding_along_the_wall_keeps_the_player_on_the_floor() {
    let mut w = World::new(0, NullChem);
    // Press into the wall at an angle for a long time.
    for _ in 0..(TICK_HZ * 30) {
        w.step(&[(0, walk(-127, 127, 0))]);
        let [x, z] = at(&w, 0);
        let dist = (((x as i64 * x as i64) + (z as i64 * z as i64)) as f64).sqrt();
        assert!(
            dist <= 19_700.0 + 1.5,
            "player at {dist} mm from the middle"
        );
    }
}

#[test]
fn lobbed_balloon_lands_and_detonates_once() {
    let mut w = World::new(0, NullChem);
    w.step(&[(0, lob(100))]);
    assert_eq!(w.balloon_count(), 1);
    let mut events = Vec::new();
    for _ in 0..(TICK_HZ * 4) {
        w.step(&[]);
        events.extend(w.drain_events());
    }
    assert_eq!(events.len(), 1);
    assert_eq!(w.balloon_count(), 0);
    match events[0] {
        Event::Detonate {
            pos_mm, balloon, ..
        } => {
            assert_eq!(pos_mm[1], 0);
            assert_eq!(balloon, 0);
            // Straight up from a player standing at (0, 14), so it comes back near there.
            assert!(pos_mm[0].abs() < 50 && (pos_mm[2] - 14_000).abs() < 50);
        }
    }
}

#[test]
fn a_throw_leaves_from_the_thrower() {
    let mut w = World::new(0, NullChem);
    // Player 2 stands at x = 14 m. Throw level, toward +z, at 10 m/s.
    w.step(&[(2, throw(1, [0, 0, 1000], 100))]);
    let b = w.snapshot().balloons[0];
    let tick = 10.0 / 60.0;
    assert!((b.pos_mm[0] - 14_000).abs() <= 1, "x = {}", b.pos_mm[0]);
    assert!(
        (b.pos_mm[2] as f32 - (500.0 + tick * 1000.0)).abs() < 3.0,
        "z = {}",
        b.pos_mm[2]
    );
    assert!(
        b.pos_mm[1] < 1500 && b.pos_mm[1] > 1480,
        "y = {}",
        b.pos_mm[1]
    );
    assert_eq!(b.owner, 2);

    // Thrown straight up it leaves half a metre higher, and has risen 10/60 m by the first tick.
    let mut w = World::new(0, NullChem);
    w.step(&[(2, throw(0, [0, 1000, 0], 100))]);
    let b = w.snapshot().balloons[0];
    let want = 1500.0 + 500.0 + tick * 1000.0;
    assert!(
        (b.pos_mm[1] as f32 - want).abs() < 5.0,
        "y = {}",
        b.pos_mm[1]
    );
    assert!((b.pos_mm[0] - 14_000).abs() <= 1 && b.pos_mm[2].abs() <= 1);
}

#[test]
fn the_state_hash_sees_where_players_are() {
    let mut a = World::new(3, NullChem);
    let mut b = World::new(3, NullChem);
    a.step(&[(0, walk(0, 0, 0))]);
    b.step(&[(0, walk(0, 0, 0))]);
    assert_eq!(a.state_hash(), b.state_hash());
    for _ in 0..10 {
        a.step(&[(0, walk(127, 0, 0))]);
        b.step(&[(0, walk(0, 0, 0))]);
    }
    assert_ne!(
        a.state_hash(),
        b.state_hash(),
        "walking left no mark on the hash"
    );
    // Same last input, different places: only the positions can tell them apart.
    for dir in [(127, 0), (0, 127)] {
        let mut here = World::new(3, NullChem);
        let mut there = World::new(3, NullChem);
        for _ in 0..10 {
            here.step(&[(0, walk(dir.0, dir.1, 0))]);
            there.step(&[(0, walk(0, 0, 0))]);
        }
        here.step(&[(0, walk(0, 0, 0))]);
        there.step(&[(0, walk(0, 0, 0))]);
        assert_ne!(
            here.state_hash(),
            there.state_hash(),
            "positions are not in the hash ({dir:?})"
        );
    }
    // A different heading with the same position is a different state too.
    let mut c = World::new(3, NullChem);
    let mut d = World::new(3, NullChem);
    c.step(&[(0, walk(0, 0, 100))]);
    d.step(&[(0, walk(0, 0, 200))]);
    assert_ne!(c.state_hash(), d.state_hash());
}

#[test]
fn the_slot_of_a_throw_comes_back_in_the_balloon_flags() {
    let mut w = World::new(0, NullChem);
    w.step(&[
        (0, throw(0, [0, 1000, 0], 50)),
        (0, throw(1, [0, 1000, 0], 50)),
        (1, throw(2, [0, 1000, 0], 50)),
    ]);
    let flags: Vec<u8> = w.snapshot().balloons.iter().map(|b| b.flags).collect();
    assert_eq!(flags, vec![0, 1, 2]);
}

#[test]
fn a_balloon_bursts_on_the_wall_at_the_height_it_hit() {
    let mut w = World::new(0, NullChem);
    // From (0, 14) level toward +z, away from the middle, at 20 m/s: the wall is 5.5 m on.
    w.step(&[(0, throw(0, [0, 0, 1000], 200))]);
    let mut events = Vec::new();
    for _ in 0..TICK_HZ {
        w.step(&[]);
        events.extend(w.drain_events());
    }
    assert_eq!(events.len(), 1, "it should have burst once");
    assert_eq!(w.balloon_count(), 0);
    let Event::Detonate { pos_mm, .. } = events[0];
    let dist = (((pos_mm[0] as i64).pow(2) + (pos_mm[2] as i64).pow(2)) as f64).sqrt();
    assert!(
        (dist - 20_000.0).abs() < 2.0,
        "burst {dist} mm from the middle"
    );
    assert!(
        pos_mm[1] > 900 && pos_mm[1] < 1400,
        "burst at height {}",
        pos_mm[1]
    );
}

#[test]
fn bad_commands_are_counted_and_ignored() {
    let mut w = World::new(0, NullChem);
    let empty = Command::Throw {
        slot: 0,
        burst: tv_proto::BurstClass::PLAIN,
        harm: tv_proto::Harm::PLAIN,
        recipe: Recipe { chambers: vec![] },
        dir: [0, 1, 0],
        power: 10,
    };
    let no_aim = throw(0, [0, 0, 0], 10);
    w.step(&[(0, empty), (0, no_aim)]);
    assert_eq!(w.rejected(), 2);
    assert_eq!(w.balloon_count(), 0);
}

#[test]
fn players_beyond_the_limit_are_refused() {
    let mut w = World::new(0, NullChem);
    w.step(&[
        (MAX_PLAYERS as u8, walk(1, 1, 1)),
        (200, lob(10)),
        (7, walk(0, 0, 0)),
    ]);
    assert_eq!(w.rejected(), 2);
    assert_eq!(w.player_count(), 1);
    assert_eq!(w.balloon_count(), 0);
}

#[test]
fn balloon_cap_matches_snapshot_capacity() {
    let mut w = World::new(0, NullChem);
    let cmds: Vec<_> = (0..MAX_BALLOONS_PER_SNAPSHOT + 5)
        .map(|_| (0u8, lob(10)))
        .collect();
    w.step(&cmds);
    assert_eq!(w.balloon_count(), MAX_BALLOONS_PER_SNAPSHOT);
    assert_eq!(w.rejected(), 5);
    let bytes = w.snapshot().encode().unwrap();
    assert!(bytes.len() <= MAX_PAYLOAD_BYTES);
    assert_eq!(Snapshot::decode(&bytes).unwrap(), w.snapshot());
}

#[test]
fn a_full_match_fits_one_datagram() {
    let mut w = World::new(0, NullChem);
    let mut cmds: Vec<_> = (0..MAX_PLAYERS as u8)
        .map(|id| (id, walk(0, 0, 0)))
        .collect();
    cmds.extend((0..MAX_BALLOONS_PER_SNAPSHOT).map(|i| ((i % MAX_PLAYERS) as u8, lob(10))));
    w.step(&cmds);
    let snap = w.snapshot();
    assert_eq!(snap.players.len(), MAX_PLAYERS);
    assert_eq!(snap.balloons.len(), MAX_BALLOONS_PER_SNAPSHOT);
    let bytes = snap.encode().unwrap();
    assert!(
        bytes.len() <= MAX_PAYLOAD_BYTES,
        "snapshot is {} bytes",
        bytes.len()
    );
    assert_eq!(Snapshot::decode(&bytes).unwrap(), snap);
}

#[test]
fn snapshot_reports_motion_in_wire_units() {
    let mut w = World::new(0, NullChem);
    w.step(&[(1, lob(100))]);
    let snap = w.snapshot();
    let b = snap.balloons[0];
    // 10 m/s straight up, minus one tick of gravity, in cm/s
    assert!(
        b.vel_cms[1] > 980 && b.vel_cms[1] < 1000,
        "vy = {}",
        b.vel_cms[1]
    );
    assert_eq!(b.owner, 1);
    assert!(b.pos_mm[1] > 1500);
}

#[test]
fn players_stand_on_the_floor_until_they_jump() {
    let mut w = World::new(0, NullChem);
    w.step(&[(0, walk(127, 0, 0))]);
    for _ in 0..120 {
        w.step(&[(0, walk(127, 127, 3000))]);
        assert_eq!(height(&w, 0), 0);
    }
}

#[test]
fn a_jump_goes_up_comes_down_and_lands_where_it_left() {
    let mut w = World::new(0, NullChem);
    w.step(&[(0, jump())]);
    let start = at(&w, 0);
    let mut peak = 0;
    let mut airborne_ticks = 0;
    for _ in 0..60 {
        w.step(&[]);
        peak = peak.max(height(&w, 0));
        if height(&w, 0) > 0 {
            airborne_ticks += 1;
        }
    }
    // v squared over twice gravity, from 3 m/s: 0.458 m, a little less for the tick it is counted in.
    let want = (JUMP_SPEED_MS * JUMP_SPEED_MS / (2.0 * 9.81) * 1000.0) as i32;
    assert!(
        (peak - want).abs() < 25,
        "peaked at {peak} mm, wanted about {want}"
    );
    assert_eq!(height(&w, 0), 0, "back on the floor");
    assert_eq!(at(&w, 0), start, "and where it left");
    // Up and down take 2 v over g seconds, about 37 ticks.
    assert!(
        (34..=40).contains(&airborne_ticks),
        "was in the air for {airborne_ticks} ticks"
    );
}

#[test]
fn there_is_no_jumping_in_the_air() {
    // Holding the button in the air does not lift the player higher than one jump does.
    let mut w = World::new(0, NullChem);
    w.step(&[(0, jump())]);
    let mut peak = 0;
    for _ in 0..30 {
        w.step(&[(0, jump())]);
        peak = peak.max(height(&w, 0));
    }
    assert!(
        peak < 480,
        "peaked at {peak} mm: a second jump started in the air"
    );
}

#[test]
fn holding_jump_jumps_again_on_landing() {
    let mut w = World::new(0, NullChem);
    let mut peaks = 0;
    let mut rising = false;
    let mut last = 0;
    for _ in 0..200 {
        w.step(&[(0, jump())]);
        let h = height(&w, 0);
        if h > last {
            rising = true;
        } else if h < last && rising {
            peaks += 1;
            rising = false;
        }
        last = h;
    }
    assert!(
        peaks >= 4,
        "only {peaks} jumps in 200 ticks of holding the button"
    );
}

#[test]
fn a_jump_without_the_button_held_goes_no_further_than_the_input_lasts() {
    // One input with the button, then nothing: the quiet timeout lets go of the button, so the
    // player does not hop for ever, and lands once.
    let mut w = World::new(0, NullChem);
    w.step(&[(0, jump())]);
    let mut landings = 0;
    let mut last = 0;
    for _ in 0..200 {
        w.step(&[]);
        let h = height(&w, 0);
        if h == 0 && last > 0 {
            landings += 1;
        }
        last = h;
    }
    assert_eq!(landings, 1);
}

#[test]
fn a_jump_does_not_stop_the_walk() {
    let mut w = World::new(0, NullChem);
    let cmd = Command::Input {
        forward: 127,
        strafe: 0,
        yaw_q: 0,
        buttons: BUTTON_JUMP,
    };
    for _ in 0..TICK_HZ {
        w.step(&[(0, cmd.clone())]);
    }
    let [_, z] = at(&w, 0);
    let walked = 14_000 - z;
    assert!(
        (walked - 3200).abs() < 25,
        "walked {walked} mm in a second of jumping"
    );
}

#[test]
fn a_throw_from_the_air_leaves_from_where_the_hand_is() {
    let mut w = World::new(0, NullChem);
    w.step(&[(0, jump())]);
    for _ in 0..18 {
        w.step(&[]);
    }
    let up = height(&w, 0);
    assert!(up > 350, "should be near the top, is at {up} mm");
    w.step(&[(0, throw(0, [0, 0, 1000], 100))]);
    let b = w.snapshot().balloons[0];
    let feet = height(&w, 0);
    // Level throw: the hand is 1.5 m above the feet, less a tick of gravity.
    assert!(
        (b.pos_mm[1] - (feet + 1500)).abs() < 30,
        "the balloon is at {} and the feet at {feet}",
        b.pos_mm[1]
    );
}

#[test]
fn the_state_hash_sees_the_height_and_the_buttons() {
    let mut a = World::new(3, NullChem);
    let mut b = World::new(3, NullChem);
    a.step(&[(0, jump())]);
    b.step(&[(0, walk(0, 0, 0))]);
    // The same input from here on, so only the height of one of them tells them apart.
    for _ in 0..5 {
        a.step(&[(0, walk(0, 0, 0))]);
        b.step(&[(0, walk(0, 0, 0))]);
    }
    assert!(height(&a, 0) > 0 && height(&b, 0) == 0);
    assert_ne!(
        a.state_hash(),
        b.state_hash(),
        "a jump in the air left no mark on the hash"
    );
    // A held button is a different state even when it changes nothing yet: two players in the air
    // at the same height, one holding the jump button, which cannot do anything up there.
    let mut c = World::new(3, NullChem);
    let mut d = World::new(3, NullChem);
    c.step(&[(0, jump())]);
    d.step(&[(0, jump())]);
    for _ in 0..5 {
        c.step(&[(0, walk(0, 0, 0))]);
        d.step(&[(0, walk(0, 0, 0))]);
    }
    c.step(&[(0, walk(0, 0, 0))]);
    d.step(&[(0, jump())]);
    assert_eq!(
        height(&c, 0),
        height(&d, 0),
        "the button changed nothing in the air"
    );
    assert_ne!(
        c.state_hash(),
        d.state_hash(),
        "a held button left no mark on the hash"
    );
}

// ---------------------------------------------------------------------------------------------
// Hit points: balloons that hit, splashes, knock-outs and coming back.
// ---------------------------------------------------------------------------------------------

/// The hit points player `id` has left.
fn hp<C: ChemBackend>(w: &World<C>, id: u8) -> u8 {
    w.snapshot()
        .players
        .into_iter()
        .find(|p| p.id == id)
        .expect("player has not joined")
        .hp
}

/// A command that holds a player still, facing `yaw_q`.
fn stand(yaw_q: u16) -> Command {
    walk(0, 0, yaw_q)
}

/// Players 0 and 4 start 28 m apart on the same line, facing each other. Player 0 walks at
/// the middle for `ticks0` ticks and player 4 for `ticks4`, and both stand still after.
/// 240 ticks is 12.8 m: player 0 then stands at z = 1.2 m and player 4 at z = -1.2 m.
fn walked(ticks0: u32, ticks4: u32) -> World<NullChem> {
    let mut w = World::new(1, NullChem);
    for t in 0..ticks0.max(ticks4) {
        let c0 = if t < ticks0 {
            walk(127, 0, 0)
        } else {
            stand(0)
        };
        let c4 = if t < ticks4 {
            walk(127, 0, 32_768)
        } else {
            stand(32_768)
        };
        w.step(&[(0, c0), (4, c4)]);
    }
    w
}

fn face_off() -> World<NullChem> {
    walked(240, 240)
}

/// A level throw by player 0 at player 4 in a `face_off`, at the weakest power.
fn level_throw() -> Command {
    throw(0, [0, 0, -1000], 60)
}

/// Steps the world `ticks` times with both players standing still, and returns the bursts.
fn settle<C: ChemBackend>(w: &mut World<C>, ticks: u32) -> Vec<Event> {
    let mut out = Vec::new();
    for _ in 0..ticks {
        w.step(&[(0, stand(0)), (4, stand(32_768))]);
        out.extend(w.drain_events());
    }
    out
}

fn bursts_of(events: &[Event]) -> Vec<(i32, [i32; 3])> {
    events
        .iter()
        .map(|e| match e {
            Event::Detonate {
                radius_mm, pos_mm, ..
            } => (*radius_mm as i32, *pos_mm),
        })
        .collect()
}

#[test]
fn players_start_with_full_hit_points() {
    let mut w = World::new(1, NullChem);
    assert!(w.join(2));
    assert_eq!(hp(&w, 2), MAX_HEALTH);
    assert_eq!(MAX_HEALTH, 100);
}

#[test]
fn a_direct_hit_takes_the_base_damage_off_and_the_balloon_bursts_on_the_body() {
    let mut w = face_off();
    w.step(&[(0, level_throw())]);
    let events = settle(&mut w, 60);
    assert_eq!(hp(&w, 4), MAX_HEALTH - DAMAGE_BASE_HP as u8);
    let bursts = bursts_of(&events);
    assert_eq!(bursts.len(), 1);
    // It burst where it met the body, a little short of the middle of it, and at the height it
    // was flying, not on the floor.
    let (_, pos) = bursts[0];
    assert!(
        (-900..=-790).contains(&pos[2]),
        "burst at z = {} mm",
        pos[2]
    );
    assert!(
        (1000..=1400).contains(&pos[1]),
        "burst at y = {} mm",
        pos[1]
    );
    assert_eq!(w.balloon_count(), 0);
}

#[test]
fn the_thrower_is_never_hurt_by_their_own_balloon() {
    let mut w = face_off();
    // Straight up, so that it comes back down on the thrower.
    w.step(&[(0, throw(0, [0, 1000, 0], 60))]);
    let events = settle(&mut w, 120);
    assert_eq!(hp(&w, 0), MAX_HEALTH);
    let bursts = bursts_of(&events);
    assert_eq!(bursts.len(), 1);
    // It went through the body of the one who threw it and burst on the floor.
    assert_eq!(bursts[0].1[1], 0);
}

#[test]
fn a_balloon_over_a_head_goes_on() {
    let mut w = face_off();
    w.step(&[(0, throw(0, [0, 400, -1000], 100))]);
    let events = settle(&mut w, 120);
    assert_eq!(hp(&w, 4), MAX_HEALTH);
    let bursts = bursts_of(&events);
    assert_eq!(bursts.len(), 1);
    assert_eq!(bursts[0].1[1], 0, "it burst on the floor, far past them");
}

/// A thousand millilitres of nothing in particular, so that a burst reaches 1.5 m.
fn big_lob() -> Command {
    Command::Throw {
        slot: 0,
        burst: tv_proto::BurstClass::PLAIN,
        harm: tv_proto::Harm::PLAIN,
        recipe: Recipe {
            chambers: vec![Chamber {
                compound: 1,
                volume_ml: 1000,
            }],
        },
        dir: [0, 1000, 0],
        power: 60,
    }
}

/// How many hit points player 4 loses when player 0, standing `ticks0` ticks of walking from
/// where they began, lobs a big balloon straight up and it comes down on them.
fn splash_taken(ticks0: u32) -> (u8, Vec<Event>) {
    let mut w = walked(ticks0, 240);
    w.step(&[(0, big_lob())]);
    let events = settle(&mut w, 150);
    (MAX_HEALTH - hp(&w, 4), events)
}

#[test]
fn a_splash_takes_less_off_the_farther_it_bursts() {
    // Player 4 stands at z = -1.2 m. Player 0 stands 0.8 m, 1.6 m and 2.4 m from them, which
    // is 0.4 m, 1.2 m and 2.0 m from the edge of the body. The burst reaches 1.5 m.
    let (near, events) = splash_taken(270);
    assert_eq!(bursts_of(&events)[0].0, 1500);
    assert_eq!(near, 15, "20 * (1 - 0.4 / 1.5)");
    assert_eq!(splash_taken(255).0, 4, "20 * (1 - 1.2 / 1.5)");
    assert_eq!(splash_taken(240).0, 0, "out of reach");
}

fn volatile_chem(volatility: f32) -> TableChem {
    TableChem::from_entries([(
        1,
        2,
        Outcome {
            volatility,
            heat: 0.0,
        },
    )])
}

#[test]
fn volatility_adds_to_the_damage_of_a_direct_hit() {
    for (volatility, dealt) in [(0.5_f32, 60_u8), (1.0, 100)] {
        let mut w = World::new(1, volatile_chem(volatility));
        for _ in 0..240 {
            w.step(&[(0, walk(127, 0, 0)), (4, walk(127, 0, 32_768))]);
        }
        let balloon = Command::Throw {
            slot: 0,
            burst: tv_proto::BurstClass::PLAIN,
            harm: tv_proto::Harm::PLAIN,
            recipe: Recipe {
                chambers: vec![
                    Chamber {
                        compound: 1,
                        volume_ml: 10,
                    },
                    Chamber {
                        compound: 2,
                        volume_ml: 10,
                    },
                ],
            },
            dir: [0, 0, -1000],
            power: 60,
        };
        w.step(&[(0, balloon)]);
        settle(&mut w, 60);
        assert_eq!(MAX_HEALTH - hp(&w, 4), dealt, "volatility {volatility}");
    }
}

/// Player 0 hits player 4 with `n` balloons, one every half second.
fn hit_times<C: ChemBackend>(w: &mut World<C>, n: u32) {
    for _ in 0..n {
        w.step(&[(0, level_throw())]);
        settle(w, 30);
    }
}

#[test]
fn five_plain_hits_knock_a_player_out() {
    let mut w = face_off();
    hit_times(&mut w, 4);
    assert_eq!(hp(&w, 4), 20);
    hit_times(&mut w, 1);
    assert_eq!(hp(&w, 4), 0);
}

#[test]
fn a_knocked_out_player_cannot_walk_jump_or_throw_and_balloons_pass_through() {
    let mut w = face_off();
    hit_times(&mut w, 5);
    let rejected = w.rejected();
    let before = at(&w, 4);
    // Walking, jumping and throwing all do nothing.
    w.step(&[(4, walk(127, 0, 0)), (4, throw(0, [0, 1000, 0], 60))]);
    assert_eq!(w.rejected(), rejected + 1, "the throw is refused");
    assert_eq!(w.balloon_count(), 0);
    let jumping = Command::Input {
        forward: 127,
        strafe: 0,
        yaw_q: 0,
        buttons: BUTTON_JUMP,
    };
    for _ in 0..30 {
        w.step(&[(0, stand(0)), (4, jumping.clone())]);
        assert_eq!(height(&w, 4), 0);
    }
    assert_eq!(at(&w, 4), before, "and does not move");
    // A balloon thrown right through where they lie goes on to the floor, and does no harm.
    w.step(&[(0, level_throw())]);
    let events = settle(&mut w, 60);
    let bursts = bursts_of(&events);
    assert_eq!(bursts.len(), 1);
    assert_eq!(bursts[0].1[1], 0);
    assert_eq!(hp(&w, 4), 0);
}

#[test]
fn a_knocked_out_player_comes_back_at_their_spawn_point_after_the_wait() {
    let mut w = face_off();
    hit_times(&mut w, 4);
    // The last hit, and the tick it lands on is the first with no hit points.
    w.step(&[(0, level_throw())]);
    let mut ticks = 0;
    while hp(&w, 4) != 0 {
        w.step(&[(0, stand(0)), (4, stand(32_768))]);
        ticks += 1;
        assert!(ticks < 100, "the balloon never landed");
    }
    // Down for RESPAWN_TICKS snapshots counting that one, and back on the next step.
    for _ in 1..RESPAWN_TICKS {
        w.step(&[(0, stand(0)), (4, stand(32_768))]);
        assert_eq!(hp(&w, 4), 0);
    }
    w.step(&[(0, stand(0)), (4, stand(32_768))]);
    assert_eq!(hp(&w, 4), MAX_HEALTH);
    assert_eq!(at(&w, 4), [0, -14_000]);
    assert_eq!(height(&w, 4), 0);
    // And it can be hit, and can throw, again.
    w.step(&[(4, throw(0, [0, 1000, 0], 60))]);
    assert_eq!(w.balloon_count(), 1);
}

#[test]
fn a_splash_on_a_knocked_out_player_does_not_keep_them_down_longer() {
    // Player 0 stands 0.8 m from player 4, so that a big balloon lobbed up reaches them.
    let mut w = walked(270, 240);
    hit_times(&mut w, 4);
    w.step(&[(0, level_throw())]);
    let mut ticks = 0;
    while hp(&w, 4) != 0 {
        w.step(&[(0, stand(0)), (4, stand(32_768))]);
        ticks += 1;
        assert!(ticks < 100, "the balloon never landed");
    }
    // Down for RESPAWN_TICKS snapshots, with a big splash landing beside them part of the way.
    let mut down_for = 1;
    for t in 0..400 {
        let c0 = if t == 40 { big_lob() } else { stand(0) };
        w.step(&[(0, c0), (4, stand(32_768))]);
        if hp(&w, 4) != 0 {
            break;
        }
        down_for += 1;
    }
    assert_eq!(down_for, RESPAWN_TICKS as u32);
}

#[test]
fn a_player_knocked_out_in_the_air_comes_down() {
    let mut w = World::new(1, volatile_chem(1.0));
    for t in 0..240 {
        // Player 4 starts a jump on the last tick of the walk, as the balloon is thrown.
        let c4 = if t == 239 {
            Command::Input {
                forward: 0,
                strafe: 0,
                yaw_q: 32_768,
                buttons: BUTTON_JUMP,
            }
        } else {
            walk(127, 0, 32_768)
        };
        w.step(&[(0, walk(127, 0, 0)), (4, c4)]);
    }
    let killer = Command::Throw {
        slot: 0,
        burst: tv_proto::BurstClass::PLAIN,
        harm: tv_proto::Harm::PLAIN,
        recipe: Recipe {
            chambers: vec![
                Chamber {
                    compound: 1,
                    volume_ml: 10,
                },
                Chamber {
                    compound: 2,
                    volume_ml: 10,
                },
            ],
        },
        dir: [0, 0, -1000],
        power: 60,
    };
    w.step(&[(0, killer)]);
    let mut ticks = 0;
    while hp(&w, 4) != 0 {
        w.step(&[(0, stand(0)), (4, stand(32_768))]);
        ticks += 1;
        assert!(ticks < 60, "the balloon never hit");
    }
    assert!(height(&w, 4) > 0, "knocked out while still in the air");
    for _ in 0..60 {
        w.step(&[(0, stand(0)), (4, stand(32_768))]);
    }
    assert_eq!(hp(&w, 4), 0);
    assert_eq!(height(&w, 4), 0, "it fell to the floor while down");
}

#[test]
fn the_state_hash_sees_hit_points_and_the_wait() {
    let mut a = face_off();
    let b = face_off();
    assert_eq!(a.state_hash(), b.state_hash());
    a.step(&[(0, level_throw())]);
    let mut b = face_off();
    b.step(&[(0, level_throw())]);
    settle(&mut a, 60);
    settle(&mut b, 60);
    assert_eq!(a.state_hash(), b.state_hash());
    // One more hit leaves the two worlds differing only in hit points.
    a.step(&[(0, level_throw())]);
    settle(&mut a, 60);
    assert_ne!(a.state_hash(), b.state_hash());
    // Knocked out, the hash goes on changing as the wait runs down.
    let mut c = face_off();
    hit_times(&mut c, 5);
    let h0 = c.state_hash();
    c.step(&[(0, stand(0)), (4, stand(32_768))]);
    assert_ne!(c.state_hash(), h0);
}

#[test]
fn a_knocked_out_player_waits_three_seconds() {
    assert_eq!(RESPAWN_TICKS as u32, 3 * TICK_HZ);
}

#[test]
fn the_state_hash_sees_hit_points_and_nothing_else_when_they_are_all_that_differs() {
    // One balloon goes level at player 4 in one world and over their head in the other. When both
    // have burst, the worlds differ only in hit points.
    let mut hit = face_off();
    hit.step(&[(0, throw(0, [0, 0, -1000], 100))]);
    let mut miss = face_off();
    miss.step(&[(0, throw(0, [0, 400, -1000], 100))]);
    settle(&mut hit, 150);
    settle(&mut miss, 150);
    assert_ne!(hp(&hit, 4), hp(&miss, 4));
    assert_ne!(hit.state_hash(), miss.state_hash());
}

#[test]
fn the_state_hash_sees_how_long_a_knocked_out_player_has_still_to_wait() {
    // Player 4 is knocked out in both worlds, one tick apart. A while after both, they differ in
    // nothing but the time left.
    fn knocked_out_after(delay: u32) -> World<NullChem> {
        let mut w = face_off();
        hit_times(&mut w, 4);
        for t in 0..60 {
            let last = if t == delay { level_throw() } else { stand(0) };
            w.step(&[(0, stand(0)), (0, last), (4, stand(32_768))]);
        }
        w
    }
    let (early, late) = (knocked_out_after(0), knocked_out_after(1));
    assert_eq!(hp(&early, 4), 0);
    assert_eq!(hp(&late, 4), 0);
    assert_ne!(early.state_hash(), late.state_hash());
}

#[test]
fn a_player_in_the_air_takes_less_of_a_splash_from_the_floor() {
    // The tick a big balloon lobbed up beside player 4 bursts on the floor.
    let mut w = walked(270, 240);
    w.step(&[(0, big_lob())]);
    let mut burst_at = 0;
    for t in 1..300 {
        w.step(&[(0, stand(0)), (4, stand(32_768))]);
        if !w.drain_events().is_empty() {
            burst_at = t;
            break;
        }
    }
    assert!(burst_at > 20, "it burst on tick {burst_at}");
    // Again, with player 4 jumping so that they are near the top of the jump when it bursts.
    let jump = Command::Input {
        forward: 0,
        strafe: 0,
        yaw_q: 32_768,
        buttons: BUTTON_JUMP,
    };
    let mut w = walked(270, 240);
    w.step(&[(0, big_lob())]);
    for t in 1..=burst_at {
        let c4 = if t == burst_at - 18 {
            jump.clone()
        } else {
            stand(32_768)
        };
        w.step(&[(0, stand(0)), (4, c4)]);
    }
    let taken = MAX_HEALTH - hp(&w, 4);
    assert!(
        (8..=14).contains(&taken),
        "took {taken}, not the 15 of standing there"
    );
}

fn throw_as(burst: tv_proto::BurstClass, dir: [i16; 3], power: u8) -> Command {
    Command::Throw {
        slot: 0,
        burst,
        harm: tv_proto::Harm::PLAIN,
        recipe: simple_recipe(),
        dir,
        power,
    }
}

#[test]
fn a_balloon_bursts_as_what_its_thrower_said_it_was() {
    use tv_proto::BurstClass;
    let gas = BurstClass { state: 2, kind: 10 };
    let blast = BurstClass { state: 1, kind: 6 };
    let mut w = World::new(0, NullChem);
    // Two players, one balloon each, straight up, so that each comes down on the one who threw it.
    w.step(&[
        (0, throw_as(gas, [0, 1000, 0], 100)),
        (1, throw_as(blast, [0, 1000, 0], 100)),
    ]);
    let ids: Vec<(u16, u8)> = w
        .snapshot()
        .balloons
        .iter()
        .map(|b| (b.id, b.owner))
        .collect();
    assert_eq!(ids.len(), 2);
    let mut events = Vec::new();
    for _ in 0..(TICK_HZ * 6) {
        w.step(&[]);
        events.extend(w.drain_events());
    }
    assert_eq!(events.len(), 2, "both burst");
    for e in events {
        let Event::Detonate { balloon, burst, .. } = e;
        let owner = ids.iter().find(|(id, _)| *id == balloon).unwrap().1;
        let want = if owner == 0 { gas } else { blast };
        assert_eq!(burst, want, "balloon {balloon} of player {owner}");
    }
}

#[test]
fn a_throw_that_says_a_state_and_kind_that_do_not_go_together_is_refused() {
    use tv_proto::BurstClass;
    let mut w = World::new(0, NullChem);
    for bad in [
        BurstClass { state: 3, kind: 0 },
        BurstClass { state: 0, kind: 5 },
        BurstClass { state: 2, kind: 15 },
    ] {
        w.step(&[(0, throw_as(bad, [0, 1000, 0], 100))]);
    }
    assert_eq!(w.balloon_count(), 0);
    assert_eq!(w.rejected(), 3);
    w.step(&[(
        0,
        throw_as(BurstClass { state: 2, kind: 14 }, [0, 1000, 0], 100),
    )]);
    assert_eq!(w.balloon_count(), 1);
}

#[test]
fn the_state_hash_sees_what_a_balloon_will_become() {
    use tv_proto::BurstClass;
    let hash_with = |burst: BurstClass| {
        let mut w = World::new(0, NullChem);
        w.step(&[(0, throw_as(burst, [0, 1000, 0], 100))]);
        w.state_hash()
    };
    let splash = hash_with(BurstClass { state: 0, kind: 0 });
    assert_eq!(splash, hash_with(BurstClass { state: 0, kind: 0 }));
    assert_ne!(
        splash,
        hash_with(BurstClass { state: 0, kind: 1 }),
        "the kind"
    );
    assert_ne!(
        splash,
        hash_with(BurstClass { state: 1, kind: 5 }),
        "another state, and so another kind"
    );
}

// ---- what a balloon does to a player: damage and statuses

fn hit(kind: u8, power_q: u8, tenths: u8) -> tv_proto::StatusHit {
    tv_proto::StatusHit {
        kind,
        power_q,
        tenths,
    }
}

fn harm(damage: u8, statuses: [tv_proto::StatusHit; 2]) -> tv_proto::Harm {
    tv_proto::Harm {
        damage,
        volatility_q: 0,
        death: 0,
        statuses,
    }
}

const NO_STATUS: tv_proto::StatusHit = tv_proto::StatusHit {
    kind: 0,
    power_q: 0,
    tenths: 0,
};

/// A face-off in which player 0 throws a balloon with this class and harm at player 4, stepped until it has burst.
fn burst_with(burst: tv_proto::BurstClass, harm: tv_proto::Harm) -> World<NullChem> {
    let mut w = face_off();
    w.step(&[(
        0,
        Command::Throw {
            slot: 0,
            burst,
            harm,
            recipe: simple_recipe(),
            dir: [0, 0, -1000],
            power: 60,
        },
    )]);
    for _ in 0..120 {
        w.step(&[(0, stand(0)), (4, stand(32_768))]);
        if w.balloon_count() == 0 {
            break;
        }
    }
    w.drain_events();
    w
}

fn splash(harm: tv_proto::Harm) -> World<NullChem> {
    burst_with(tv_proto::BurstClass::PLAIN, harm)
}

/// Steps the face-off with both players standing still.
fn wait(w: &mut World<NullChem>, ticks: u32) {
    for _ in 0..ticks {
        w.step(&[(0, stand(0)), (4, stand(32_768))]);
    }
}

fn statuses_of(w: &World<NullChem>, id: u8) -> u8 {
    w.snapshot()
        .players
        .into_iter()
        .find(|p| p.id == id)
        .expect("player has not joined")
        .statuses
}

#[test]
fn a_balloon_takes_off_the_damage_it_says_and_not_a_fixed_one() {
    for damage in [0u8, 20, 45, 70] {
        let w = splash(harm(damage, [NO_STATUS; 2]));
        assert_eq!(hp(&w, 4), MAX_HEALTH - damage, "damage {damage}");
        assert_eq!(statuses_of(&w, 4), 0);
    }
}

#[test]
fn volatility_the_thrower_says_adds_to_the_damage_as_the_worlds_own_would() {
    let mut h = harm(20, [NO_STATUS; 2]);
    h.volatility_q = 255;
    let w = splash(h);
    // 20 and 80 more, and a full set of hit points is 100.
    assert_eq!(hp(&w, 4), 0);
}

#[test]
fn burning_and_corroding_take_hit_points_off_every_second_while_they_last() {
    use tv_proto::{status_bit, STATUS_BURNING, STATUS_CORRODING};
    for kind in [STATUS_BURNING, STATUS_CORRODING] {
        // Full strength for 3 seconds, and no damage at the burst: ten hit points a second.
        let mut w = splash(harm(0, [hit(kind, 255, 30), NO_STATUS]));
        assert_eq!(hp(&w, 4), MAX_HEALTH, "nothing at the burst");
        assert_eq!(statuses_of(&w, 4), status_bit(kind));
        wait(&mut w, 60);
        let lost = MAX_HEALTH - hp(&w, 4);
        assert!(
            (9..=11).contains(&lost),
            "kind {kind}: lost {lost} in a second"
        );
        wait(&mut w, 240);
        let lost = MAX_HEALTH - hp(&w, 4);
        assert!((29..=30).contains(&lost), "kind {kind}: lost {lost} in all");
        assert_eq!(statuses_of(&w, 4), 0, "it wore off");
    }
}

#[test]
fn a_status_is_as_strong_as_its_power_and_two_of_them_add() {
    use tv_proto::{STATUS_BURNING, STATUS_CORRODING};
    // Half strength for 2 seconds: 5 hit points a second, 10 in all.
    let mut half = splash(harm(0, [hit(STATUS_BURNING, 128, 20), NO_STATUS]));
    wait(&mut half, 300);
    let lost = MAX_HEALTH - hp(&half, 4);
    assert!((9..=11).contains(&lost), "half strength lost {lost}");
    // Burning and corroding together, each at half: the same as one at full.
    let mut both = splash(harm(
        0,
        [hit(STATUS_BURNING, 128, 20), hit(STATUS_CORRODING, 128, 20)],
    ));
    wait(&mut both, 300);
    let lost = MAX_HEALTH - hp(&both, 4);
    assert!((19..=21).contains(&lost), "both lost {lost}");
}

#[test]
fn a_second_status_of_a_kind_does_not_weaken_or_shorten_the_first() {
    use tv_proto::STATUS_BURNING;
    // Strong for 3 seconds, and a second after it a weak one for half a second.
    let mut w = splash(harm(0, [hit(STATUS_BURNING, 255, 30), NO_STATUS]));
    wait(&mut w, 60);
    let weak = Command::Throw {
        slot: 0,
        burst: tv_proto::BurstClass::PLAIN,
        harm: harm(0, [hit(STATUS_BURNING, 51, 5), NO_STATUS]),
        recipe: simple_recipe(),
        dir: [0, 0, -1000],
        power: 60,
    };
    w.step(&[(0, weak), (4, stand(32_768))]);
    wait(&mut w, 400);
    let lost = MAX_HEALTH - hp(&w, 4);
    assert!(
        (29..=31).contains(&lost),
        "lost {lost}, the first one's 30 and none from the weak one's shorter and weaker run"
    );
}

#[test]
fn a_gas_takes_no_hit_points_off_at_the_burst_and_its_statuses_still_land() {
    use tv_proto::{status_bit, STATUS_CHOKING};
    let gas = tv_proto::BurstClass { state: 2, kind: 9 };
    let w = burst_with(gas, harm(45, [hit(STATUS_CHOKING, 255, 20), NO_STATUS]));
    assert_eq!(hp(&w, 4), MAX_HEALTH, "a gas does not hit");
    assert_eq!(statuses_of(&w, 4), status_bit(STATUS_CHOKING));
    // And a splash or a blast with the same harm does.
    for state in [0u8, 1] {
        let burst = tv_proto::BurstClass {
            state,
            kind: if state == 0 { 0 } else { 5 },
        };
        let w = burst_with(burst, harm(45, [NO_STATUS; 2]));
        assert_eq!(hp(&w, 4), MAX_HEALTH - 45, "state {state}");
    }
}

#[test]
fn a_choking_player_cannot_throw_until_it_wears_off() {
    use tv_proto::STATUS_CHOKING;
    let mut w = splash(harm(0, [hit(STATUS_CHOKING, 255, 20), NO_STATUS]));
    let rejected = w.rejected();
    w.step(&[(0, stand(0)), (4, throw(0, [0, 1000, 0], 100))]);
    assert_eq!(w.balloon_count(), 0, "no balloon leaves a choking hand");
    assert_eq!(w.rejected(), rejected + 1);
    // The thrower of the balloon is not choking, and can.
    w.step(&[(0, throw(0, [0, 1000, 0], 100)), (4, stand(32_768))]);
    assert_eq!(w.balloon_count(), 1);
    wait(&mut w, 200);
    assert_eq!(statuses_of(&w, 4), 0);
    assert_eq!(hp(&w, 4), MAX_HEALTH, "choking takes no hit points");
    let balloons = w.balloon_count();
    w.step(&[(0, stand(0)), (4, throw(0, [0, 1000, 0], 100))]);
    assert_eq!(w.balloon_count(), balloons + 1, "it can again");
}

/// How far player 4 walks in `ticks` ticks of walking straight ahead, in metres.
fn walked_far(w: &mut World<NullChem>, ticks: u32) -> f32 {
    let before = at(w, 4);
    for _ in 0..ticks {
        w.step(&[(0, stand(0)), (4, walk(127, 0, 32_768))]);
    }
    let after = at(w, 4);
    let dx = (after[0] - before[0]) as f32;
    let dz = (after[1] - before[1]) as f32;
    (dx * dx + dz * dz).sqrt() / 1000.0
}

#[test]
fn a_drowsy_player_walks_slower_by_their_power() {
    use tv_proto::STATUS_DROWSY;
    let mut plain = splash(harm(0, [NO_STATUS; 2]));
    let normal = walked_far(&mut plain, 30);
    assert!(
        (1.4..=1.8).contains(&normal),
        "walked {normal} m in half a second"
    );
    let mut full = splash(harm(0, [hit(STATUS_DROWSY, 255, 30), NO_STATUS]));
    let slow = walked_far(&mut full, 30);
    assert_eq!(statuses_of(&full, 4), 8, "drowsy is the fourth bit");
    assert!(
        (slow / normal - 0.5).abs() < 0.03,
        "full strength takes half: {slow} against {normal}"
    );
    let mut half = splash(harm(0, [hit(STATUS_DROWSY, 128, 30), NO_STATUS]));
    let part = walked_far(&mut half, 30);
    assert!(
        (part / normal - 0.75).abs() < 0.03,
        "half strength takes a quarter: {part} against {normal}"
    );
    // And it wears off.
    wait(&mut full, 200);
    let again = walked_far(&mut full, 30);
    assert!(
        (again / normal - 1.0).abs() < 0.03,
        "{again} against {normal}"
    );
}

#[test]
fn a_knock_out_takes_the_statuses_off_and_a_player_is_not_drained_while_down() {
    use tv_proto::STATUS_BURNING;
    // Enough to knock out in one hit, with burning on it, which does not land on a player who is down.
    let mut w = splash(harm(255, [hit(STATUS_BURNING, 255, 100), NO_STATUS]));
    assert_eq!(hp(&w, 4), 0);
    assert_eq!(statuses_of(&w, 4), 0);
    wait(&mut w, 60);
    assert_eq!(hp(&w, 4), 0);
    // Burned down by a status: the last hit point goes, and the player is down with nothing on them.
    let mut slow = splash(harm(95, [hit(STATUS_BURNING, 255, 100), NO_STATUS]));
    assert_eq!(hp(&slow, 4), MAX_HEALTH - 95);
    wait(&mut slow, 60);
    assert_eq!(hp(&slow, 4), 0, "the drain took the last of it");
    assert_eq!(statuses_of(&slow, 4), 0);
    // They come back at full hit points, with none of it.
    wait(&mut slow, 400);
    assert_eq!(hp(&slow, 4), MAX_HEALTH);
    assert_eq!(statuses_of(&slow, 4), 0);
}

#[test]
fn the_thrower_gets_no_status_from_their_own_balloon() {
    use tv_proto::STATUS_BURNING;
    let w = splash(harm(0, [hit(STATUS_BURNING, 255, 30), NO_STATUS]));
    assert_eq!(statuses_of(&w, 0), 0);
}

#[test]
fn a_throw_with_a_status_that_does_not_exist_is_refused() {
    let mut w = World::new(0, NullChem);
    for kind in [5u8, 9, 255] {
        w.step(&[(
            0,
            Command::Throw {
                slot: 0,
                burst: tv_proto::BurstClass::PLAIN,
                harm: harm(20, [hit(kind, 10, 10), NO_STATUS]),
                recipe: simple_recipe(),
                dir: [0, 1000, 0],
                power: 100,
            },
        )]);
    }
    assert_eq!(w.balloon_count(), 0);
    assert_eq!(w.rejected(), 3);
}

#[test]
fn the_state_hash_sees_the_statuses_on_a_player() {
    use tv_proto::STATUS_BURNING;
    let with = splash(harm(0, [hit(STATUS_BURNING, 255, 30), NO_STATUS]));
    let without = splash(harm(0, [NO_STATUS; 2]));
    assert_ne!(with.state_hash(), without.state_hash());
    let other = splash(harm(0, [hit(STATUS_BURNING, 100, 30), NO_STATUS]));
    assert_ne!(with.state_hash(), other.state_hash(), "the power");
    let shorter = splash(harm(0, [hit(STATUS_BURNING, 255, 20), NO_STATUS]));
    assert_ne!(with.state_hash(), shorter.state_hash(), "the time");
}

#[test]
fn a_status_with_no_power_no_time_or_no_kind_is_not_put_on() {
    use tv_proto::{STATUS_BURNING, STATUS_CORRODING};
    let w = splash(harm(
        0,
        [hit(STATUS_BURNING, 255, 0), hit(STATUS_CORRODING, 0, 30)],
    ));
    assert_eq!(statuses_of(&w, 4), 0);
    // An unused place with something in the other two bytes is nothing, and does not upset the world.
    let junk = splash(harm(0, [hit(0, 255, 30), hit(0, 1, 1)]));
    assert_eq!(statuses_of(&junk, 4), 0);
    assert_eq!(hp(&junk, 4), MAX_HEALTH);
}

#[test]
fn a_knock_out_takes_off_a_status_that_was_already_on() {
    use tv_proto::{status_bit, STATUS_BURNING};
    let mut w = splash(harm(0, [hit(STATUS_BURNING, 255, 100), NO_STATUS]));
    assert_eq!(statuses_of(&w, 4), status_bit(STATUS_BURNING));
    // A second balloon that knocks the player out in one hit.
    let killer = Command::Throw {
        slot: 0,
        burst: tv_proto::BurstClass::PLAIN,
        harm: harm(255, [NO_STATUS; 2]),
        recipe: simple_recipe(),
        dir: [0, 0, -1000],
        power: 60,
    };
    w.step(&[(0, killer), (4, stand(32_768))]);
    for _ in 0..120 {
        w.step(&[(0, stand(0)), (4, stand(32_768))]);
        if hp(&w, 4) == 0 {
            break;
        }
    }
    assert_eq!(hp(&w, 4), 0);
    assert_eq!(
        statuses_of(&w, 4),
        0,
        "nothing is left on a player who is down"
    );
}

#[test]
fn every_status_is_in_the_snapshot_as_the_bit_of_its_kind() {
    use tv_proto::{status_bit, STATUS_BURNING, STATUS_CHOKING, STATUS_CORRODING, STATUS_DROWSY};
    for kind in [
        STATUS_BURNING,
        STATUS_CORRODING,
        STATUS_CHOKING,
        STATUS_DROWSY,
    ] {
        let w = splash(harm(0, [hit(kind, 200, 30), NO_STATUS]));
        assert_eq!(statuses_of(&w, 4), status_bit(kind), "kind {kind}");
    }
    let both = splash(harm(
        0,
        [hit(STATUS_CHOKING, 200, 30), hit(STATUS_DROWSY, 200, 30)],
    ));
    assert_eq!(statuses_of(&both, 4), 0b1100);
}

#[test]
fn the_state_hash_sees_the_part_of_a_hit_point_that_a_status_has_taken() {
    use tv_proto::STATUS_BURNING;
    // Half a second of ten hit points a second at 50 and at 55 percent: the same hit points gone and nothing on the
    // player, and a different part of the next one.
    let run = |power_q: u8| {
        let mut w = splash(harm(0, [hit(STATUS_BURNING, power_q, 10), NO_STATUS]));
        wait(&mut w, 120);
        (hp(&w, 4), statuses_of(&w, 4), w.state_hash())
    };
    let (hp_a, st_a, hash_a) = run(128);
    let (hp_b, st_b, hash_b) = run(140);
    assert_eq!((hp_a, st_a), (hp_b, st_b), "the same to a player");
    assert_ne!(hash_a, hash_b, "and not the same world");
}

// ---- the jetpack and the dash

/// A player standing where they are, facing -z, with these buttons held.
fn hold(buttons: u8) -> Command {
    hold_facing(buttons, 0)
}

fn hold_facing(buttons: u8, yaw_q: u16) -> Command {
    Command::Input {
        forward: 0,
        strafe: 0,
        yaw_q,
        buttons,
    }
}

fn state_of<C: ChemBackend>(w: &World<C>, id: u8) -> tv_proto::PlayerState {
    w.snapshot()
        .players
        .into_iter()
        .find(|p| p.id == id)
        .expect("player has not joined")
}

/// Player 0 alone, holding `buttons` for `ticks` ticks.
fn held_for(buttons: u8, ticks: u32) -> World<NullChem> {
    let mut w = World::new(0, NullChem);
    for _ in 0..ticks {
        w.step(&[(0, hold(buttons))]);
    }
    w
}

/// How far the player has gone from the spawn point of player 0, (0, 14 m), in millimetres.
fn gone(w: &World<NullChem>) -> [i32; 2] {
    let [x, z] = at(w, 0);
    [x, z - 14_000]
}

fn near(a: i32, b: i32, within: i32) -> bool {
    (a - b).abs() <= within
}

#[test]
fn the_jetpack_numbers_are_the_ones_the_notes_say() {
    assert_eq!(JET_FUEL_SECONDS, 3.0);
    assert_eq!(JET_RECHARGE_SECONDS, 2.5);
    assert_eq!(JET_ACCEL_MS2, 18.0);
    assert_eq!(JET_CLIMB_MS, 4.0);
    assert_eq!(JET_CEILING_M, 8.0);
    assert_eq!(DASH_SPEED_MS, 12.0);
    assert_eq!((DASH_TICKS, DASH_COOLDOWN_TICKS), (12, 72));
}

#[test]
fn the_jetpack_lifts_a_player_who_holds_it_and_burns_fuel_as_it_does() {
    // From the floor, with no jump: half a second of climbing speeding up, then the climb speed.
    let w = held_for(BUTTON_JET, 30);
    assert!(near(height(&w, 0), 1056, 40), "{}", height(&w, 0));
    let w = held_for(BUTTON_JET, 60);
    assert!(near(height(&w, 0), 3056, 40), "{}", height(&w, 0));
    let p = state_of(&w, 0);
    assert_eq!(p.moves, MOVE_JETTING);
    // A third of the tank in a second: 255 * (1 - 60 / 180) is 170.
    assert!(near(p.fuel_q as i32, 170, 1), "{}", p.fuel_q);
}

#[test]
fn the_jetpack_climbs_no_faster_than_its_climb_speed() {
    let a = height(&held_for(BUTTON_JET, 100), 0);
    let b = height(&held_for(BUTTON_JET, 101), 0);
    // 4 m a second is 66.7 mm a tick.
    assert!(near(b - a, 67, 2), "climbed {} mm in a tick", b - a);
}

#[test]
fn a_jump_without_the_jetpack_burns_no_fuel_and_does_not_burn() {
    let w = held_for(BUTTON_JUMP, 30);
    let p = state_of(&w, 0);
    assert_eq!((p.moves, p.fuel_q), (0, 255));
    assert!(p.pos_mm[1] < 500, "a plain jump stays low: {}", p.pos_mm[1]);
}

#[test]
fn the_jetpack_stops_when_the_button_is_let_go_and_the_tank_keeps_its_fuel_in_the_air() {
    let mut w = held_for(BUTTON_JET, 60);
    let mut last = state_of(&w, 0).fuel_q;
    assert!(near(last as i32, 170, 1));
    // Let go: the player coasts, falls, and the tank does not fill while their feet are off the floor.
    let mut ticks = 0;
    while height(&w, 0) > 0 {
        w.step(&[(0, hold(0))]);
        let p = state_of(&w, 0);
        assert_eq!(p.moves & MOVE_JETTING, 0);
        assert_eq!(p.fuel_q, last, "no fuel comes back in the air");
        last = p.fuel_q;
        ticks += 1;
        assert!(ticks < 300, "never came down");
    }
    // On the floor it fills: 2.5 s for the whole tank, so 50 ticks for the last third.
    for _ in 0..25 {
        w.step(&[(0, hold(0))]);
    }
    assert!(
        near(state_of(&w, 0).fuel_q as i32, 213, 3),
        "{}",
        state_of(&w, 0).fuel_q
    );
    for _ in 0..35 {
        w.step(&[(0, hold(0))]);
    }
    assert_eq!(state_of(&w, 0).fuel_q, 255);
}

#[test]
fn the_jetpack_stops_pushing_at_the_ceiling_and_runs_dry_on_a_long_hold() {
    let mut w = World::new(0, NullChem);
    let mut top = 0;
    for _ in 0..240 {
        w.step(&[(0, hold(BUTTON_JET))]);
        top = top.max(height(&w, 0));
    }
    // It pushes up to 8 m and coasts a little past it on the climb speed.
    assert!(top > 8000 && top < 8950, "top was {top}");
    assert_eq!(state_of(&w, 0).fuel_q, 0, "the tank is empty");
    // With an empty tank the held button does nothing and the player comes down.
    let mut ticks = 0;
    while height(&w, 0) > 0 {
        w.step(&[(0, hold(BUTTON_JET))]);
        assert_eq!(state_of(&w, 0).moves & MOVE_JETTING, 0);
        ticks += 1;
        assert!(ticks < 300, "never came down");
    }
}

#[test]
fn a_knocked_out_player_cannot_fly_or_dash() {
    let mut w = face_off();
    hit_times(&mut w, 5);
    let before = at(&w, 4);
    let all = BUTTON_JET | BUTTON_JUMP | BUTTON_DASH_FORWARD;
    for _ in 0..30 {
        w.step(&[(0, stand(0)), (4, hold_facing(all, 32_768))]);
        assert_eq!(height(&w, 4), 0);
        assert_eq!(state_of(&w, 4).moves, 0);
    }
    assert_eq!(at(&w, 4), before);
}

#[test]
fn a_dash_goes_two_and_a_half_metres_less_a_tenth_the_way_the_button_says() {
    // Facing -z from (0, 14 m): forward is -z, back is +z, left is -x, right is +x. 12 ticks of 0.2 m.
    for (button, want) in [
        (BUTTON_DASH_FORWARD, [0, -2400]),
        (BUTTON_DASH_BACK, [0, 2400]),
        (BUTTON_DASH_LEFT, [-2400, 0]),
        (BUTTON_DASH_RIGHT, [2400, 0]),
    ] {
        let mut w = World::new(0, NullChem);
        w.step(&[(0, hold(button))]);
        for _ in 0..DASH_TICKS - 1 {
            w.step(&[(0, hold(0))]);
        }
        let [x, z] = gone(&w);
        assert!(
            near(x, want[0], 3) && near(z, want[1], 3),
            "button {button}: went ({x}, {z})"
        );
    }
}

#[test]
fn a_dash_follows_where_the_player_faces() {
    // A quarter turn faces +x, a half turn faces +z.
    for (yaw_q, want) in [
        (16_384u16, [2400, 0]),
        (32_768, [0, 2400]),
        (49_152, [-2400, 0]),
    ] {
        let mut w = World::new(0, NullChem);
        w.step(&[(0, hold_facing(BUTTON_DASH_FORWARD, yaw_q))]);
        for _ in 0..DASH_TICKS - 1 {
            w.step(&[(0, hold_facing(0, yaw_q))]);
        }
        let [x, z] = gone(&w);
        assert!(
            near(x, want[0], 3) && near(z, want[1], 3),
            "yaw {yaw_q}: ({x}, {z})"
        );
    }
}

#[test]
fn a_dash_to_the_side_or_back_follows_the_heading_too() {
    // A quarter turn faces +x, so the right hand is +z, the left hand is -z and back is -x.
    for (button, want) in [
        (BUTTON_DASH_RIGHT, [0, 2400]),
        (BUTTON_DASH_LEFT, [0, -2400]),
        (BUTTON_DASH_BACK, [-2400, 0]),
        (BUTTON_DASH_FORWARD, [2400, 0]),
    ] {
        let mut w = World::new(0, NullChem);
        w.step(&[(0, hold_facing(button, 16_384))]);
        for _ in 0..DASH_TICKS - 1 {
            w.step(&[(0, hold_facing(0, 16_384))]);
        }
        let [x, z] = gone(&w);
        assert!(
            near(x, want[0], 3) && near(z, want[1], 3),
            "button {button}: ({x}, {z})"
        );
    }
}

#[test]
fn the_fuel_byte_is_rounded_and_not_cut() {
    // One tick of the jetpack takes 1/180 of the tank: 253.58 of 255, which rounds to 254.
    let w = held_for(BUTTON_JET, 1);
    assert_eq!(state_of(&w, 0).fuel_q, 254);
}

#[test]
fn a_dash_that_began_goes_on_after_the_button_is_let_go_and_then_stops() {
    let mut w = World::new(0, NullChem);
    w.step(&[(0, hold(BUTTON_DASH_RIGHT))]);
    let mut at12 = 0;
    for t in 1..40 {
        w.step(&[(0, hold(0))]);
        if t == DASH_TICKS as i32 - 1 {
            at12 = gone(&w)[0];
        }
    }
    assert!(near(at12, 2400, 3), "{at12}");
    assert_eq!(gone(&w)[0], at12, "it stopped after its 12 ticks");
}

#[test]
fn a_dash_is_not_faster_along_a_diagonal_and_opposite_buttons_cancel() {
    let mut w = World::new(0, NullChem);
    w.step(&[(0, hold(BUTTON_DASH_FORWARD | BUTTON_DASH_RIGHT))]);
    for _ in 0..DASH_TICKS - 1 {
        w.step(&[(0, hold(0))]);
    }
    let [x, z] = gone(&w);
    assert!(near(x, 1697, 4) && near(z, -1697, 4), "({x}, {z})");
    for pair in [
        BUTTON_DASH_FORWARD | BUTTON_DASH_BACK,
        BUTTON_DASH_LEFT | BUTTON_DASH_RIGHT,
        BUTTON_DASH_FORWARD | BUTTON_DASH_BACK | BUTTON_DASH_LEFT | BUTTON_DASH_RIGHT,
    ] {
        let w = held_for(pair, 20);
        assert_eq!(gone(&w), [0, 0], "buttons {pair}");
        assert_eq!(state_of(&w, 0).dash_q, 0, "no dash, so no wait");
    }
}

#[test]
fn a_second_dash_waits_for_the_cooldown() {
    let mut w = World::new(0, NullChem);
    w.step(&[(0, hold(BUTTON_DASH_RIGHT))]);
    // Forward is held from the next tick on, and does nothing until 72 ticks after the first dash began.
    for _ in 1..DASH_COOLDOWN_TICKS {
        w.step(&[(0, hold(BUTTON_DASH_FORWARD))]);
    }
    let [x, z] = gone(&w);
    assert!(
        near(x, 2400, 3) && z == 0,
        "({x}, {z}) before the wait is over"
    );
    assert_ne!(state_of(&w, 0).dash_q, 0);
    w.step(&[(0, hold(BUTTON_DASH_FORWARD))]);
    assert_eq!(state_of(&w, 0).dash_q, 255, "the second dash has begun");
    for _ in 0..DASH_TICKS - 1 {
        w.step(&[(0, hold(0))]);
    }
    let [x, z] = gone(&w);
    assert!(near(x, 2400, 3) && near(z, -2400, 3), "({x}, {z}) after it");
}

#[test]
fn the_wait_for_the_dash_runs_down_from_255_to_ready() {
    let mut w = World::new(0, NullChem);
    assert!(w.join(0));
    assert_eq!(state_of(&w, 0).dash_q, 0);
    w.step(&[(0, hold(BUTTON_DASH_LEFT))]);
    assert_eq!(state_of(&w, 0).dash_q, 255);
    for _ in 1..36 {
        w.step(&[(0, hold(0))]);
    }
    assert_eq!(
        state_of(&w, 0).dash_q,
        132,
        "37 ticks left of 72 is 131.04 of 255, rounded up"
    );
    for _ in 36..=DASH_COOLDOWN_TICKS {
        assert_ne!(state_of(&w, 0).dash_q, 0, "not ready yet");
        w.step(&[(0, hold(0))]);
    }
    assert_eq!(state_of(&w, 0).dash_q, 0, "ready on the 72nd tick");
}

#[test]
fn the_snapshot_says_a_player_is_dashing_for_exactly_the_ticks_of_the_dash() {
    let mut w = World::new(0, NullChem);
    let mut dashing = 0;
    for t in 0..100 {
        let b = if t == 0 { BUTTON_DASH_RIGHT } else { 0 };
        w.step(&[(0, hold(b))]);
        let m = state_of(&w, 0).moves;
        assert_eq!(m & MOVE_JETTING, 0);
        dashing += (m & MOVE_DASHING != 0) as u32;
    }
    assert_eq!(dashing, DASH_TICKS as u32);
}

#[test]
fn a_dash_in_the_air_keeps_the_arc_of_the_jump_and_goes_as_far() {
    let mut with = World::new(0, NullChem);
    let mut without = World::new(0, NullChem);
    for t in 0..40 {
        let b = if t == 5 {
            BUTTON_JUMP | BUTTON_DASH_RIGHT
        } else {
            BUTTON_JUMP
        };
        with.step(&[(0, hold(b))]);
        without.step(&[(0, hold(BUTTON_JUMP))]);
        assert_eq!(height(&with, 0), height(&without, 0), "tick {t}");
    }
    assert!(near(gone(&with)[0], 2400, 3));
    assert_eq!(gone(&without)[0], 0);
}

#[test]
fn a_dash_stops_at_the_wall_of_the_arena() {
    let mut w = World::new(0, NullChem);
    let limit = ((ARENA_RADIUS_M - PLAYER_RADIUS_M) * 1000.0) as i32;
    for round in 0..4 {
        for t in 0..DASH_COOLDOWN_TICKS {
            let b = if t == 0 { BUTTON_DASH_BACK } else { 0 };
            w.step(&[(0, hold(b))]);
            assert!(at(&w, 0)[1] <= limit + 2, "round {round}, tick {t}");
        }
    }
    assert!(near(at(&w, 0)[1], limit, 3), "{}", at(&w, 0)[1]);
}

#[test]
fn a_drowsy_player_dashes_slower_by_the_same_half() {
    let dash_from = |mut w: World<NullChem>| {
        let from = at(&w, 4);
        w.step(&[(0, stand(0)), (4, hold_facing(BUTTON_DASH_FORWARD, 32_768))]);
        for _ in 1..DASH_TICKS {
            w.step(&[(0, stand(0)), (4, stand(32_768))]);
        }
        at(&w, 4)[1] - from[1]
    };
    let drowsy = splash(harm(0, [hit(STATUS_DROWSY, 255, 100), NO_STATUS]));
    assert!(near(dash_from(face_off()), 2400, 3));
    assert!(near(dash_from(drowsy), 1200, 3));
}

#[test]
fn the_state_hash_sees_the_fuel_and_the_wait_for_the_dash() {
    // Fuel only: one world burned some on the way up and is back on the floor, the other stood still.
    let mut burned = held_for(BUTTON_JET, 60);
    let mut rested = held_for(0, 60);
    for _ in 0..80 {
        burned.step(&[(0, hold(0))]);
        rested.step(&[(0, hold(0))]);
    }
    assert_eq!((height(&burned, 0), height(&rested, 0)), (0, 0));
    assert_ne!(state_of(&burned, 0).fuel_q, state_of(&rested, 0).fuel_q);
    assert_ne!(burned.state_hash(), rested.state_hash());
    // The wait for the dash only: both are done dashing right, one began a tick later than the other.
    let after = |first: u32| {
        let mut w = World::new(0, NullChem);
        for t in 0..14 {
            let b = if t == first { BUTTON_DASH_RIGHT } else { 0 };
            w.step(&[(0, hold(b))]);
        }
        w
    };
    let (a, b) = (after(0), after(1));
    assert_eq!(at(&a, 0), at(&b, 0));
    assert_ne!(state_of(&a, 0).dash_q, state_of(&b, 0).dash_q);
    assert_ne!(a.state_hash(), b.state_hash());
}

#[test]
fn the_tank_never_holds_more_than_full() {
    // Ten seconds of standing on the floor, then a second of the jetpack: a third of one tank, not of more.
    let mut w = World::new(0, NullChem);
    for _ in 0..600 {
        w.step(&[(0, hold(0))]);
    }
    assert_eq!(state_of(&w, 0).fuel_q, 255);
    for _ in 0..60 {
        w.step(&[(0, hold(BUTTON_JET))]);
    }
    assert!(
        near(state_of(&w, 0).fuel_q as i32, 170, 1),
        "{}",
        state_of(&w, 0).fuel_q
    );
}

// ---- how a player is knocked out, and clouds of gas

/// A harm that takes every hit point and kills the way `death` says.
fn lethal(death: u8) -> tv_proto::Harm {
    tv_proto::Harm {
        damage: 255,
        volatility_q: 0,
        death,
        statuses: [NO_STATUS; 2],
    }
}

fn gas() -> tv_proto::BurstClass {
    tv_proto::BurstClass { state: 2, kind: 9 }
}

fn death_of(w: &World<NullChem>, id: u8) -> u8 {
    state_of(w, id).death
}

#[test]
fn a_player_knocked_out_by_a_balloon_is_knocked_out_the_way_the_balloon_kills() {
    for death in 0..DEATH_KINDS {
        let w = splash(lethal(death));
        assert_eq!(hp(&w, 4), 0, "death {death}");
        assert_eq!(death_of(&w, 4), death, "the snapshot says how");
        assert_eq!(death_of(&w, 0), DEATH_NONE, "the thrower is up");
    }
    assert_eq!(
        [
            DEATH_SOAKED,
            DEATH_MELTED,
            DEATH_BURNED,
            DEATH_BLOWN,
            DEATH_SUFFOCATED
        ],
        [1, 2, 3, 4, 5]
    );
}

#[test]
fn a_player_who_is_up_has_no_way_of_dying_and_comes_back_with_none() {
    let mut w = splash(lethal(DEATH_MELTED));
    assert_eq!(death_of(&w, 4), DEATH_MELTED);
    wait(&mut w, RESPAWN_TICKS as u32 + 2);
    assert_eq!(hp(&w, 4), MAX_HEALTH);
    assert_eq!(death_of(&w, 4), DEATH_NONE, "back up, no way of dying");
    // And a player who was hit but not knocked out has none.
    let hurt = splash(harm(40, [NO_STATUS; 2]));
    assert!(hp(&hurt, 4) > 0 && death_of(&hurt, 4) == DEATH_NONE);
}

#[test]
fn a_player_whose_burning_or_corroding_takes_the_last_hit_point_dies_of_it() {
    for (kind, want) in [
        (STATUS_BURNING, DEATH_BURNED),
        (STATUS_CORRODING, DEATH_MELTED),
    ] {
        let mut w = splash(harm(0, [hit(kind, 255, 255), NO_STATUS]));
        assert!(hp(&w, 4) > 0, "the burst does not do it");
        wait(&mut w, 11 * 60);
        assert_eq!(hp(&w, 4), 0, "status {kind}");
        assert_eq!(death_of(&w, 4), want, "status {kind}");
    }
}

#[test]
fn when_both_are_on_the_stronger_one_decides_and_a_tie_is_fire() {
    for (burning, corroding, want) in [
        (255u8, 100u8, DEATH_BURNED),
        (100, 255, DEATH_MELTED),
        (200, 200, DEATH_BURNED),
    ] {
        let mut w = splash(harm(
            0,
            [
                hit(STATUS_BURNING, burning, 255),
                hit(STATUS_CORRODING, corroding, 255),
            ],
        ));
        // Until they go down, before they are back.
        for _ in 0..(30 * 60) {
            wait(&mut w, 1);
            if hp(&w, 4) == 0 {
                break;
            }
        }
        assert_eq!(hp(&w, 4), 0);
        assert_eq!(
            death_of(&w, 4),
            want,
            "burning {burning}, corroding {corroding}"
        );
    }
}

#[test]
fn a_gas_leaves_a_cloud_that_keeps_its_statuses_on_for_four_seconds() {
    // One second of choking, put on at the burst.
    let mut w = burst_with(gas(), harm(0, [hit(STATUS_CHOKING, 255, 10), NO_STATUS]));
    assert_eq!(w.cloud_count(), 1);
    assert_ne!(statuses_of(&w, 4) & status_bit(STATUS_CHOKING), 0);
    // Without the cloud it would be over in 60 ticks. With it, it is renewed every half second.
    wait(&mut w, 150);
    assert_ne!(
        statuses_of(&w, 4) & status_bit(STATUS_CHOKING),
        0,
        "2.5 s on, still choking"
    );
    assert_eq!(w.cloud_count(), 1);
    wait(&mut w, CLOUD_TICKS as u32 - 150 + 5);
    assert_eq!(w.cloud_count(), 0, "the cloud is gone after 4 s");
    wait(&mut w, 70);
    assert_eq!(
        statuses_of(&w, 4) & status_bit(STATUS_CHOKING),
        0,
        "and the status runs out"
    );
    assert_eq!(CLOUD_PERIOD_TICKS, 30);
}

#[test]
fn a_cloud_reaches_a_player_who_walks_into_it_and_not_one_who_stays_out() {
    let mut w = burst_with(gas(), harm(0, [hit(STATUS_CHOKING, 255, 10), NO_STATUS]));
    assert_eq!(
        statuses_of(&w, 0) & status_bit(STATUS_CHOKING),
        0,
        "the thrower is 2.4 m away"
    );
    wait(&mut w, 60);
    assert_eq!(
        statuses_of(&w, 0) & status_bit(STATUS_CHOKING),
        0,
        "and stays out of it"
    );
    // Player 0 walks toward the cloud, 2.4 m at 3.2 m a second, and is reached.
    let walk = Command::Input {
        forward: 127,
        strafe: 0,
        yaw_q: 0,
        buttons: 0,
    };
    for _ in 0..50 {
        w.step(&[(0, walk.clone()), (4, stand(32_768))]);
    }
    for _ in 0..30 {
        w.step(&[(0, stand(0)), (4, stand(32_768))]);
    }
    assert_ne!(
        statuses_of(&w, 0) & status_bit(STATUS_CHOKING),
        0,
        "in the cloud, the thrower too"
    );
}

#[test]
fn a_cloud_does_not_reach_a_player_who_is_knocked_out() {
    // A gas with a status of 25 seconds bursts on player 4, who is then knocked out while the cloud is still there. It goes on
    // for a while after that, and had it put the status on a player who is down, they would still have it when they came back.
    let mut w = burst_with(gas(), harm(0, [hit(STATUS_CHOKING, 255, 250), NO_STATUS]));
    assert_ne!(
        statuses_of(&w, 4) & status_bit(STATUS_CHOKING),
        0,
        "choking in the cloud"
    );
    hit_times(&mut w, 5);
    assert_eq!(hp(&w, 4), 0);
    assert!(
        w.cloud_count() > 0,
        "the cloud is still there when they go down"
    );
    let mut came_back = false;
    for _ in 0..(RESPAWN_TICKS as u32 + 40) {
        w.step(&[(0, stand(0)), (4, stand(32_768))]);
        assert_eq!(
            statuses_of(&w, 4),
            0,
            "none while down, and none when they come back to their spawn point"
        );
        came_back |= hp(&w, 4) > 0;
    }
    assert!(came_back);
}

#[test]
fn only_so_many_clouds_stay_and_the_newest_take_the_place_of_the_oldest() {
    let gas_throw = Command::Throw {
        slot: 0,
        burst: gas(),
        harm: harm(0, [hit(STATUS_CHOKING, 255, 10), NO_STATUS]),
        recipe: simple_recipe(),
        dir: [0, 0, -1000],
        power: 60,
    };
    // How many ticks after the throw the cloud is there.
    let mut control = face_off();
    control.step(&[(0, gas_throw.clone()), (4, stand(32_768))]);
    let mut flight = 0;
    while control.cloud_count() == 0 {
        control.step(&[(0, stand(0)), (4, stand(32_768))]);
        flight += 1;
        assert!(flight < 300, "the balloon never burst");
    }
    // Seven gas balloons, 20 ticks apart, so that seven are there at once if they are let be. A cloud lasts 240 ticks.
    let mut w = face_off();
    let mut tick = 0u32;
    for _ in 0..(MAX_CLOUDS + 1) {
        w.step(&[(0, gas_throw.clone()), (4, stand(32_768))]);
        tick += 1;
        for _ in 0..19 {
            w.step(&[(0, stand(0)), (4, stand(32_768))]);
            tick += 1;
            assert!(
                w.cloud_count() <= MAX_CLOUDS,
                "never more than {MAX_CLOUDS}"
            );
        }
    }
    assert_eq!(
        w.cloud_count(),
        MAX_CLOUDS,
        "six stay when seven have burst"
    );
    // The seventh took the place of the first. Then the first to run out is the second, which burst 20 ticks after the
    // first did. Had the newest of the six been replaced instead, the first would run out 20 ticks sooner.
    while w.cloud_count() == MAX_CLOUDS {
        w.step(&[(0, stand(0)), (4, stand(32_768))]);
        tick += 1;
        assert!(tick < 1000);
    }
    let second_burst = 20 + flight;
    assert!(
        tick.abs_diff(second_burst + CLOUD_TICKS as u32) <= 2,
        "the first cloud to go did so at tick {tick}, the second burst at {second_burst}"
    );
}

#[test]
fn a_balloon_that_is_not_a_gas_leaves_no_cloud() {
    let w = splash(harm(30, [hit(STATUS_CHOKING, 255, 10), NO_STATUS]));
    assert_eq!(w.cloud_count(), 0);
    let blast = burst_with(
        tv_proto::BurstClass { state: 1, kind: 6 },
        harm(30, [hit(STATUS_CHOKING, 255, 10), NO_STATUS]),
    );
    assert_eq!(blast.cloud_count(), 0);
}

#[test]
fn the_state_hash_sees_how_a_player_was_knocked_out() {
    let a = splash(lethal(DEATH_MELTED));
    let b = splash(lethal(DEATH_BURNED));
    assert_eq!(hp(&a, 4), 0);
    assert_ne!(a.state_hash(), b.state_hash(), "the way of dying");
}

/// How many of `ticks` ticks, in a cloud whose statuses last 0.2 s, player 4 is choking.
fn choking_ticks_in_cloud(ticks: u32) -> u32 {
    let mut w = burst_with(gas(), harm(0, [hit(STATUS_CHOKING, 255, 2), NO_STATUS]));
    let mut n = 0;
    for _ in 0..ticks {
        w.step(&[(0, stand(0)), (4, stand(32_768))]);
        if statuses_of(&w, 4) & status_bit(STATUS_CHOKING) != 0 {
            n += 1;
        }
    }
    n
}

#[test]
fn a_cloud_puts_its_statuses_on_every_half_second_and_not_every_tick() {
    // 0.2 s is 12 ticks, so in the 180 ticks that are left of the cloud the player chokes 12 of every 30: 72 and some.
    let n = choking_ticks_in_cloud(150);
    assert!((50..=70).contains(&n), "{n} of 150 ticks");
}

/// The radius of the burst of a gas balloon at player 4, in metres, and where along z it burst, from the event.
fn gas_burst() -> (f32, f32) {
    let mut w = face_off();
    w.step(&[(
        0,
        Command::Throw {
            slot: 0,
            burst: gas(),
            harm: harm(0, [hit(STATUS_CHOKING, 255, 2), NO_STATUS]),
            recipe: simple_recipe(),
            dir: [0, 0, -1000],
            power: 60,
        },
    )]);
    for _ in 0..120 {
        w.step(&[(0, stand(0)), (4, stand(32_768))]);
        if let Some(Event::Detonate {
            radius_mm, pos_mm, ..
        }) = w.drain_events().into_iter().next()
        {
            return (radius_mm as f32 / 1000.0, pos_mm[2] as f32 / 1000.0);
        }
    }
    panic!("no burst");
}

/// Whether player 0, standing `apart` metres from the place the gas burst, on the side it came from, is put to choking.
fn reached_at(burst_z: f32, apart: f32) -> bool {
    let mut w = burst_with(gas(), harm(0, [hit(STATUS_CHOKING, 255, 2), NO_STATUS]));
    // Player 0 starts at z = 1.2 m and walks toward the cloud until it is `apart` from it.
    let walk_ticks = ((1.2 - (burst_z + apart)) / (WALK_SPEED_MS * tv_sim::DT)).round() as u32;
    let walk = Command::Input {
        forward: 127,
        strafe: 0,
        yaw_q: 0,
        buttons: 0,
    };
    for _ in 0..walk_ticks {
        w.step(&[(0, walk.clone()), (4, stand(32_768))]);
    }
    let mut choked = false;
    for _ in 0..70 {
        w.step(&[(0, stand(0)), (4, stand(32_768))]);
        choked |= statuses_of(&w, 0) & status_bit(STATUS_CHOKING) != 0;
    }
    choked
}

#[test]
fn a_cloud_reaches_as_far_as_the_balloon_burst_and_no_farther() {
    let (reach, burst_z) = gas_burst();
    assert!(reach > 0.3 && reach < 1.0, "reach is {reach} m");
    // The reach is to the body and not the middle of it, which is a body's radius, 0.3 m, farther.
    assert!(reached_at(burst_z, 0.0), "at the middle of it");
    assert!(
        reached_at(burst_z, reach + 0.2),
        "a body's width past the reach, with the body still in it"
    );
    assert!(
        !reached_at(burst_z, reach + 0.6),
        "and out of it when the body is clear"
    );
}
