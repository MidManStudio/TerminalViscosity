// ============================================================================
// NOTICE: Full documentation, design decisions, and fix history for this file
// live in docs/client.md, section "fall_test.odin"
// ============================================================================

package character

import "core:math"
import "core:testing"

near_v :: proc(a, b: Vec3) -> bool {
	return abs(a.x - b.x) < 1e-4 && abs(a.y - b.y) < 1e-4 && abs(a.z - b.z) < 1e-4
}

@(test)
a_character_that_has_not_begun_to_fall_or_melt_is_where_it_stood :: proc(t: ^testing.T) {
	feet := Vec3{3, 0.5, -4}
	for yaw in ([?]f32{0, 1.2, -2.5}) {
		stood := root_matrix(feet, yaw)
		for m in ([2]Mat{root_fallen(feet, yaw, 0), root_melted(feet, yaw, 0)}) {
			for p in ([?]Vec3{{0, 1.7, 0}, {0.2, 0.9, -0.3}, {0, 0, 0}}) {
				testing.expectf(t, near_v(mat_point(m, p), mat_point(stood, p)), "yaw %v point %v", yaw, p)
			}
		}
	}
}

@(test)
a_character_falls_over_backward_away_from_where_it_faced :: proc(t: ^testing.T) {
	feet := Vec3{1, 0, 2}
	// Facing -z at yaw 0: the head ends up behind, at +z, and 0.12 up.
	head := mat_point(root_fallen(feet, 0, 1), {0, 1.7, 0})
	testing.expectf(t, near_v(head, {1, 0.12, 3.7}), "head at %v", head)
	// A quarter turn faces +x, so behind is -x.
	head = mat_point(root_fallen(feet, math.PI / 2, 1), {0, 1.7, 0})
	testing.expectf(t, near_v(head, {-0.7, 0.12, 2}), "head at %v", head)
	// Half way over it is at 45 degrees.
	head = mat_point(root_fallen(feet, 0, 0.5), {0, 1.7, 0})
	s := 1.7 * math.sqrt(f32(0.5))
	testing.expectf(t, near_v(head, {1, 0.06 + s, 2 + s}), "half way the head is at %v", head)
}

@(test)
a_character_that_has_fallen_lies_on_the_floor_and_not_in_it :: proc(t: ^testing.T) {
	feet := Vec3{0, 0, 0}
	m := root_fallen(feet, 0, 1)
	// The back of the body is 0.12 behind the middle, and the front is as far in front.
	back := mat_point(m, {0, 1.0, 0.12})
	front := mat_point(m, {0, 1.0, -0.12})
	testing.expectf(t, abs(back.y) < 1e-4, "the back is on the floor: %v", back.y)
	testing.expectf(t, abs(front.y - 0.24) < 1e-4, "the front is 0.24 up: %v", front.y)
	// And it does not matter which way it faced.
	m = root_fallen(feet, 2.1, 1)
	testing.expect(t, abs(mat_point(m, {0, 1.0, 0.12}).y) < 1e-4, "and the back is on the floor whichever way it faced")
	// The feet stay where they were, but for the lift.
	testing.expect(t, near_v(mat_point(m, {0, 0, 0}), {0, 0.12, 0}))
}

@(test)
the_fall_and_the_melt_are_held_between_nothing_and_all :: proc(t: ^testing.T) {
	feet := Vec3{0, 0, 0}
	testing.expect(t, near_v(mat_point(root_fallen(feet, 0, -3), {0, 1.7, 0}), mat_point(root_fallen(feet, 0, 0), {0, 1.7, 0})))
	testing.expect(t, near_v(mat_point(root_fallen(feet, 0, 9), {0, 1.7, 0}), mat_point(root_fallen(feet, 0, 1), {0, 1.7, 0})))
	testing.expect(t, near_v(mat_point(root_melted(feet, 0, -3), {0, 1.7, 0}), {0, 1.7, 0}))
	testing.expect(t, near_v(mat_point(root_melted(feet, 0, 9), {0, 1.7, 0}), mat_point(root_melted(feet, 0, 1), {0, 1.7, 0})))
}

@(test)
a_melting_character_is_squashed_down_and_spread_where_it_stood :: proc(t: ^testing.T) {
	feet := Vec3{2, 0, -1}
	m := root_melted(feet, 0, 1)
	head := mat_point(m, {0, 1.7, 0})
	testing.expectf(t, near_v(head, {2, 1.7 * 0.05, -1}), "head at %v", head)
	side := mat_point(m, {0.2, 0, 0})
	testing.expectf(t, abs(side.x - (2 + 0.27)) < 1e-4 && abs(side.y) < 1e-4, "side at %v", side)
	front := mat_point(m, {0, 0, -0.2})
	testing.expectf(t, abs(front.z - (-1 - 0.27)) < 1e-4, "front at %v", front)
	// Half way it is 0.525 of its height and 1.175 as wide.
	half := mat_point(root_melted(feet, 0, 0.5), {0.2, 1.0, 0})
	testing.expectf(t, near_v(half, {2 + 0.235, 0.525, -1}), "half way %v", half)
	// Facing another way it spreads the same, about the feet.
	turned := mat_point(root_melted(feet, math.PI / 2, 1), {0, 0, -0.2})
	testing.expectf(t, abs(turned.x - (2 + 0.27)) < 1e-4, "turned %v", turned)
}

@(test)
the_scale_matrix_scales_along_each_axis :: proc(t: ^testing.T) {
	m := mat_scale({2, 3, 4})
	testing.expect(t, near_v(mat_point(m, {1, 1, 1}), {2, 3, 4}))
	testing.expect(t, near_v(mat_point(m, {0, 0, 0}), {0, 0, 0}))
	testing.expect_value(t, m[3][3], f32(1))
}
