// ============================================================================
// NOTICE: Full documentation, design decisions, and fix history for this file
// live in docs/client.md, section "basket.odin"
// ============================================================================

package arena

import "../carry"

// Where the basket is that the player carries in the left hand, and where the balloons of the loadout sit in it. It is
// only a place: the drawing is in the client's `arena_view.odin`. All of it is worked out from the eyes and the
// directions the player faces, so the basket turns with the view and stays where a left hand would hold it.

BASKET_AHEAD :: f32(0.55) // how far in front of the eyes the middle of the basket is, in metres
BASKET_LEFT :: f32(0.28) // how far to the left of the eyes
BASKET_DOWN :: f32(0.28) // how far below the eyes
BASKET_SIZE :: Vec3{0.28, 0.10, 0.17} // across, high and deep, in metres
BASKET_SPACING :: f32(0.07) // between the middles of two balloons side by side
BASKET_BALLOON_SCALE :: f32(0.7) // a balloon in the basket is drawn this many times the size of one in the hand

// The middle of the basket.
basket_origin :: proc(v: carry.View) -> Vec3 {
	return v.eye + (-v.back) * BASKET_AHEAD - v.right * BASKET_LEFT - v.up * BASKET_DOWN
}

// Where the middle of the balloon of loadout slot `slot` sits in the basket: the slots side by side from left to right,
// the first on the left, and a little above the floor so that the knot shows over the rim. A slot keeps its place
// whether or not the others hold a balloon.
basket_spot :: proc(v: carry.View, slot: int) -> Vec3 {
	across := (f32(slot) - f32(carry.LOADOUT_SLOTS - 1) * 0.5) * BASKET_SPACING
	return basket_origin(v) + v.right * across + v.up * (BASKET_SIZE.y * 0.5 + 0.02)
}
