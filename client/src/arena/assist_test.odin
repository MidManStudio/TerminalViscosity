// ============================================================================
// NOTICE: Full documentation, design decisions, and fix history for this file
// live in docs/client.md, section "assist_test.odin"
// ============================================================================

package arena

import "core:math"
import "core:testing"

// The unit vector from the hand of a player at `from` to the middle of the chest of one at `to`: where a player
// points who aims straight at them, which does not allow for the fall of the balloon.
straight_at :: proc(from, to: Vec3) -> Vec3 {
	d := to + {0, BOT_CHEST, 0} - (from + {0, BOT_HAND_HEIGHT, 0})
	return d / math.sqrt(d.x * d.x + d.y * d.y + d.z * d.z)
}

len3 :: proc(v: Vec3) -> f32 {
	return math.sqrt(v.x * v.x + v.y * v.y + v.z * v.z)
}

// A tracker that has watched a player at `pos` walk at `vel` for a second, and the view of it.
watched :: proc(me: Player_View, other: Player_View, vel: Vec3) -> (tr: Tracker, v: Match_View) {
	pos := other.pos
	for _ in 0 ..< 60 {
		other_now := other
		other_now.pos = pos
		v = view_of(me, other_now)
		tracker_update(&tr, &v, STEP)
		pos += vel * STEP
	}
	// The view now is where the player is after that second.
	moved := other
	moved.pos = pos
	v = view_of(me, moved)
	return
}

@(test)
a_throw_aimed_straight_at_a_player_is_bent_up_to_meet_them :: proc(t: ^testing.T) {
	assisted, plain, total := 0, 0, 0
	for dist in ([?]f32{4, 7, 10, 13, 16}) {
		for power in ([?]u8{120, 150, 180}) {
			me, other := alive(0, 0, 0), alive(1, 0, -dist)
			v := view_of(me, other)
			tr: Tracker
			aim := straight_at(me.pos, other.pos)
			a := assist_aim(&v, &tr, 0, aim, power)
			if !a.active {
				continue // out of reach at this power
			}
			total += 1
			if flies_into_body(me.pos, {dir = a.dir, power = power}, other.pos) {
				assisted += 1
			}
			if flies_into_body(me.pos, {dir = aim, power = power}, other.pos) {
				plain += 1
			}
		}
	}
	testing.expectf(t, total >= 10, "%v throws were in reach", total)
	testing.expectf(t, assisted >= total - 1, "%v of %v assisted throws hit", assisted, total)
	testing.expectf(t, plain < assisted, "%v plain throws hit, fewer than the %v assisted", plain, assisted)
}

@(test)
a_throw_leads_a_player_who_is_walking :: proc(t: ^testing.T) {
	hits, plain_hits := 0, 0
	for vel in ([?]Vec3{{3.2, 0, 0}, {-3.2, 0, 0}, {0, 0, 3.2}, {2.2, 0, 2.2}}) {
		me, other := alive(0, 0, 0), alive(1, -2, -10)
		tr, v := watched(me, other, vel)
		moved := v.players[1]
		aim := straight_at(me.pos, moved.pos)
		a := assist_aim(&v, &tr, 0, aim, 170)
		testing.expect(t, a.active, "a throw of 170 reaches 10 m")
		if flies_into_body(me.pos, {dir = a.dir, power = 170}, moved.pos, vel) {
			hits += 1
		}
		if flies_into_body(me.pos, {dir = aim, power = 170}, moved.pos, vel) {
			plain_hits += 1
		}
		near := closest_approach(me.pos, {dir = a.dir, power = 170}, moved.pos, vel)
		far := closest_approach(me.pos, {dir = aim, power = 170}, moved.pos, vel)
		testing.expectf(t, near < far * 0.3, "velocity %v: the assisted throw came %v from the chest, the plain one %v", vel, near, far)
	}
	testing.expectf(t, hits >= 3, "%v of 4 walking players were hit", hits)
	testing.expectf(t, plain_hits < hits, "%v plain throws hit", plain_hits)
}

@(test)
the_assist_bends_the_throw_by_its_strength_of_the_way_to_the_solved_one :: proc(t: ^testing.T) {
	me, other := alive(0, 0, 0), alive(1, 0, -12)
	v := view_of(me, other)
	tr: Tracker
	aim := straight_at(me.pos, other.pos)
	a := assist_aim(&v, &tr, 0, aim, 160)
	solved, ok := assist_solve(me.pos, other.pos, {}, 16)
	testing.expect(t, ok && a.active)
	whole := math.acos(clamp(aim.x * solved.x + aim.y * solved.y + aim.z * solved.z, -1, 1))
	moved := math.acos(clamp(aim.x * a.dir.x + aim.y * a.dir.y + aim.z * a.dir.z, -1, 1))
	testing.expectf(t, whole > 0.03, "the arc is %v radians", whole)
	testing.expectf(t, abs(moved / whole - ASSIST_STRENGTH) < 0.03, "bent %v of the way", moved / whole)
	testing.expectf(t, abs(len3(a.dir) - 1) < 1e-4, "still a unit vector: %v", len3(a.dir))
}

@(test)
a_throw_aimed_off_by_less_than_the_cone_is_pulled_toward_the_player :: proc(t: ^testing.T) {
	me, other := alive(0, 0, 0), alive(1, 0, -10)
	v := view_of(me, other)
	tr: Tracker
	want := straight_at(me.pos, other.pos)
	for off in ([?]f32{-0.12, -0.06, 0.06, 0.12}) {
		aim := look_dir({yaw = off, pitch = math.asin(want.y)})
		a := assist_aim(&v, &tr, 0, aim, 170)
		testing.expectf(t, a.candidate && a.active && a.target == 1, "off by %v is inside the cone", off)
		got := math.atan2(a.dir.x, -a.dir.z)
		testing.expectf(t, abs(got) < abs(off) * 0.4, "off by %v it goes %v off", off, got)
	}
}

@(test)
only_a_player_inside_the_cone_range_and_standing_is_helped_toward :: proc(t: ^testing.T) {
	tr: Tracker
	aim := Vec3{0, 0, -1}
	power := u8(170)
	// Outside the cone: 10 m away and 3 m to the side is 17 degrees.
	v := view_of(alive(0, 0, 0), alive(1, 3, -10))
	testing.expect(t, !assist_aim(&v, &tr, 0, aim, power).candidate, "outside the cone")
	// Too near, too far.
	v = view_of(alive(0, 0, 0), alive(1, 0, -1.2))
	testing.expect(t, !assist_aim(&v, &tr, 0, straight_at({}, {0, 0, -1.2}), power).candidate, "too near, aimed straight at")
	v = view_of(alive(0, 0, 0), alive(1, 0, -45))
	testing.expect(t, !assist_aim(&v, &tr, 0, aim, power).candidate, "too far")
	// Knocked out.
	down := alive(1, 0, -10)
	down.hp = 0
	v = view_of(alive(0, 0, 0), down)
	testing.expect(t, !assist_aim(&v, &tr, 0, aim, power).candidate, "knocked out")
	// Nobody but the thrower.
	v = view_of(alive(0, 0, 0))
	testing.expect(t, !assist_aim(&v, &tr, 0, aim, power).candidate, "alone")
	// A thrower who is knocked out is not helped.
	hurt := alive(0, 0, 0)
	hurt.hp = 0
	v = view_of(hurt, alive(1, 0, -10))
	a := assist_aim(&v, &tr, 0, aim, power)
	testing.expect(t, !a.candidate && a.dir == aim, "a thrower who is down")
	// Near the ends of the range, aimed straight at them: 2.5 m and 35 m are in.
	v = view_of(alive(0, 0, 0), alive(1, 0, -2.5))
	testing.expect(t, assist_aim(&v, &tr, 0, straight_at({}, {0, 0, -2.5}), 100).candidate, "2.5 m is in")
	v = view_of(alive(0, 0, 0), alive(1, 0, -35))
	testing.expect(t, assist_aim(&v, &tr, 0, straight_at({}, {0, 0, -35}), 100).candidate, "35 m is in")
}

@(test)
of_two_players_in_the_cone_the_one_nearer_the_aim_is_chosen :: proc(t: ^testing.T) {
	tr: Tracker
	// One at 10 m a little to the left, one at 14 m a little to the right, and the aim a little nearer the second.
	v := view_of(alive(0, 0, 0), alive(1, -0.8, -10), alive(2, 0.5, -14))
	aim := Vec3{0.03, 0.0, -1}
	aim = aim / len3(aim)
	a := assist_aim(&v, &tr, 0, aim, 180)
	testing.expect_value(t, a.target, u8(2))
	aim = Vec3{-0.06, 0, -1}
	aim = aim / len3(aim)
	testing.expect_value(t, assist_aim(&v, &tr, 0, aim, 180).target, u8(1))
}

@(test)
a_throw_that_cannot_reach_is_not_bent :: proc(t: ^testing.T) {
	me, other := alive(0, 0, 0), alive(1, 0, -20)
	v := view_of(me, other)
	tr: Tracker
	aim := straight_at(me.pos, other.pos)
	a := assist_aim(&v, &tr, 0, aim, POWER_MIN)
	testing.expect(t, a.candidate && !a.active, "a weak throw at 20 m has a candidate and no help")
	testing.expect(t, a.dir == aim, "and is thrown as aimed")
	testing.expect_value(t, a.target, u8(1))
}

@(test)
a_player_in_the_air_is_aimed_at_where_they_are :: proc(t: ^testing.T) {
	me, other := alive(0, 0, 0), alive(1, 0, -10)
	other.pos.y = 3
	v := view_of(me, other)
	tr: Tracker
	aim := straight_at(me.pos, other.pos)
	a := assist_aim(&v, &tr, 0, aim, 170)
	testing.expect(t, a.active)
	testing.expect(t, flies_into_body(me.pos, {dir = a.dir, power = 170}, other.pos), "the balloon meets a player three metres up")
}

@(test)
the_tracker_learns_how_fast_a_player_goes_and_forgets_those_who_leave :: proc(t: ^testing.T) {
	me, other := alive(0, 0, 0), alive(1, 5, -10)
	tr, _ := watched(me, other, {3.2, 0, 1.2})
	testing.expectf(t, abs(tr.vel[1].x - 3.2) < 0.05 && abs(tr.vel[1].z - 1.2) < 0.05, "it thinks %v", tr.vel[1])
	testing.expect(t, tr.vel[0] == {} && tr.have[0] && tr.have[1])
	// The first sight has no speed, and a player who leaves the view is forgotten.
	fresh: Tracker
	v := view_of(me, other)
	tracker_update(&fresh, &v, STEP)
	testing.expect(t, fresh.vel[1] == {} && fresh.have[1])
	alone := view_of(me)
	tracker_update(&tr, &alone, STEP)
	testing.expect(t, !tr.have[1] && tr.vel[1] == {}, "gone from the view, gone from the tracker")
	// A player who comes back starts again.
	tracker_update(&tr, &v, STEP)
	testing.expect(t, tr.vel[1] == {})
	// An id the tracker has no place for is left alone.
	stray := alive(9, 1, 1)
	v = view_of(me, stray)
	tracker_update(&tr, &v, STEP)
}

@(test)
a_point_is_projected_onto_the_screen_by_the_field_of_view :: proc(t: ^testing.T) {
	eye, forward, right, up := Vec3{0, 1.6, 0}, Vec3{0, 0, -1}, Vec3{1, 0, 0}, Vec3{0, 1, 0}
	aspect := f32(1600.0 / 720.0)
	nx, ny, depth, ok := project_point(eye, forward, right, up, {0, 1.6, -10}, 70, aspect)
	testing.expect(t, ok && abs(nx) < 1e-5 && abs(ny) < 1e-5 && abs(depth - 10) < 1e-4, "straight ahead is the middle")
	nx, ny, depth, ok = project_point(eye, forward, right, up, {1, 2.6, -10}, 70, aspect)
	testing.expectf(t, ok && abs(nx - 0.0643) < 0.001 && abs(ny - 0.1428) < 0.001, "a metre right and up at 10 m is (%v, %v)", nx, ny)
	nx, ny, _, ok = project_point(eye, forward, right, up, {-2, 0.6, -5}, 70, aspect)
	testing.expectf(t, ok && nx < 0 && ny < 0, "left and down is negative both ways: (%v, %v)", nx, ny)
	_, _, _, ok = project_point(eye, forward, right, up, {0, 1.6, 5}, 70, aspect)
	testing.expect(t, !ok, "behind is not on the screen")
	_, _, _, ok = project_point(eye, forward, right, up, {0, 1.6, -0.05}, 70, aspect)
	testing.expect(t, !ok, "too near is not on the screen")
	// The edge of the field of view is at 1: the point at 35 degrees up.
	_, ny, _, ok = project_point(eye, forward, right, up, {0, 1.6 + 10 * math.tan(f32(35 * math.PI / 180)), -10}, 70, aspect)
	testing.expectf(t, ok && abs(ny - 1) < 0.001, "the top edge is %v", ny)
}

@(test)
the_assist_numbers_are_the_ones_the_notes_say :: proc(t: ^testing.T) {
	testing.expect(t, ASSIST_CONE == 0.15 && ASSIST_STRENGTH == 0.9 && ASSIST_LEAD == 0.9)
	testing.expect(t, ASSIST_MIN_M == 2 && ASSIST_MAX_M == 40 && ASSIST_VEL_SMOOTH == 8)
}

@(test)
the_tracker_smooths_what_it_sees_and_ignores_a_step_of_no_time :: proc(t: ^testing.T) {
	me, other := alive(0, 0, 0), alive(1, 5, -10)
	tr, v := watched(me, other, {3.2, 0, 0})
	// The player stops: one step later the speed has dropped by dt * 8 of the way, a seventh, and not all the way.
	v.players[1].pos = tr.pos[1]
	tracker_update(&tr, &v, STEP)
	testing.expectf(t, abs(tr.vel[1].x - 3.2 * (1 - STEP * ASSIST_VEL_SMOOTH)) < 0.03, "after a stop it thinks %v", tr.vel[1].x)
	// A view that comes with no time passed changes nothing, and is not a speed of infinity.
	before := tr.vel[1]
	moved := v
	moved.players[1].pos.x += 4
	tracker_update(&tr, &moved, 0)
	testing.expect(t, tr.vel[1] == before && tr.pos[1].x == moved.players[1].pos.x, "no time, the speed stays and the place is taken")
}

@(test)
the_solved_throw_passes_within_a_hand_of_the_chest_of_a_player_standing_or_walking :: proc(t: ^testing.T) {
	for dist in ([?]f32{4, 7, 10, 14}) {
		for power in ([?]u8{110, 140, 180}) {
			me, other := alive(0, 0, 0), alive(1, 0, -dist)
			dir, ok := assist_solve(me.pos, other.pos, {}, f32(power) * 0.1)
			if !ok {
				continue
			}
			near := closest_approach(me.pos, {dir = dir, power = power}, other.pos)
			testing.expectf(t, near < 0.12, "%v m at power %v: %v from the chest", dist, power, near)
		}
	}
	// And a player in the air and off to one side.
	me, other := alive(0, 0, 0), alive(1, 3, -9)
	other.pos.y = 2
	dir, ok := assist_solve(me.pos, other.pos, {}, 15)
	near := closest_approach(me.pos, {dir = dir, power = 150}, other.pos)
	testing.expectf(t, ok && near < 0.12, "in the air: %v from the chest", near)
	// Walking across, toward and away, at a speed the tracker would see.
	// A lob, at 11 m/s over 9 m, is in the air for 1.3 s and the flight time must allow for how steeply it goes: across the
	// path the throw is then within a third of a metre, and without that allowance it is not.
	for vel in ([?]Vec3{{3.2, 0, 0}, {-3.2, 0, 0}}) {
		dir, ok = assist_solve(me.pos, {-2, 0, -9}, vel, 11)
		near = closest_approach(me.pos, {dir = dir, power = 110}, {-2, 0, -9}, vel)
		testing.expectf(t, ok && near < 0.34, "a lob at a player walking at %v: %v from the chest", vel, near)
	}
	// The lead is 0.9 of the way, so across the path the throw is a tenth of the lead behind them, which is within 0.25 m.
	Walk :: struct {
		vel:    Vec3,
		within: f32,
	}
	for w in ([?]Walk{{{3.2, 0, 0}, 0.25}, {{-3.2, 0, 0}, 0.25}, {{0, 0, 3.2}, 0.1}, {{0, 0, -3.2}, 0.1}, {{2.2, 0, 2.2}, 0.15}}) {
		dir, ok = assist_solve(me.pos, {-2, 0, -10}, w.vel, 17)
		near = closest_approach(me.pos, {dir = dir, power = 170}, {-2, 0, -10}, w.vel)
		testing.expectf(t, ok && near < w.within, "walking at %v: %v from the chest", w.vel, near)
	}
}
