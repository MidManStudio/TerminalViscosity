# tv_sim

## Overview

Deterministic fixed-step simulation core. Commands go in, snapshots and events come out. The crate does no I/O, so the same code can run in a dedicated server, a listen server, or a local session.

Determinism here means: the same seed and the same command stream give the same state on every tick, on the same build. That is what an authoritative server needs. Bit-identical results across different CPUs are not claimed, because the sim uses `f32` arithmetic.

## Modules

### `Cargo.toml`
**What it does:** Package manifest. One dependency, `tv_proto`, by path.

### `lib.rs`
**What it does:** Module list and re-exports of the main types and of the constants of the walking and damage rules.

The numbers of the jetpack and the dash are exported with the others: `JET_FUEL_SECONDS`, `JET_RECHARGE_SECONDS`, `JET_ACCEL_MS2`, `JET_CLIMB_MS`, `JET_CEILING_M`, `DASH_SPEED_MS`, `DASH_TICKS` and `DASH_COOLDOWN_TICKS`.

`CLOUD_TICKS`, `CLOUD_PERIOD_TICKS` and `MAX_CLOUDS` are exported with the others.

### `rng.rs`
**What it does:** `SplitMix64`, a small seedable generator whose state can be read for hashing.

**Decisions:**
- Written in-crate to stay dependency free and to make the state hashable.
- Reserved for chemistry backends. Both `chemistry_core` and `nuclear_core` take seeds, so a backend can draw from `World::rng_mut` and stay inside the determinism check.

**Tests:** unit tests in the file compare the first outputs for two seeds against an independent Python implementation of the published algorithm.

### `chem.rs`
**What it does:** The `ChemBackend` trait, `Outcome`, `NullChem`, and `TableChem`.

**Decisions:**
- The trait is the seam to whatever decides what two compounds do. Adapters over `nuclear_core` and `chemistry_core` will implement it. Those crates are not wired in yet, see `docs/OPEN_DECISIONS.md`.
- `TableChem` is a sorted vector with binary search, not a hash map, so nothing depends on hash iteration order.
- When a pair is listed twice, the later entry wins.

**Benchmarks:** see `benches/benches/sim_bench.rs` (group `chem_lookup_1000_pairs`).

### `balloon.rs`
**What it does:** Recipe validation, dominant compound, and the combined outcome when a balloon bursts.

**Decisions:**
- `MAX_TOTAL_VOLUME_ML = 1000` and the combining rule (largest pair volatility, summed heat) are scaffold placeholders. They exist so the pipeline can be tested end to end, and they are expected to change with the reaction design.
- The dominant compound breaks ties by lowest id, so the answer does not depend on chamber order.

**Benchmarks:** `sim_bench.rs`, bench `impact_outcome_4_chambers`.

### `world.rs`
**What it does:** `World`, the fixed tick, players walking a round arena, balloon flight, detonation events, snapshots, and `state_hash`. A player joins on the first command it sends, or by `join`, and starts on one of eight spawn points on a ring of 14 m, facing the middle. An input command sets the stick and the heading, and every tick moves each player by the stick last sent, at 3.2 m a second, with the diagonals no faster than straight ahead, and keeps them inside the arena wall. A player that sends nothing for half a second stops. A throw leaves from the thrower, at a height of 1.5 m above the feet and half a metre along the aim. A player jumps when the jump button is held on the floor, at 3 m a second upward, the lab's, which is about 46 cm and 0.6 s in the air, and falls at 9.81 m a second squared. A jump cannot be started in the air, so holding the button hops, and the walk goes on in the air as on the floor. The height comes out in the snapshot as the second coordinate of the position. A balloon carries what its thrower said it becomes (a `BurstClass`) from the throw to the burst event, and a throw with a state and a kind that do not go together is refused and counted as rejected. The simulation reads only whether it is a gas, which takes no hit points off at the burst. A balloon also carries what it does to a player (`Harm`). At the burst the hit points taken off are its damage, plus 80 times the larger of the world's own volatility and the thrower's, and less the farther the player is, as before, and the statuses of the harm are put on every player in reach, who is not the thrower and is not knocked out, at their full power. Burning and corroding take hit points off every tick, 10 a second at full power (`STATUS_DRAIN_HP_PER_S`), a second at a time because hit points are whole. Choking stops the player throwing: their throw is refused and counted as rejected. Drowsy slows their walk by half at full power (`DROWSY_SLOW`). A status that is put on one that is on already becomes the stronger of the two and lasts the longer, and a status that has run out has no strength. A player knocked out has none, and none is put on a player who is down.

**Decisions:**
- 60 ticks per second. Semi-implicit Euler integration under constant gravity, and a balloon bursts when it reaches the ground.
- Placeholders: the launch speed per unit of power, the blast radius formula, the walking speed, the throw height, the spawn ring, and every number of the damage rules below. The owner has not specified the combat rules in detail. The rules below are the assumptions made so that a player can be hurt, and are listed in `docs/OPEN_DECISIONS.md`.
- Jumping is a button held in the input, and the quiet timeout lets go of it with the stick, so a client that goes quiet in the air lands once and stays on the floor. The jump speed is the lab's, so the arena feels like the lab.
- The arena is a circle of 20 m radius. A player stops 0.3 m short of the wall and slides along it. A balloon that crosses the wall bursts on it at the height it had, and one that reaches the ground bursts there. The client draws its wall from the same number, and its self-test checks that the two agree.
- Spawn points are constants and not computed from sine and cosine, so a spawn cannot differ between machines. Walking does use `sin_cos` on the heading, so the determinism claim above still stands for the same build and no further.
- A command from a player id beyond `MAX_PLAYERS` is refused and counted. Any command joins its sender, so a throw from a player who never sent an input still has somewhere to leave from.
- At most 40 balloons in flight, so one snapshot with a full player list always fits one datagram. Extra throws are counted in `rejected()`.
- `state_hash` is FNV-1a over tick, RNG state, players (with their buttons, height, hit points and the wait left of one who is knocked out), ids, slots, what each balloon will become, recipes, positions, and velocities. The vertical speed of a player is not hashed, because in a jump it follows from the height. It is the tool for spotting nondeterminism.
- Balloons are kept in creation order and removed with `retain_mut`, so event order is stable.

**Benchmarks:** `sim_bench.rs`, groups `step_60_ticks` and `scripted_match_3600_ticks`.

**Hit points.** Every player starts with `MAX_HEALTH` (100). A balloon that reaches the body of a player, a cylinder of 0.4 m radius standing 1.9 m high on their feet, bursts on them, at the height it had. A balloon that bursts anywhere, on a body, on the ground or on the wall, takes hit points off every other player standing within its radius: the most at the burst, `DAMAGE_BASE_HP` (20) plus `DAMAGE_VOLATILE_HP` (80) times the volatility, and less the farther the burst is from the nearest point of the body, down to nothing at the radius. The distance is measured to the cylinder, so a burst on the floor under a player who has jumped is farther than one beside them on the floor. A player at 0 is knocked out for `RESPAWN_TICKS` (180, three seconds): they cannot walk, jump or throw, balloons pass through them and do no harm to them, and they fall if they were in the air. When the wait is over they come back at their own spawn point with full hit points.

**Decisions:**
- The thrower is never hit by their own balloon and never hurt by its burst. That was not specified. It keeps a balloon thrown straight up from hurting the one who threw it, and the same rule serves a balloon thrown at the feet. Whether a blast that hurts the thrower is wanted is a decision for later.
- A balloon bursts on the first body it meets, so it cannot go through one player to hurt another. A tick moves a balloon at most 0.3 m at the fastest throw, and the body is 0.8 m across, so none passes through a player between two ticks.
- The radius that hurts is the radius of the burst the event carries, so what a client draws and what the simulation does agree, and they change together when the radius formula is replaced.
- Volatility adds to the damage, and is zero until the compound database is shared, so for now every balloon is the same. The damage of the worst balloon, 100, is a full set of hit points.
- Hit points are whole numbers, rounded to the nearest, so a splash at the very edge of the radius hurts by nothing.
- The numbers are first guesses: 10 hit points a second at full power, half the speed at full power, and 80 for volatility, which was the design's already. With the pages' numbers sulfuric acid at a point blank takes 70 and then 6 a second for 6 seconds, and diethyl ether 45 and 64 for its volatility, which is more than a full set of hit points.
- A gas takes no hit points off at the burst, and what it does is its statuses. It is not a cloud that stays: the statuses are put on whoever is in reach when it bursts, and a player who walks in later has none put on.
- Statuses are not scaled by how far the player is, as the damage is. That is a guess, and the simplest one.

**The jetpack and the dash.** A player has a tank of fuel, a wait for the dash, the ticks of a dash left, and the speed along the floor that a dash has. A held jet button with fuel and the feet under the ceiling pushes up at 18 m/s squared on top of gravity, up to a climb of 4 m/s, burns the tank down in 3 s and sets `MOVE_JETTING`. The tank fills in 2.5 s while the player stands on the floor and does not fill in the air. A dash bit, with no wait left, starts a dash: 12 m/s for 12 ticks, which is 2.4 m, in the way the bit says as seen from where the player faces, and not faster along a diagonal, with the wait of 72 ticks counted from its start. Opposite bits cancel. A dash is fixed when it starts, so turning during it does not bend it, and it replaces the walk while it lasts. Drowsy slows it by the same half as the walk. The walls of the arena stop a dash as they stop a walk. Assumed, and not asked for: a dash costs no fuel, it can start in the air and keeps the player's height as it was, a dash that has started is finished even if the player is knocked out in it, and a player who comes back from a knock-out has the tank as it was, which fills while they are down. The numbers, 3 s, 2.5 s, 18, 4, 8 m for the ceiling, 12 m/s, 12 ticks and 72 ticks, are first guesses.

**How a player is knocked out, and clouds of gas.** A player has `cause`, how they were knocked out. A balloon that takes the last hit points sets it to the death in its harm, and a burning or corroding that does it sets it to burned if the fire was the stronger of the two or the same, and melted if the acid was. The snapshot says it while the player is down and says none when they are up. A gas that bursts leaves a cloud where it burst, as wide as its reach, for 240 ticks, which is 4 s. Every 30 ticks a cloud puts the statuses of the balloon on every player inside its reach who is not knocked out, the thrower too, and no hit points are taken. At most 6 clouds stay, and a seventh takes the place of the oldest. The clouds are in the state hash by their time, their place, their reach and their statuses, and the cause is too. Assumed, and not asked for: the thrower is reached by a cloud as everyone is, and a cloud does not move or thin.

### `testkit.rs`
**What it does:** Reproducible command scripts and synthetic chemistry for tests, benchmarks, and the server self-test. The script now has players walk in random directions every third tick as well as throw every fifth, so the determinism check covers movement. The random throws carry the plain class. The random throws carry the plain harm.

**Decisions:** The synthetic table carries no chemical meaning. It exists to exercise lookup cost and the determinism check.

### `world_tests.rs`
**What it does:** Same seed gives the same hash on every tick of a 1200-tick scripted match, different seeds differ, and the hash sees where players are and which way they face. Players join at their spawn point facing the middle, walk at walking speed along their heading, are no faster sideways or on a diagonal, stop when their client goes quiet, and cannot leave the arena or climb the wall by pressing into it at an angle. A throw leaves from the thrower and carries its slot, a lobbed balloon lands and bursts exactly once, and one that hits the wall bursts on it at its height. A jump goes up about 46 cm, comes down in 34 to 40 ticks where it left, cannot be repeated in the air, repeats on landing while the button is held, stops with the input, keeps the walk, and lifts the hand a throw leaves from. Bad commands and players beyond the limit are counted, the balloon cap matches the snapshot capacity, and a full match of 8 players and 40 balloons fits one datagram. A balloon bursts as what its thrower said it was, for two players at once, a throw with a state and kind that do not go together is refused and counted, and the state hash sees what a balloon will become. A balloon takes off the damage it says, the thrower's volatility adds to it, and burning and corroding drain 10 hit points a second for the time they last at full power and in proportion to the power, two of them add, a second one of a kind does not weaken or shorten the first, a status with no power or no time is not put on, a gas takes no hit points off and still puts its statuses on, a choking player cannot throw until it wears off, a drowsy player walks slower in proportion to the power and then at full speed again, a knock-out takes the statuses off, including one already on, and a player who is down is not drained, the thrower gets none from their own balloon, a status that does not exist is refused, every status is in the snapshot as its bit, and the state hash sees the statuses and the part of a hit point that one has taken.

Hit points: players start with 100, a direct hit takes 20 and the balloon bursts on the body at the height it had, the thrower is never hurt by their own balloon, a balloon over a head goes on, a splash takes 15, 4 and 0 off at distances of 0.4 m, 1.2 m and beyond the radius of 1.5 m, volatility adds to a direct hit, five hits knock a player out, a player who is knocked out cannot walk, jump or throw, balloons pass through them, a splash on them does not lengthen the wait, they come back after exactly 180 ticks at their spawn point with full hit points, one who is knocked out in the air comes down, a player in the air takes less of a splash from the floor, and the state hash sees hit points and the wait left when they are all that differs.

The jetpack and dash tests pin the numbers of the notes in absolute heights and distances: a second of the jetpack from the floor lifts about 3.06 m and takes a third of the tank, the climb stops at 4 m/s, the tank does not fill in the air and fills in 2.5 s on the floor, the jetpack stops pushing at the ceiling and runs dry on a long hold, and a player who is down can neither fly nor dash. A dash goes 2.4 m each of the four ways and along a diagonal 1.7 m each way, follows the heading, goes on after its bit is let go and then stops, waits 72 ticks, runs the wait from 255 to ready, is flagged for exactly its 12 ticks, keeps the arc of a jump when it is made in the air, stops at the wall, and is half as long when drowsy. The state hash is checked to see the fuel and the wait for the dash.

The death and cloud tests check that each of the six ways a balloon can kill is the way the snapshot says, that a player who is back up has none, that burning and corroding that do it are burned and melted, that the stronger decides and a tie is fire, that a gas leaves a cloud that keeps its statuses on for 4 s and not longer and puts them on every half second and not every tick, that a player who walks into it is reached and one outside is not, that it reaches as far as the burst did, a body's radius farther, that a player who is knocked out is not reached and has no status when they come back, that no more than 6 stay and the first to go is the second when a seventh bursts, and that a balloon that is not a gas leaves none.

## CI and Workflows

- `.github/workflows/ci.yml` job `rust` runs these tests on Rust 1.75 and stable. Job `determinism` runs `tv_server selftest` twice in separate processes and compares the output.
- `.github/workflows/bench.yml` runs `benches/benches/sim_bench.rs`.

## Fixes and Problems

### `rng.rs`
- Clippy flagged an unparenthesized multiply-then-shift in `below`. The expression was already correct under Rust precedence rules, and it now has explicit parentheses.

### `world.rs`
- A check with deliberate changes found two things redundant in the jump: the test that the vertical speed is zero when a jump starts, which a player on the floor always satisfies, and the vertical speed in the state hash, which follows from the height. Both were removed. Before that, no test could tell the height from the speed in the hash, because they only differ together.
- The tests joined a player with an input command, and then read the spawn heading back. The input carries its own heading, so it replaced the one the player spawned with and the test saw zero. The sim was right and the test was wrong. The tests now join with a throw, or with `join`, which exists so a client can learn where it starts without sending anything.
- A first check of the tests with deliberate bugs found that the hash test could not tell positions apart: a player walking and a player standing differed in their stick and quiet counter as well. It now compares two worlds that end on the same input and differ only in where the player is.

- A check with deliberate changes found the lines that put a returning player back on the floor redundant, because a player who is knocked out falls while they wait. They were removed.
- The same check found four weak tests. Two hash tests differed in more than hit points, because one world had thrown more balloons, so they would have passed with hit points left out of the hash. They now compare two worlds that differ in nothing else. A test of the wait used the constant in its own check, so it could not notice the constant changing, and a literal of three seconds was added. And no test had a player in the air under a burst on the floor, so the distance to the body, including height, was not covered until one was written.
- Nothing about the damage rules has been tried against a person.
- The state hash covers the kind of every balloon, which says its state, so two worlds that differ only in what a balloon will become are not the same world. The hash of the client's selftest run did not change for that, because no balloon is in the air when it is taken. It did change with the statuses, which every player has.
- The state hash covers the statuses on every player (the power and the time of each of the four) and the part of a hit point that a status has taken but not yet taken off.
- A status that has run out has its power set to nothing, so that two worlds that differ in nothing but a status that ended are the same world, and the hash test of the part of a hit point has one thing that differs and not two.
- `tick_status` was first written without a check that the player was up before the drain, because the check looked redundant, and four tests of the knock-out wait failed: a player who is down has no hit points, so the check that they have none was true every tick, and put the wait back to three seconds each time. It checks that the player was up when the tick began now.
- Checked with 45 deliberate changes to the harm and the statuses in `world.rs`, `wire.rs` and `lib.rs` of `tv_ffi`, one at a time, running every test of the workspace each time: all were caught. A first run of 47 left four alive. Two changed conditions that were redundant and were taken out: the power of a status being over nothing before it is put on, and the part of a hit point being cleared when a player is knocked out. Two needed tests that were missing: a choking or a drowsy player is not drained, and a status of kind 0 with something in its other bytes is nothing.
- The jetpack and the dash were first written with three more lines: a dash cleared when a player is knocked out, and the wait and the tank put back when they return. A check of the tests with deliberate changes could not catch any of the three, because a knock-out takes 180 ticks, which is longer than the wait of 72, and the tank comes back by itself on the floor in 150, so the lines were taken out and the assumptions are in the notes above.
- The upward speed is in the state hash now. It was left out because in a jump the height says it, and with a jetpack it does not.
- A deliberate-change check of 45 changes of the simulation, the wire and the ABI caught all but four, which cannot be caught: the lines of the hash for the ticks of a dash left, the two parts of its speed and the upward speed. No two states that differ only in one of them can be built from inputs, since each follows from the history that the other hashed fields already carry. They stay in the hash so that a drift shows in the tick it starts. The first run also found that the tank's floor at zero was redundant, that no test gave a dash to the right at a turned heading, and that the fuel byte could be cut and not rounded without a test noticing. The floor was taken out and the two tests written.
- The cause and the clouds are new. A first test of the cloud that a player who is down is not reached by threw its gas at the player after they were down, so the balloon went through them and burst at the far wall. It starts the cloud first. A test of the cap had its balloons 40 ticks apart, so the first cloud ran out as the seventh burst and the cap was never needed, and it is 20 ticks now. 29 deliberate changes of this and the wire and the ABI were caught but four, which cannot be: the lines of the hash for the time, the reach, the place and the statuses of a cloud. Two worlds that differ only there cannot be built, since each differs in other ways that the hash sees from what made the cloud.

### `lib.rs`
- The numbers of the jetpack and the dash are exported.
- `CLOUD_TICKS`, `CLOUD_PERIOD_TICKS` and `MAX_CLOUDS` are exported.

### `world_tests.rs`
- The tests of the jetpack and the dash are here because they use its helpers. One read a player before the first step and failed with "has not joined", so it joins first now. One expected value was written as `255 * 37 / 72 + 1`, which did not compile because the numbers were bytes, and it is now the 132 that it comes to. The dash test of the wait first stopped one tick short of the tick it says is ready.
- The death and cloud tests are here because they use its helpers. One checks a cloud's reach from the burst the event reports, because the reach is to the body and not its middle, a body's radius farther, which a first version of the test forgot.

