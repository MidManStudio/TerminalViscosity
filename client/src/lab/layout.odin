// ============================================================================
// NOTICE: Full documentation, design decisions, and fix history for this file
// live in docs/client.md, section "layout.odin"
// ============================================================================

// Package lab is the chemistry lab as data: the boxes it is built from, the
// footprints a player cannot walk through, and the player who walks around it.
// Units are metres. It has no raylib dependency, so it is tested without a window.
package lab

Vec3 :: [3]f32

MAX_BOXES :: 640
MAX_COLLIDERS :: 8

ROOM_W :: f32(24) // along x
ROOM_D :: f32(16) // along z
ROOM_H :: f32(3.6)
COUNTER_HEIGHT :: f32(1.1)

// The bottle wall on the east side: ten dispensers in a row above a counter,
// each with a nozzle that a held vessel can be put under.
DISPENSER_COUNT :: 10
DISPENSER_SPACING :: f32(0.9)
DISPENSER_NOZZLE_X :: f32(11.55)
DISPENSER_NOZZLE_Y :: f32(1.61) // height of the tip of a nozzle

// A box to draw. `emissive` is how much it glows by its own light, from 0 to
// 1, and `gloss` is how much it reflects the room, from 0 to 1.
Box :: struct {
	center:   Vec3,
	size:     Vec3,
	color:    [4]u8,
	emissive: f32,
	gloss:    f32,
}

// A footprint on the floor that the player cannot enter.
Rect :: struct {
	min_x, min_z, max_x, max_z: f32,
}

// A turn and a move that `add_box` applies to every box it is given while `on` is set. A station is built round the
// origin, as if it stood there facing the way it was made, and this puts it where it stands and which way it faces.
// The turn is in quarters about the vertical axis, 0 to 3, and comes before the move.
Xform :: struct {
	on:      bool,
	x, z:    f32, // where the origin of what is being built goes
	quarter: u8,
}

Layout :: struct {
	boxes:          [MAX_BOXES]Box,
	box_count:      int,
	colliders:      [MAX_COLLIDERS]Rect,
	collider_count: int,
	spawn:          Vec3, // where the player starts, eye height ignored
	spawn_yaw:      f32,
	xform:          Xform,
}

COLOR_FLOOR :: [4]u8{196, 204, 212, 255}
COLOR_WALL :: [4]u8{224, 228, 233, 255}
COLOR_CEILING :: [4]u8{212, 218, 225, 255}
COLOR_COUNTER :: [4]u8{46, 54, 64, 255}
COLOR_COUNTER_TOP :: [4]u8{34, 78, 92, 255}
COLOR_GLOW :: [4]u8{60, 230, 215, 255}
COLOR_LIGHT :: [4]u8{255, 255, 255, 255}

// Turns the point (x, z) about the origin by `quarter` quarter turns: 1 sends (x, z) to (-z, x), 2 to (-x, -z) and 3
// to (z, -x). Any other number is counted modulo four.
turn_xz :: proc(x, z: f32, quarter: u8) -> (f32, f32) {
	switch quarter % 4 {
	case 1:
		return -z, x
	case 2:
		return -x, -z
	case 3:
		return z, -x
	}
	return x, z
}

add_box :: proc(l: ^Layout, center, size: Vec3, color: [4]u8, emissive: f32 = 0, gloss: f32 = 0) {
	if l.box_count == MAX_BOXES {
		return
	}
	c, sz := center, size
	if l.xform.on {
		tx, tz := turn_xz(c.x, c.z, l.xform.quarter)
		c = {tx + l.xform.x, c.y, tz + l.xform.z}
		if l.xform.quarter % 2 == 1 {
			sz = {size.z, size.y, size.x} // a box turned a quarter has its width and depth the other way round
		}
	}
	l.boxes[l.box_count] = {c, sz, color, emissive, gloss}
	l.box_count += 1
}

// A counter standing on the floor inside `area`: a glowing plinth, a dark body,
// and a light top that overhangs a little. It also blocks the player.
add_counter :: proc(l: ^Layout, area: Rect) {
	cx := (area.min_x + area.max_x) * 0.5
	cz := (area.min_z + area.max_z) * 0.5
	w := area.max_x - area.min_x
	d := area.max_z - area.min_z
	plinth := f32(0.12)
	top := f32(0.04)
	body := COUNTER_HEIGHT - plinth - top
	add_box(l, {cx, plinth * 0.5, cz}, {w - 0.1, plinth, d - 0.1}, COLOR_GLOW, 1)
	add_box(l, {cx, plinth + body * 0.5, cz}, {w, body, d}, COLOR_COUNTER)
	add_box(l, {cx, plinth + body + top * 0.5, cz}, {w + 0.04, top, d + 0.06}, COLOR_COUNTER_TOP, 0, 0.5)
	if l.collider_count < MAX_COLLIDERS {
		l.colliders[l.collider_count] = area
		l.collider_count += 1
	}
}

// Where the tip of nozzle `i` of the bottle wall is, counting from the south.
dispenser_nozzle :: proc(i: int) -> Vec3 {
	return {DISPENSER_NOZZLE_X, DISPENSER_NOZZLE_Y, (f32(i) - 4.5) * DISPENSER_SPACING}
}

// The board of the bottle wall, for putting a dispenser on a mount. The crosshair is followed to the plane of the
// plates of the empty mounts, the mount it means is the one whose column it is in, within half the space between two
// mounts, and the board is between the heights `MOUNT_LOW` and `MOUNT_HIGH`.
MOUNT_PLANE_X :: ROOM_W * 0.5 - 0.09
MOUNT_HALF_WIDTH :: DISPENSER_SPACING * 0.5
MOUNT_LOW :: f32(1.4)
MOUNT_HIGH :: f32(2.7)

// The mount that a point of the board is on, or -1 if it is on none: too high, too low, or between the columns of two.
mount_at :: proc(y, z: f32) -> int {
	if y < MOUNT_LOW || y > MOUNT_HIGH {
		return -1
	}
	best, near := -1, MOUNT_HALF_WIDTH
	for i in 0 ..< DISPENSER_COUNT {
		d := abs(z - dispenser_nozzle(i).z)
		if d <= near {
			best, near = i, d
		}
	}
	return best
}

// The box the crosshair is tested against for the dispenser on mount `i`: the bottle with its cap, the arm over the
// counter, and the nozzle.
dispenser_aim_box :: proc(i: int) -> (low, high: Vec3) {
	z := dispenser_nozzle(i).z
	return {DISPENSER_NOZZLE_X - 0.05, DISPENSER_NOZZLE_Y - 0.08, z - 0.13}, {ROOM_W * 0.5 - 0.03, 2.47, z + 0.13}
}

// Adds the rack of the bottle wall: a backboard, and for each dispenser a bottle
// in the color of its liquid, an arm, and a nozzle. The colors are given so the
// bottles match what comes out of them.
add_dispensers :: proc(l: ^Layout, colors: [DISPENSER_COUNT][4]u8) {
	all: [DISPENSER_COUNT]bool
	for &p in all {
		p = true
	}
	add_dispensers_with(l, colors, all)
}

// The same, with a dispenser only at the mounts that have one. A mount with none has a dark plate where it would
// be, so that the player can see where one goes.
add_dispensers_with :: proc(l: ^Layout, colors: [DISPENSER_COUNT][4]u8, present: [DISPENSER_COUNT]bool) {
	x_wall := ROOM_W * 0.5
	add_box(l, {x_wall - 0.04, 1.9, 0}, {0.08, 1.8, 9.7}, COLOR_COUNTER)
	metal := [4]u8{70, 78, 90, 255}
	for i in 0 ..< DISPENSER_COUNT {
		z := dispenser_nozzle(i).z
		if !present[i] {
			add_box(l, {x_wall - 0.09, 2.15, z}, {0.02, 0.5, 0.2}, {44, 50, 60, 255}, 0, 0.3) // an empty mount
			continue
		}
		add_box(l, {x_wall - 0.14, 2.15, z}, {0.2, 0.5, 0.2}, colors[i], 0.3, 0.5) // the bottle
		add_box(l, {x_wall - 0.14, 2.43, z}, {0.12, 0.06, 0.12}, metal, 0, 0.5) // its cap
		add_box(l, {(x_wall - 0.14 + DISPENSER_NOZZLE_X) * 0.5, 1.84, z}, {x_wall - 0.14 - DISPENSER_NOZZLE_X, 0.05, 0.05}, metal, 0, 0.5) // the arm
		add_box(l, {DISPENSER_NOZZLE_X, DISPENSER_NOZZLE_Y + 0.11, z}, {0.06, 0.22, 0.06}, metal, 0, 0.5) // the nozzle
	}
}

COUNTER_COUNT :: 5
COUNTER_NORTH :: 0 // the number of each counter in `counter_areas`
COUNTER_SOUTH :: 1
COUNTER_WEST :: 2
COUNTER_ISLAND :: 3
COUNTER_BOTTLE_WALL :: 4
COUNTER_GAP :: f32(0.02) // between a counter and the wall behind it

// The floor that each counter stands on, in the order `build` makes them: along the north, south and west walls,
// the island in the middle, and the counter of the bottle wall. The island is collider 3 of the layout.
counter_areas :: proc() -> [COUNTER_COUNT]Rect {
	half_w := ROOM_W * 0.5
	half_d := ROOM_D * 0.5
	gap := COUNTER_GAP
	return {
		{-half_w + 0.5, -half_d + gap, half_w - 0.5, -half_d + 0.7 + gap}, // north wall
		{-half_w + 0.5, half_d - 0.7 - gap, half_w - 0.5, half_d - gap}, // south wall
		{-half_w + gap, -half_d + 1.2, -half_w + 0.7 + gap, half_d - 1.2}, // west wall
		{-5, -0.7, 5, 0.7}, // the island
		{half_w - 0.7 - gap, -4.8, half_w - gap, 4.8}, // the bottle wall
	}
}

// Fills the layout: a large open room with long counters along the north, south,
// and west walls, a counter for the bottle wall on the east wall with a way
// round it at each end, an island in the middle, and rows of ceiling lights.
build :: proc(l: ^Layout) {
	l^ = {}
	half_w := ROOM_W * 0.5
	half_d := ROOM_D * 0.5
	thick := f32(0.5)

	add_box(l, {0, -thick * 0.5, 0}, {ROOM_W + 2 * thick, thick, ROOM_D + 2 * thick}, COLOR_FLOOR, 0, 1)
	add_box(l, {0, ROOM_H * 0.5, -half_d - thick * 0.5}, {ROOM_W + 2 * thick, ROOM_H, thick}, COLOR_WALL)
	add_box(l, {0, ROOM_H * 0.5, half_d + thick * 0.5}, {ROOM_W + 2 * thick, ROOM_H, thick}, COLOR_WALL)
	add_box(l, {-half_w - thick * 0.5, ROOM_H * 0.5, 0}, {thick, ROOM_H, ROOM_D}, COLOR_WALL)
	add_box(l, {half_w + thick * 0.5, ROOM_H * 0.5, 0}, {thick, ROOM_H, ROOM_D}, COLOR_WALL)
	add_box(l, {0, ROOM_H + thick * 0.5, 0}, {ROOM_W + 2 * thick, thick, ROOM_D + 2 * thick}, COLOR_CEILING)

	// Four rows of light panels, flush with the ceiling.
	for row in 0 ..< 4 {
		z := -half_d + (f32(row) + 0.5) * (ROOM_D / 4)
		for col in 0 ..< 6 {
			x := -half_w + (f32(col) + 0.5) * (ROOM_W / 6)
			add_box(l, {x, ROOM_H - 0.03, z}, {2.4, 0.06, 0.28}, COLOR_LIGHT, 1)
		}
	}

	for area in counter_areas() {
		add_counter(l, area)
	}

	l.spawn = {0, 0, 4.5}
	l.spawn_yaw = 0
}
