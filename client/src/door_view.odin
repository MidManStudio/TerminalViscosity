// ============================================================================
// NOTICE: Full documentation, design decisions, and fix history for this file
// live in docs/client.md, section "door_view.odin"
// ============================================================================

package main

import "lab"
import rl "vendor:raylib"

DOOR_PANEL_COLOR :: [4]u8{112, 124, 142, 255}
DOOR_PANEL_THICK :: f32(0.12)
DOOR_HINT_COLOR :: rl.Color{30, 44, 60, 255}

// Draws the two panels of every door of a place, for a player at (x, z). They fill the opening when the door is
// shut and slide apart into the wall as the player comes near, so it is open when they reach it. How far apart they
// are is worked out from where the player is, and no state is kept. Called inside 3D mode.
doors_draw :: proc(place: lab.Place, x, z: f32) {
	s := lab.place_shape(place)
	half := lab.DOOR_WIDTH * 0.5
	for i in 0 ..< s.door_count {
		d := s.doors[i]
		open := lab.door_openness(s, d, x, z)
		c := lab.door_center(s, d)
		inward := lab.side_inward(d.side)
		along := [2]f32{-inward.y, inward.x}
		// The panels run in the middle of the thickness of the wall, so that when they have slid apart they are
		// inside the wall on either side of the opening, out of sight.
		mid := lab.DOOR_WALL_THICK * 0.5
		for sgn in ([2]f32{-1, 1}) {
			a := sgn * (half * 0.5 + half * open)
			at := Vec3{c.x - inward.x * mid + along.x * a, lab.DOOR_HEIGHT * 0.5, c.y - inward.y * mid + along.y * a}
			size := abs(inward.x) > 0.5 ? Vec3{DOOR_PANEL_THICK, lab.DOOR_HEIGHT, half} : Vec3{half, lab.DOOR_HEIGHT, DOOR_PANEL_THICK}
			draw_flat_box(at, size, DOOR_PANEL_COLOR)
		}
	}
}

// The door that a player at (x, z) is nearest, if one is near enough to be opening: its number, and ok.
door_nearest :: proc(place: lab.Place, x, z: f32) -> (door: int, ok: bool) {
	s := lab.place_shape(place)
	best := lab.DOOR_OPEN_FAR
	door = -1
	for i in 0 ..< s.door_count {
		if d := lab.door_distance(s, s.doors[i], x, z); d < best {
			best, door = d, i
		}
	}
	return door, door >= 0
}

// Says where the nearest door goes, at the top of the screen, once it is opening. Also names the place at the top
// left when `name` is set.
draw_door_hint :: proc(w, h: f32, place: lab.Place, x, z: f32) {
	i, ok := door_nearest(place, x, z)
	if !ok {
		return
	}
	s := lab.place_shape(place)
	line: [64]u8
	text := text_in(line[:], "to the %s", lab.place_name(s.doors[i].to))
	size := max(i32(20), i32(h) / 30)
	rl.DrawText(text, i32(w) / 2 - rl.MeasureText(text, size) / 2, i32(h) / 12, size, DOOR_HINT_COLOR)
}
