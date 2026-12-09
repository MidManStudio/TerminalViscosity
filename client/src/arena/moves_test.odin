// ============================================================================
// NOTICE: Full documentation, design decisions, and fix history for this file
// live in docs/client.md, section "moves_test.odin"
// ============================================================================

package arena

import "core:testing"

FRAME :: f32(1.0 / 60.0)

// Runs the tracker for `seconds` with the button held or not, and returns what the last frame said.
tap_for :: proc(t: ^Jump_Tap, held: bool, seconds: f32) -> (jump, jet: bool) {
	frames := int(seconds / FRAME + 0.5)
	for _ in 0 ..< frames {
		jump, jet = jump_tap_update(t, held, FRAME)
	}
	return
}

@(test)
a_second_tap_that_is_held_is_the_jetpack :: proc(t: ^testing.T) {
	tap: Jump_Tap
	jump, jet := tap_for(&tap, true, 1)
	testing.expect(t, jump && !jet, "the first press is a jump and holding it does not make it the jetpack")
	tap = {}
	jump, jet = tap_for(&tap, true, 0.1)
	testing.expect(t, jump && !jet, "a short first press is a jump too")
	jump, jet = tap_for(&tap, false, 0.1)
	testing.expect(t, !jump && !jet, "let go, nothing is held")
	jump, jet = tap_for(&tap, true, 0.5)
	testing.expect(t, jump && jet, "a press soon after is the jetpack, and it stays on while held")
	jump, jet = tap_for(&tap, false, 1.0 / 60.0)
	testing.expect(t, !jump && !jet, "let go, the jetpack is off")
}

@(test)
a_press_after_the_window_is_not_a_second_tap :: proc(t: ^testing.T) {
	tap: Jump_Tap
	tap_for(&tap, true, 0.1)
	tap_for(&tap, false, 0.15)
	_, jet := tap_for(&tap, true, FRAME)
	testing.expect(t, jet, "0.25 s after the first press began is a second tap")
	tap_for(&tap, false, 0.5)
	_, jet = tap_for(&tap, true, FRAME)
	testing.expect(t, !jet, "0.5 s after the last press began is not")
}

@(test)
the_window_runs_from_the_start_of_a_press_and_not_from_its_end :: proc(t: ^testing.T) {
	tap: Jump_Tap
	// Held for 0.4 s, and the next press comes a frame after it is let go: 0.4 s since the first one began.
	tap_for(&tap, true, 0.4)
	tap_for(&tap, false, FRAME)
	_, jet := tap_for(&tap, true, FRAME)
	testing.expect(t, !jet, "a long first press leaves no window")
	// A short one, with the next press 0.3 s after it began.
	tap = {}
	tap_for(&tap, true, 0.1)
	tap_for(&tap, false, 0.2 - FRAME)
	_, jet = tap_for(&tap, true, FRAME)
	testing.expect(t, jet, "0.3 s after a press began is in the window")
}

@(test)
a_third_tap_after_a_second_is_a_second_tap_again :: proc(t: ^testing.T) {
	tap: Jump_Tap
	tap_for(&tap, true, 0.05)
	tap_for(&tap, false, 0.05)
	_, jet := tap_for(&tap, true, 0.05)
	testing.expect(t, jet)
	tap_for(&tap, false, 0.05)
	_, jet = tap_for(&tap, true, 0.05)
	testing.expect(t, jet, "tapping on keeps the jetpack coming")
}

@(test)
a_button_never_pressed_is_never_the_jetpack :: proc(t: ^testing.T) {
	tap: Jump_Tap
	jump, jet := tap_for(&tap, false, 2)
	testing.expect(t, !jump && !jet)
	// The very first press of a new tracker is not a second tap either.
	_, jet = tap_for(&tap, true, FRAME)
	testing.expect(t, !jet)
}

@(test)
a_dash_points_where_the_stick_does_when_it_is_out_at_the_rim :: proc(t: ^testing.T) {
	Case :: struct {
		push: [2]f32,
		dir:  Dash,
		rim:  bool,
	}
	cases := [?]Case {
		{{0, 1}, .Forward, true},
		{{0, -1}, .Back, true},
		{{1, 0}, .Right, true},
		{{-1, 0}, .Left, true},
		{{0.95, 0}, .Right, true},
		{{0.92, 0}, .Right, true},
		{{-0.92, 0}, .Left, true},
		{{0, -0.95}, .Back, true},
		{{0.85, 0}, .None, false},
		{{0.5, 0.5}, .None, false},
		{{0, 0}, .None, false},
		{{0.7, 0.72}, .Forward, true},
		{{0.72, 0.7}, .Right, true},
		{{-0.72, 0.7}, .Left, true},
		{{0.7, -0.72}, .Back, true},
		{{0.7, 0.7}, .Forward, true},
		{{-0.7, -0.7}, .Back, true},
	}
	for c in cases {
		dir, rim := dash_of_stick(c.push)
		testing.expectf(t, dir == c.dir && rim == c.rim, "push %v gave %v, rim %v", c.push, dir, rim)
	}
}

@(test)
the_dash_button_shows_at_the_rim_and_stays_a_moment_after :: proc(t: ^testing.T) {
	pad: Dash_Pad
	testing.expect(t, !dash_pad_shown(pad), "it starts hidden")
	dash_pad_update(&pad, {-1, 0}, FRAME)
	testing.expect(t, dash_pad_shown(pad) && pad.dir == .Left)
	for _ in 0 ..< 15 {
		dash_pad_update(&pad, {0, 0}, FRAME)
	}
	testing.expect(t, dash_pad_shown(pad) && pad.dir == .Left, "0.25 s after the stick came back it still shows, the same way")
	for _ in 0 ..< 6 {
		dash_pad_update(&pad, {0, 0}, FRAME)
	}
	testing.expect(t, !dash_pad_shown(pad), "0.35 s after, it is gone")
	dash_pad_update(&pad, {0, 1}, FRAME)
	testing.expect(t, dash_pad_shown(pad) && pad.dir == .Forward, "and it comes back for the way the stick points now")
	dash_pad_update(&pad, {1, 0}, FRAME)
	testing.expect(t, pad.dir == .Right, "and follows the stick from one edge to another")
}

@(test)
a_stick_held_at_the_rim_keeps_the_dash_button_up_as_long_as_it_stays :: proc(t: ^testing.T) {
	pad: Dash_Pad
	for _ in 0 ..< 300 {
		dash_pad_update(&pad, {0, -1}, FRAME)
	}
	testing.expect(t, dash_pad_shown(pad) && pad.dir == .Back)
	for _ in 0 ..< 21 {
		dash_pad_update(&pad, {0, -0.5}, FRAME)
	}
	testing.expect(t, !dash_pad_shown(pad), "a stick inside the rim does not keep it up")
}

@(test)
a_stick_inside_the_rim_never_shows_the_dash_button :: proc(t: ^testing.T) {
	pad: Dash_Pad
	for _ in 0 ..< 120 {
		dash_pad_update(&pad, {0.6, 0.6}, FRAME)
		testing.expect(t, !dash_pad_shown(pad))
	}
}

@(test)
the_jump_button_says_what_a_tap_does_before_it_is_touched :: proc(t: ^testing.T) {
	up := Player_View {
		hp   = 100,
		fuel = 0.5,
	}
	face, usable := jump_face(up)
	testing.expect(t, face == .Jump && usable, "on the floor it jumps")
	hurt := up
	hurt.hp = 0
	face, usable = jump_face(hurt)
	testing.expect(t, face == .Jump && !usable, "knocked out on the floor it can do nothing")
	air := up
	air.pos.y = 1.5
	face, usable = jump_face(air)
	testing.expect(t, face == .Jet && usable, "in the air with fuel a tap starts the jetpack")
	air.fuel = 0
	face, usable = jump_face(air)
	testing.expect(t, face == .Jet && !usable, "with no fuel it is dim")
	air.fuel = 1
	air.hp = 0
	face, usable = jump_face(air)
	testing.expect(t, face == .Jet && !usable, "a player who is down cannot use it")
}

@(test)
the_dash_is_ready_when_the_wait_is_over_and_the_player_is_up :: proc(t: ^testing.T) {
	p := Player_View {
		hp = 100,
	}
	testing.expect(t, dash_ready(p))
	p.dash_wait = 0.004
	testing.expect(t, !dash_ready(p), "any wait left is not ready")
	p.dash_wait = 1
	testing.expect(t, !dash_ready(p))
	p.dash_wait = 0
	p.hp = 0
	testing.expect(t, !dash_ready(p), "knocked out is not ready")
}

@(test)
the_move_bits_are_the_wires_and_are_read_one_at_a_time :: proc(t: ^testing.T) {
	testing.expect(t, MOVE_JETTING == 1 && MOVE_DASHING == 2)
	p := Player_View {
		moves = MOVE_DASHING,
	}
	testing.expect(t, has_move(p, MOVE_DASHING) && !has_move(p, MOVE_JETTING))
	p.moves = MOVE_JETTING | MOVE_DASHING
	testing.expect(t, has_move(p, MOVE_DASHING) && has_move(p, MOVE_JETTING))
}
