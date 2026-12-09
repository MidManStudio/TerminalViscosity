// ============================================================================
// NOTICE: Full documentation, design decisions, and fix history for this file
// live in docs/client.md, section "moves.odin"
// ============================================================================

package arena

// The client's side of the jetpack and the dash: what a thumb has to do to ask for them, and what the buttons say
// before they are touched. The world decides what happens; nothing here moves anybody.

DOUBLE_TAP_S :: f32(0.35) // a press of the jump button this soon after the last press began is the second tap
DASH_RIM :: f32(0.9) // how far out the stick must be pushed, from 0 to 1, to count as all the way out
DASH_SHOW_S :: f32(0.3) // how long the dash button stays on the screen after the stick comes back from the rim

MOVE_JETTING :: u8(1) // a bit of Player_View.moves: the jetpack is burning, tv_proto::MOVE_JETTING
MOVE_DASHING :: u8(2) // a bit of Player_View.moves: a dash is going on, tv_proto::MOVE_DASHING

// Which way a dash goes, as seen from where the player faces.
Dash :: enum u8 {
	None,
	Forward,
	Back,
	Left,
	Right,
}

// Tells a second tap of the jump button, held, from a plain press. The jetpack is a tap, then a second tap that is
// not let go of.
Jump_Tap :: struct {
	window: f32, // seconds left in which a press counts as the second tap, below zero when it has run out
	held:   bool, // whether the button was down at the last update
	jet:    bool, // whether the press that is going on is a second tap
}

// Moves the tracker on by `dt` seconds with the button `held` or not. Returns whether the jump button is held, and
// whether the jetpack is, which is when the press began a second tap and the button has not been let go since.
jump_tap_update :: proc(t: ^Jump_Tap, held: bool, dt: f32) -> (jump, jet: bool) {
	t.window -= dt
	if held && !t.held {
		t.jet = t.window > 0
		t.window = DOUBLE_TAP_S
	}
	t.held = held
	return held, held && t.jet
}

// The way a push of the stick points, snapped to the four ways of a dash, and whether the stick is out at the rim.
// `push` is the stick from -1 to 1 with x to the right and y forward. Along a diagonal the way that is more forward
// or back wins, so that a tie goes to forward or back.
dash_of_stick :: proc(push: [2]f32) -> (dir: Dash, rim: bool) {
	if push.x * push.x + push.y * push.y < DASH_RIM * DASH_RIM {
		return .None, false
	}
	if abs(push.y) >= abs(push.x) {
		return push.y > 0 ? .Forward : .Back, true
	}
	return push.x > 0 ? .Right : .Left, true
}

// The dash button: it shows when the stick has been out at the rim, in the way the stick pointed, and goes a moment
// after the stick comes back, so that a thumb on the other side has time to reach it.
Dash_Pad :: struct {
	dir:  Dash, // the way the stick pointed the last time it was at the rim
	left: f32, // seconds the button still shows, below zero when it is gone
}

dash_pad_update :: proc(p: ^Dash_Pad, push: [2]f32, dt: f32) {
	p.left -= dt
	if dir, rim := dash_of_stick(push); rim {
		p.dir = dir
		p.left = DASH_SHOW_S
	}
}

dash_pad_shown :: proc(p: Dash_Pad) -> bool {
	return p.left > 0
}

// What the jump button says: "jump" on the floor, and in the air what a second tap would do.
Jump_Face :: enum u8 {
	Jump,
	Jet,
}

// What the jump button says and whether it can do anything now: on the floor it jumps, in the air a second tap
// starts the jetpack if there is fuel, and a player who is knocked out can do neither. It is known before it is
// touched, so the button can be drawn bright or dim.
jump_face :: proc(p: Player_View) -> (face: Jump_Face, usable: bool) {
	if on_floor(p) {
		return .Jump, !knocked_out(p)
	}
	return .Jet, !knocked_out(p) && p.fuel > 0
}

// Whether a dash can start now: the wait is over and the player is up.
dash_ready :: proc(p: Player_View) -> bool {
	return p.dash_wait == 0 && !knocked_out(p)
}

// Whether `bit` of the player's `moves` is set, for example MOVE_JETTING.
has_move :: proc(p: Player_View, bit: u8) -> bool {
	return p.moves & bit != 0
}
