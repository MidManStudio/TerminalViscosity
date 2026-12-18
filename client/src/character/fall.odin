// ============================================================================
// NOTICE: Full documentation, design decisions, and fix history for this file
// live in docs/client.md, section "fall.odin"
// ============================================================================

package character

import "core:math"

// How a character looks as it goes: falling over backward when it is knocked out, and melting when an acid does it. Each is
// the root matrix of the character with a turn or a squash put on it, from a number that runs from 0 to 1.

FALL_LIFT :: f32(0.12) // how high the body is lifted as it lies down, so that its back is on the floor and not in it

// A matrix that scales along the three axes by `s`.
mat_scale :: proc(s: Vec3) -> Mat {
	m := mat_identity()
	m[0][0], m[1][1], m[2][2] = s.x, s.y, s.z
	return m
}

// The root matrix of a character at `feet` facing `yaw` who is falling over backward: `t` from 0, standing, to 1, lying on
// its back with its head away from where it faced. It turns about the feet, and the body is lifted as it goes over.
root_fallen :: proc(feet: Vec3, yaw: f32, t: f32) -> Mat {
	c := clamp(t, 0, 1)
	lift := mat_translate({feet.x, feet.y + FALL_LIFT * c, feet.z})
	return mat_mul(lift, mat_mul(mat_rotate_y(-yaw), mat_rotate_x(c * math.PI / 2)))
}

// The root matrix of a character at `feet` facing `yaw` who is melting: `t` from 0, as it was, to 1, squashed to a twentieth
// of its height and a third wider, standing where it stood.
root_melted :: proc(feet: Vec3, yaw: f32, t: f32) -> Mat {
	c := clamp(t, 0, 1)
	return mat_mul(root_matrix(feet, yaw), mat_scale({1 + 0.35 * c, 1 - 0.95 * c, 1 + 0.35 * c}))
}
