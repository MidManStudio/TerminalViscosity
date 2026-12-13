// ============================================================================
// NOTICE: Full documentation, design decisions, and fix history for this file
// live in docs/client.md, section "door_view.odin"
// ============================================================================

package main

import "lab"
import rl "vendor:raylib"

DOOR_PANEL_COLOR :: [4]u8{112, 124, 142, 255}
DOOR_INSET_COLOR :: [4]u8{86, 98, 116, 255} // the plate let into each leaf
DOOR_HANDLE_COLOR :: [4]u8{208, 216, 228, 255}
DOOR_PANEL_THICK :: f32(0.12)
DOOR_HINT_COLOR :: rl.Color{30, 44, 60, 255}

// How far open each door of a place is, kept from one frame to the next so that the doors move smoothly.
Door_Anims :: [lab.MAX_DOORS]lab.Door_Anim

// The doors of a place for a player who has just come to it at (x, z): open for the one they came through, which is
// next to them, and shut for the rest.
doors_anim_start :: proc(place: lab.Place, x, z: f32) -> (anims: Door_Anims) {
	s := lab.place_shape(place)
	for i in 0 ..< s.door_count {
		anims[i] = lab.door_anim_start(lab.door_distance(s, s.doors[i], x, z))
	}
	return
}

// Moves every door of a place on by `dt` seconds for a player at (x, z).
doors_anim_step :: proc(anims: ^Door_Anims, place: lab.Place, x, z, dt: f32) {
	s := lab.place_shape(place)
	for i in 0 ..< s.door_count {
		lab.door_anim_step(&anims[i], lab.door_distance(s, s.doors[i], x, z), dt)
	}
}

// The size of a part of a door that is `across` wide, `up` high and `thick` through the wall, whichever way the wall faces.
door_part_size :: proc(inward: [2]f32, across, up, thick: f32) -> Vec3 {
	return abs(inward.x) > 0.5 ? Vec3{thick, up, across} : Vec3{across, up, thick}
}

// Draws the two leaves of every door of a place. Each fills half the opening when the door is shut and slides into the
// wall on its side as it opens, along the ease of `lab.door_ease`, so it starts and stops gently. A leaf is a slab with
// a plate let into it, a handle by the middle of the door, and a line of the color of the place beyond where the two
// meet, which goes with the edge as the leaf slides. Called inside 3D mode.
doors_draw :: proc(place: lab.Place, anims: ^Door_Anims) {
	s := lab.place_shape(place)
	half := lab.DOOR_WIDTH * 0.5
	height := lab.DOOR_HEIGHT
	for i in 0 ..< s.door_count {
		d := s.doors[i]
		e := lab.door_ease(anims[i].open)
		c := lab.door_center(s, d)
		inward := lab.side_inward(d.side)
		along := [2]f32{-inward.y, inward.x}
		glow := lab.place_color(d.to)
		// The leaves run in the middle of the thickness of the wall, so that when they have slid apart they are inside
		// the wall on either side of the opening, out of sight but for the line at their edge.
		mid := lab.DOOR_WALL_THICK * 0.5
		for sgn in ([2]f32{-1, 1}) {
			a := sgn * (half * 0.5 + half * e)
			at :: proc(c, inward, along: [2]f32, mid, across, up: f32) -> Vec3 {
				return {c.x - inward.x * mid + along.x * across, up, c.y - inward.y * mid + along.y * across}
			}
			draw_flat_box(at(c, inward, along, mid, a, height * 0.5), door_part_size(inward, half, height, DOOR_PANEL_THICK), DOOR_PANEL_COLOR)
			draw_flat_box(at(c, inward, along, mid, a, height * 0.5), door_part_size(inward, half - 0.16, height - 0.3, DOOR_PANEL_THICK + 0.03), DOOR_INSET_COLOR)
			draw_flat_box(at(c, inward, along, mid, a - sgn * (half * 0.5 - 0.12), 1.05), door_part_size(inward, 0.05, 0.5, DOOR_PANEL_THICK + 0.07), DOOR_HANDLE_COLOR)
			draw_flat_box(at(c, inward, along, mid, a - sgn * half * 0.5, height * 0.5), door_part_size(inward, 0.03, height - 0.1, DOOR_PANEL_THICK + 0.02), glow)
		}
	}
}

// The door that a player at (x, z) is nearest, if one is near enough to be opening: its number, and ok.
door_nearest :: proc(place: lab.Place, x, z: f32) -> (door: int, ok: bool) {
	s := lab.place_shape(place)
	best := lab.DOOR_OPEN_AT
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
