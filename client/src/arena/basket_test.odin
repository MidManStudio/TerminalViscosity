// ============================================================================
// NOTICE: Full documentation, design decisions, and fix history for this file
// live in docs/client.md, section "basket_test.odin"
// ============================================================================

package arena

import "../carry"
import "core:testing"

// A player at (1, 1.6, 2) looking toward -z.
facing_ahead :: proc() -> carry.View {
	return {eye = {1, 1.6, 2}, right = {1, 0, 0}, up = {0, 1, 0}, back = {0, 0, 1}}
}

// The same player a quarter turn to the right, looking toward +x.
facing_right :: proc() -> carry.View {
	return {eye = {1, 1.6, 2}, right = {0, 0, 1}, up = {0, 1, 0}, back = {-1, 0, 0}}
}

near_vec :: proc(a, b: Vec3) -> bool {
	return near(a.x, b.x) && near(a.y, b.y) && near(a.z, b.z)
}

@(test)
the_basket_is_ahead_and_to_the_left_and_below_the_eyes :: proc(t: ^testing.T) {
	o := basket_origin(facing_ahead())
	testing.expectf(t, near_vec(o, {0.72, 1.32, 1.45}), "the basket is at %v", o)
}

@(test)
the_basket_turns_with_the_view :: proc(t: ^testing.T) {
	o := basket_origin(facing_right())
	testing.expectf(t, near_vec(o, {1.55, 1.32, 1.72}), "after a quarter turn the basket is at %v", o)
}

@(test)
the_balloons_sit_side_by_side_from_left_to_right_across_the_middle :: proc(t: ^testing.T) {
	v := facing_ahead()
	o := basket_origin(v)
	first, second, third := basket_spot(v, 0), basket_spot(v, 1), basket_spot(v, 2)
	testing.expectf(t, near_vec(first, o + {-0.07, 0.07, 0}), "the first slot is on the left, at %v", first)
	testing.expectf(t, near_vec(second, o + {0, 0.07, 0}), "the second is in the middle, at %v", second)
	testing.expectf(t, near_vec(third, o + {0.07, 0.07, 0}), "the third is on the right, at %v", third)
}

@(test)
the_balloons_are_inside_the_walls_and_over_the_floor :: proc(t: ^testing.T) {
	v := facing_ahead()
	o := basket_origin(v)
	for i in 0 ..< carry.LOADOUT_SLOTS {
		s := basket_spot(v, i)
		// A balloon of 500 ml in the basket is about 0.04 m across its middle on each side.
		testing.expectf(t, abs(s.x - o.x) + 0.04 <= BASKET_SIZE.x * 0.5, "slot %d is clear of the side walls", i)
		testing.expectf(t, abs(s.z - o.z) + 0.04 <= BASKET_SIZE.z * 0.5, "slot %d is clear of the front and back", i)
		testing.expectf(t, s.y > o.y - BASKET_SIZE.y * 0.5, "slot %d is over the floor", i)
	}
}

@(test)
the_balloons_turn_with_the_basket :: proc(t: ^testing.T) {
	v := facing_right()
	o := basket_origin(v)
	first, third := basket_spot(v, 0), basket_spot(v, 2)
	// Looking toward +x the right hand is +z, so the first slot, on the left, has the smaller z.
	testing.expectf(t, near_vec(first, o + {0, 0.07, -0.07}) && near_vec(third, o + {0, 0.07, 0.07}), "the slots are at %v and %v", first, third)
}

@(test)
the_basket_numbers_are_the_ones_the_notes_say :: proc(t: ^testing.T) {
	testing.expect(t, BASKET_SIZE == Vec3{0.28, 0.10, 0.17})
	testing.expect(t, BASKET_SPACING == 0.07 && BASKET_BALLOON_SCALE == 0.7)
	testing.expect(t, BASKET_AHEAD == 0.55 && BASKET_LEFT == 0.28 && BASKET_DOWN == 0.28)
}
