// ============================================================================
// NOTICE: Full documentation, design decisions, and fix history for this file
// live in docs/client.md, section "bot_move_test.odin"
// ============================================================================

package arena

import "core:math"
import "core:testing"

// The way a dash goes on the floor, as an x and a z, for a player with this heading: the simulation's own rule.
dash_world :: proc(d: Dash, heading: f32) -> [2]f32 {
	s, c := math.sin(heading), math.cos(heading)
	switch d {
	case .Forward:
		return {s, -c}
	case .Back:
		return {-s, c}
	case .Right:
		return {c, s}
	case .Left:
		return {-c, -s}
	case .None:
		return {}
	}
	return {}
}

// How many steps in `steps` the bot dashes, with the match it sees held still.
dashes_in :: proc(b: ^Bot, v: ^Match_View, steps: int) -> (count: int) {
	for _ in 0 ..< steps {
		if bot_step(b, v, 0, STEP).input.dash != .None {
			count += 1
		}
	}
	return
}

@(test)
a_bot_dashes_the_way_it_sidesteps :: proc(t: ^testing.T) {
	for seed in 1 ..= 20 {
		b, v := dodger(u32(seed))
		b.dodge_chance, b.react_min, b.react_max, b.dash_chance = 1, 0, 0, 1
		act := bot_step(&b, &v, 0, STEP)
		testing.expectf(t, act.input.dash == .Left || act.input.dash == .Right, "seed %d: a dash across the balloon's path, not %v", seed, act.input.dash)
		want := dash_world(act.input.dash, act.input.yaw)
		m := world_move(act.input)
		testing.expectf(t, want.x * m.x + want.y * m.y > 0.7 * math.sqrt(m.x * m.x + m.y * m.y), "seed %d: the dash %v goes with the sidestep %v", seed, want, m)
	}
}

@(test)
a_bot_dashes_once_for_a_sidestep :: proc(t: ^testing.T) {
	b, v := dodger(3)
	b.dodge_chance, b.react_min, b.react_max, b.dash_chance = 1, 0, 0, 1
	testing.expect_value(t, dashes_in(&b, &v, 60), 1)
}

@(test)
a_bot_whose_dash_is_not_ready_waits_for_it_and_then_dashes :: proc(t: ^testing.T) {
	b, v := dodger(3)
	b.dodge_chance, b.react_min, b.react_max, b.dash_chance = 1, 0, 0, 1
	v.players[0].dash_wait = 0.5
	testing.expect_value(t, dashes_in(&b, &v, 30), 0)
	v.players[0].dash_wait = 0
	testing.expect_value(t, dashes_in(&b, &v, 30), 1)
}

@(test)
a_bot_that_is_knocked_out_or_sees_nothing_never_dashes :: proc(t: ^testing.T) {
	b, v := duel(8.5)
	b.dash_chance = 1
	testing.expect_value(t, dashes_in(&b, &v, 600), 0)
	b, v = dodger(5)
	b.dodge_chance, b.react_min, b.react_max, b.dash_chance = 1, 0, 0, 1
	v.players[0].hp = 0
	testing.expect_value(t, dashes_in(&b, &v, 60), 0)
}

@(test)
a_bot_that_never_dashes_does_not :: proc(t: ^testing.T) {
	for seed in 1 ..= 10 {
		b, v := dodger(u32(seed))
		b.dodge_chance, b.react_min, b.react_max, b.dash_chance = 1, 0, 0, 0
		testing.expect_value(t, dashes_in(&b, &v, 60), 0)
	}
}

@(test)
a_bot_dashes_in_about_half_its_sidesteps_as_it_is_played :: proc(t: ^testing.T) {
	dashed := 0
	for seed in 1 ..= 200 {
		b, v := dodger(u32(seed))
		b.dodge_chance, b.react_min, b.react_max = 1, 0, 0
		if dashes_in(&b, &v, 30) > 0 {
			dashed += 1
		}
	}
	testing.expectf(t, dashed >= 70 && dashed <= 130, "%v of 200 sidesteps were dashes, about half are", dashed)
}

@(test)
the_way_a_bot_dashes_follows_its_push_and_its_heading :: proc(t: ^testing.T) {
	Case :: struct {
		wish:    [2]f32,
		heading: f32,
		dash:    Dash,
	}
	cases := [?]Case {
		{{1, 0}, 0, .Right},
		{{-1, 0}, 0, .Left},
		{{0, -1}, 0, .Forward},
		{{0, 1}, 0, .Back},
		{{1, 0}, math.PI / 2, .Forward},
		{{-1, 0}, math.PI / 2, .Back},
		{{0, 1}, math.PI / 2, .Right},
		{{1, -1}, 0, .Right},
		{{0.6, -1}, 0, .Forward},
	}
	for c in cases {
		testing.expectf(t, bot_dash_for(c.wish, c.heading) == c.dash, "push %v facing %v: %v", c.wish, c.heading, bot_dash_for(c.wish, c.heading))
	}
}

// The steps, from `from` to `to` seconds, on which the bot holds the jetpack, its tank at `fuel`: the lengths of each
// flight and the seconds from the start of one to the start of the next.
flights_in :: proc(b: ^Bot, v: ^Match_View, seconds: int) -> (lengths, starts: [dynamic]f32) {
	was := false
	run := f32(0)
	for step in 0 ..< seconds * 60 {
		jet := bot_step(b, v, 0, STEP).input.jet
		if jet {
			if !was {
				append(&starts, f32(step) / 60)
			}
			run += STEP
		} else if was {
			append(&lengths, run)
			run = 0
		}
		was = jet
	}
	return
}

@(test)
a_bot_flies_every_so_often_for_a_short_time :: proc(t: ^testing.T) {
	b, v := duel(8.5)
	v.players[0].fuel = 1
	lengths, starts := flights_in(&b, &v, 120)
	defer delete(lengths)
	defer delete(starts)
	testing.expectf(t, len(starts) >= 10 && len(starts) <= 26, "%v flights in two minutes", len(starts))
	for l in lengths {
		testing.expectf(t, l >= 0.45 && l <= 1.25, "a flight of %v seconds", l)
	}
	for i in 1 ..< len(starts) {
		gap := starts[i] - starts[i - 1]
		testing.expectf(t, gap >= 4.9 && gap <= 10.3, "%v seconds from one flight to the next", gap)
	}
}

@(test)
a_bot_with_little_fuel_does_not_start_a_flight :: proc(t: ^testing.T) {
	for fuel in ([?]f32{0, 0.3, 0.59}) {
		b, v := duel(8.5)
		v.players[0].fuel = fuel
		lengths, starts := flights_in(&b, &v, 60)
		testing.expectf(t, len(starts) == 0, "fuel %v: %v flights", fuel, len(starts))
		delete(lengths)
		delete(starts)
	}
	b, v := duel(8.5)
	v.players[0].fuel = 0.61
	lengths, starts := flights_in(&b, &v, 60)
	testing.expect(t, len(starts) > 0, "with 0.61 it does")
	delete(lengths)
	delete(starts)
}

@(test)
a_flight_ends_when_the_tank_runs_dry :: proc(t: ^testing.T) {
	b, v := duel(8.5)
	v.players[0].fuel = 1
	for _ in 0 ..< 60 * 12 {
		if bot_step(&b, &v, 0, STEP).input.jet {
			break
		}
	}
	v.players[0].fuel = 0
	testing.expect(t, !bot_step(&b, &v, 0, STEP).input.jet, "no fuel, no jetpack, though the flight had time left")
}

@(test)
the_movement_choices_do_not_change_the_bots_other_choices :: proc(t: ^testing.T) {
	// The same seed, with the dash and the flights asked for or not, throws the same balloons at the same times.
	a, va := duel(8.5)
	c, vc := duel(8.5)
	a.dash_chance, c.dash_chance = 1, 0
	va.players[0].fuel, vc.players[0].fuel = 1, 0
	for step in 0 ..< 60 * 30 {
		x, y := bot_step(&a, &va, 0, STEP), bot_step(&c, &vc, 0, STEP)
		testing.expectf(t, x.throw == y.throw && x.input.forward == y.input.forward && x.input.strafe == y.input.strafe && x.input.jump == y.input.jump, "step %d: the two bots diverged", step)
	}
}

@(test)
every_bot_has_its_own_first_flight_and_a_stream_of_its_own :: proc(t: ^testing.T) {
	seen: [8]f32
	for seed in 1 ..= 8 {
		b := bot_new(u32(seed))
		testing.expectf(t, b.fly_in >= BOT_FLY_MIN && b.fly_in <= BOT_FLY_MAX, "seed %d waits %v for its first flight", seed, b.fly_in)
		testing.expect(t, b.move_rng != 0 && b.dash_chance == BOT_DASH_CHANCE)
		seen[seed - 1] = b.fly_in
	}
	different := 0
	for i in 1 ..< len(seen) {
		if seen[i] != seen[0] {
			different += 1
		}
	}
	testing.expect(t, different >= 6, "the bots do not all fly at the same time")
	testing.expect(t, BOT_DASH_CHANCE == 0.5 && BOT_FLY_FUEL == 0.6 && BOT_FLY_MIN == 5 && BOT_FLY_MAX == 10)
}
