// ============================================================================
// NOTICE: Full documentation, design decisions, and fix history for this file
// live in docs/client.md, section "building.odin"
// ============================================================================

package lab

import "core:math"

// The lab is one place of a building. A hallway joins it to other rooms, and a place exists only while the player is
// in it: the scene of a place is made when the player goes in and let go when they go out. A door is how: the player
// walks up to it, it opens as they come near, and going through it takes them to the door on the other side, which
// is in another place. Nothing of the place they left is in the world any more. This file is the building as data:
// which places there are, where the doors are, and the floor and walls of every place but the lab's furniture.

Place :: enum u8 {
	Lab,
	Hallway,
	Shop, // nothing in it yet
	Range, // the firing range, nothing in it yet
	Broker, // nothing in it yet
}

PLACE_COUNT :: len(Place)

// The wall of a place that a door is in. North is toward -z, south toward +z, east toward +x and west toward -x.
Side :: enum u8 {
	North,
	East,
	South,
	West,
}

DOOR_WIDTH :: f32(1.6) // the width of the opening
DOOR_HEIGHT :: f32(2.4)
DOOR_DEPTH :: f32(1.2) // the dark vestibule behind a door, which is what an open door shows
DOOR_ZONE_DEPTH :: f32(0.55) // how close to its wall the middle of the player has to be to go through a door
DOOR_ZONE_MARGIN :: f32(0.1) // and how far from the sides of the opening
DOOR_OPEN_AT :: f32(3.0) // a door starts to open when the middle of the player comes nearer than this
DOOR_CLOSE_AT :: f32(4.0) // and starts to shut when it goes farther, so a player at the edge does not set it flapping
DOOR_SPEED :: f32(2.0) // the share of its travel that a door moves in a second, so it takes half a second to open
DOOR_WALK_MS :: f32(2.4) // how fast the player walks on through a door while the screen goes black, metres a second
DOOR_ARRIVE_DISTANCE :: f32(1.3) // how far in front of its door the player comes out of it
DOOR_WALL_THICK :: f32(0.5)

MAX_DOORS :: 4

// A door of a place: which wall it is in, where along that wall (x on the north and south walls, z on the east and west
// ones), and the door it comes out of on the other side: place `to`, door number `arrives` of that place.
Door :: struct {
	side:    Side,
	along:   f32,
	to:      Place,
	arrives: int,
}

// The size of a place, from its middle, and its doors.
Shape :: struct {
	half_w, half_d: f32, // half the width along x, half the depth along z
	height:         f32,
	doors:          [MAX_DOORS]Door,
	door_count:     int,
}

// The shape of a place. The lab's door is on the east wall at the south end, where its counters leave a way. The doors of
// the hallway are the lab at its west end, the shop and the broker on its north wall and the range on its south wall,
// and each room has one door, on the wall that the hallway's door for it faces, so that walking out of the hallway
// and into a room is going the same way.
place_shape :: proc(p: Place) -> Shape {
	switch p {
	case .Lab:
		return {half_w = ROOM_W * 0.5, half_d = ROOM_D * 0.5, height = ROOM_H, doors = {0 = {.East, 6.2, .Hallway, 0}}, door_count = 1}
	case .Hallway:
		return {
			half_w = 18,
			half_d = 3,
			height = 4.2,
			doors = {0 = {.West, 0, .Lab, 0}, 1 = {.North, -8, .Shop, 0}, 2 = {.South, 0, .Range, 0}, 3 = {.North, 8, .Broker, 0}},
			door_count = 4,
		}
	case .Shop:
		return {half_w = 5, half_d = 4, height = 3.2, doors = {0 = {.South, 0, .Hallway, 1}}, door_count = 1}
	case .Range:
		return {half_w = 5, half_d = 4, height = 3.2, doors = {0 = {.North, 0, .Hallway, 2}}, door_count = 1}
	case .Broker:
		return {half_w = 5, half_d = 4, height = 3.2, doors = {0 = {.South, 0, .Hallway, 3}}, door_count = 1}
	}
	return {}
}

place_name :: proc(p: Place) -> string {
	switch p {
	case .Lab:
		return "lab"
	case .Hallway:
		return "hallway"
	case .Shop:
		return "shop"
	case .Range:
		return "firing range"
	case .Broker:
		return "broker"
	}
	return ""
}

// The color of the sign over a door that goes to a place, and of the door's glow.
place_color :: proc(p: Place) -> [4]u8 {
	switch p {
	case .Lab:
		return {60, 230, 215, 255}
	case .Hallway:
		return {200, 210, 225, 255}
	case .Shop:
		return {240, 190, 70, 255}
	case .Range:
		return {240, 90, 80, 255}
	case .Broker:
		return {110, 220, 110, 255}
	}
	return {255, 255, 255, 255}
}

// The way a wall faces into its place, as a unit direction on the floor: a door in the north wall faces +z.
side_inward :: proc(side: Side) -> [2]f32 {
	switch side {
	case .North:
		return {0, 1}
	case .East:
		return {-1, 0}
	case .South:
		return {0, -1}
	case .West:
		return {1, 0}
	}
	return {}
}

// Where the middle of a door is, on the plane of its wall.
door_center :: proc(s: Shape, d: Door) -> [2]f32 {
	switch d.side {
	case .North:
		return {d.along, -s.half_d}
	case .East:
		return {s.half_w, d.along}
	case .South:
		return {d.along, s.half_d}
	case .West:
		return {-s.half_w, d.along}
	}
	return {}
}

// The floor that the middle of a player has to be on to go through a door: the width of the opening less a margin
// each side, and as deep from the wall as `DOOR_ZONE_DEPTH`. A player's middle cannot be nearer than their radius to a
// wall, and the zone reaches past that, so it can be walked into.
door_zone :: proc(s: Shape, d: Door) -> Rect {
	c := door_center(s, d)
	half := DOOR_WIDTH * 0.5 - DOOR_ZONE_MARGIN
	in_x, in_z := side_inward(d.side).x, side_inward(d.side).y
	switch d.side {
	case .North, .South:
		a, b := c.y, c.y + in_z * DOOR_ZONE_DEPTH
		return {c.x - half, min(a, b), c.x + half, max(a, b)}
	case .East, .West:
		a, b := c.x, c.x + in_x * DOOR_ZONE_DEPTH
		return {min(a, b), c.y - half, max(a, b), c.y + half}
	}
	return {}
}

// The door of the place that a player at (x, z) is in the zone of, if any.
door_hit :: proc(s: Shape, x, z: f32) -> (door: int, hit: bool) {
	for i in 0 ..< s.door_count {
		zone := door_zone(s, s.doors[i])
		if x >= zone.min_x && x <= zone.max_x && z >= zone.min_z && z <= zone.max_z {
			return i, true
		}
	}
	return -1, false
}

// How far a player at (x, z) is from the middle of a door, in metres.
door_distance :: proc(s: Shape, d: Door, x, z: f32) -> f32 {
	c := door_center(s, d)
	return math.sqrt((x - c.x) * (x - c.x) + (z - c.y) * (z - c.y))
}

// A door that moves. `open` is how far it has gone from 0 shut to 1 open, and `want` is where it is going: it starts to
// open when the player comes nearer than DOOR_OPEN_AT and to shut when they go farther than DOOR_CLOSE_AT, and between
// the two it goes on as it was. It moves at DOOR_SPEED whatever the player does, which is what keeps it from
// twitching when they walk about near it, and what the old way, worked out from where they stood, did not.
Door_Anim :: struct {
	open: f32,
	want: bool,
}

// The door of a player who has just come to a place: open if they are within DOOR_OPEN_AT, shut if not, and not moving.
door_anim_start :: proc(distance: f32) -> Door_Anim {
	near := distance < DOOR_OPEN_AT
	return {open = near ? 1 : 0, want = near}
}

// Moves a door on by `dt` seconds for a player `distance` metres from the middle of it.
door_anim_step :: proc(a: ^Door_Anim, distance, dt: f32) {
	if distance < DOOR_OPEN_AT {
		a.want = true
	} else if distance > DOOR_CLOSE_AT {
		a.want = false
	}
	step := DOOR_SPEED * dt
	if a.want {
		a.open = min(a.open + step, 1)
	} else {
		a.open = max(a.open - step, 0)
	}
}

// Eases a number from 0 to 1 so that it starts and ends slowly: how far the leaves of a door are apart, and how black the
// screen is.
door_ease :: proc(t: f32) -> f32 {
	c := clamp(t, 0, 1)
	return c * c * (3 - 2 * c)
}

// Where a player at (x, z) is after walking `step` metres on through door `d`: along the way the door goes and toward the
// line down the middle of the doorway, and no farther than the middle of the vestibule behind the wall.
door_walk_through :: proc(s: Shape, d: Door, x, z, step: f32) -> (nx, nz: f32) {
	c := door_center(s, d)
	out := side_inward(d.side) * -1
	across := [2]f32{-out.y, out.x}
	past := (x - c.x) * out.x + (z - c.y) * out.y // how far through the plane of the wall, negative before it
	side := (x - c.x) * across.x + (z - c.y) * across.y // how far off the line down the middle of the doorway
	past = min(past + step, DOOR_WALL_THICK + DOOR_DEPTH * 0.5)
	side -= clamp(side, -step * 0.6, step * 0.6)
	return c.x + out.x * past + across.x * side, c.y + out.y * past + across.y * side
}

// Where a player comes out of door `i` of a place and which way they face: `DOOR_ARRIVE_DISTANCE` in front of the
// door, facing away from its wall. Yaw 0 looks toward -z and a positive yaw turns toward +x.
door_arrival :: proc(p: Place, i: int) -> (x, z, yaw: f32) {
	s := place_shape(p)
	if i < 0 || i >= s.door_count {
		return 0, 0, 0
	}
	d := s.doors[i]
	c := door_center(s, d)
	in_dir := side_inward(d.side)
	return c.x + in_dir.x * DOOR_ARRIVE_DISTANCE, c.y + in_dir.y * DOOR_ARRIVE_DISTANCE, math.atan2(in_dir.x, -in_dir.y)
}

// The floor that a player can walk on in a place, which the layout of it says.
place_walk :: proc(s: Shape) -> Rect {
	return {-s.half_w, -s.half_d, s.half_w, s.half_d}
}

COLOR_DOOR_FRAME :: [4]u8{58, 66, 78, 255}
COLOR_DOOR_DARK :: [4]u8{24, 28, 34, 255}

// Adds one wall of a place as boxes, with the openings of its doors in it: the stretches of wall between them, and
// over each opening a lintel to the ceiling.
add_wall :: proc(l: ^Layout, s: Shape, side: Side, color: [4]u8) {
	thick := DOOR_WALL_THICK
	// The wall runs along x on the north and south sides and along z on the east and west ones, and the north and
	// south walls reach to the outside of the east and west ones, so the corners are shut.
	along_x := side == .North || side == .South
	lo := -(along_x ? s.half_w + thick : s.half_d)
	hi := along_x ? s.half_w + thick : s.half_d
	plane := f32(0)
	switch side {
	case .North:
		plane = -s.half_d - thick * 0.5
	case .South:
		plane = s.half_d + thick * 0.5
	case .East:
		plane = s.half_w + thick * 0.5
	case .West:
		plane = -s.half_w - thick * 0.5
	}
	// The openings on this wall, from the low end to the high.
	gaps: [MAX_DOORS][2]f32
	n := 0
	for i in 0 ..< s.door_count {
		d := s.doors[i]
		if d.side == side {
			gaps[n] = {d.along - DOOR_WIDTH * 0.5, d.along + DOOR_WIDTH * 0.5}
			n += 1
		}
	}
	for i in 1 ..< n {
		for j := i; j > 0 && gaps[j][0] < gaps[j - 1][0]; j -= 1 {
			gaps[j], gaps[j - 1] = gaps[j - 1], gaps[j]
		}
	}
	// A box of the wall from `a` to `b` along it, from the floor to `y0` to `y1`.
	piece :: proc(l: ^Layout, along_x: bool, plane, a, b, y0, y1, thick: f32, color: [4]u8) {
		if b - a < 1e-4 {
			return
		}
		mid, length := (a + b) * 0.5, b - a
		if along_x {
			add_box(l, {mid, (y0 + y1) * 0.5, plane}, {length, y1 - y0, thick}, color)
		} else {
			add_box(l, {plane, (y0 + y1) * 0.5, mid}, {thick, y1 - y0, length}, color)
		}
	}
	at := lo
	for g in 0 ..< n {
		piece(l, along_x, plane, at, gaps[g][0], 0, s.height, thick, color)
		piece(l, along_x, plane, gaps[g][0], gaps[g][1], DOOR_HEIGHT, s.height, thick, color) // the lintel
		at = gaps[g][1]
	}
	piece(l, along_x, plane, at, hi, 0, s.height, thick, color)
}

// Adds the frame of a door, the dark vestibule behind it, and the sign over it that says where it goes.
add_doorway :: proc(l: ^Layout, s: Shape, d: Door) {
	c := door_center(s, d)
	out := side_inward(d.side) * -1 // toward the outside of the place
	half := DOOR_WIDTH * 0.5
	glow := place_color(d.to)
	// The things made here are laid out for a door in a wall facing +z (a north wall) and turned for the others.
	// A point is (across the opening, up, out through the wall), and goes where the wall is.
	at :: proc(c, out: [2]f32, across, up, away: f32) -> Vec3 {
		perp := [2]f32{-out.y, out.x}
		return {c.x + perp.x * across + out.x * away, up, c.y + perp.y * across + out.y * away}
	}
	size :: proc(out: [2]f32, across, up, away: f32) -> Vec3 {
		if abs(out.x) > 0.5 {
			return {away, up, across}
		}
		return {across, up, away}
	}
	thick := DOOR_WALL_THICK
	// The frame: two posts that glow and a header.
	for sgn in ([2]f32{-1, 1}) {
		add_box(l, at(c, out, sgn * (half + 0.04), DOOR_HEIGHT * 0.5, thick * 0.5), size(out, 0.08, DOOR_HEIGHT, thick + 0.06), COLOR_DOOR_FRAME, 0, 0.4)
		add_box(l, at(c, out, sgn * (half - 0.02), DOOR_HEIGHT * 0.5, -0.02), size(out, 0.03, DOOR_HEIGHT, 0.04), glow, 1)
	}
	add_box(l, at(c, out, 0, DOOR_HEIGHT + 0.04, thick * 0.5), size(out, DOOR_WIDTH + 0.16, 0.08, thick + 0.06), COLOR_DOOR_FRAME, 0, 0.4)
	add_box(l, at(c, out, 0, DOOR_HEIGHT - 0.02, -0.02), size(out, DOOR_WIDTH - 0.1, 0.03, 0.04), glow, 1)
	// The vestibule: a floor, a ceiling, a back and two sides, dark, past the wall.
	deep := DOOR_DEPTH
	start := thick
	add_box(l, at(c, out, 0, -0.02, start + deep * 0.5), size(out, DOOR_WIDTH, 0.04, deep), COLOR_DOOR_DARK)
	add_box(l, at(c, out, 0, DOOR_HEIGHT + 0.02, start + deep * 0.5), size(out, DOOR_WIDTH, 0.04, deep), COLOR_DOOR_DARK)
	// The back of it is lit in the color of the place the door goes to, dimly, so that an open door is not a black hole.
	beyond := [4]u8{glow.r / 4, glow.g / 4, glow.b / 4, 255}
	add_box(l, at(c, out, 0, DOOR_HEIGHT * 0.5, start + deep + 0.02), size(out, DOOR_WIDTH + 0.08, DOOR_HEIGHT, 0.04), beyond, 0.5)
	for sgn in ([2]f32{-1, 1}) {
		add_box(l, at(c, out, sgn * (half + 0.02), DOOR_HEIGHT * 0.5, start + deep * 0.5), size(out, 0.04, DOOR_HEIGHT, deep), COLOR_DOOR_DARK)
	}
	// The sign, on the inside of the wall over the opening.
	in_dir := side_inward(d.side)
	sign_at := Vec3{c.x + in_dir.x * 0.03, DOOR_HEIGHT + 0.35, c.y + in_dir.y * 0.03}
	sign_size := size(out, 1.0, 0.22, 0.04)
	add_box(l, sign_at, sign_size, glow, 1)
}

// Fills the layout for a place. The lab is `build`. Any other place is a plain room of its shape: a floor, a ceiling,
// walls with their doors, rows of ceiling lights, and the way the player can walk set to its floor.
// The broker's room has a counter along its north wall, where a vessel is handed over, and a board on the same wall, to
// the left of it as the player comes in, where the contract is posted. The counter is a footprint that blocks the player,
// and the board is a flat panel on the wall.
BROKER_COUNTER :: Rect{0.8, -3.6, 3.8, -2.7}
BROKER_BOARD_CENTER :: [3]f32{-2.5, 1.7, -3.94}
BROKER_BOARD_SIZE :: [3]f32{2.4, 1.2, 0.1}

// The box of the counter, from its low corner to its high one, which the crosshair is tested against.
broker_counter_box :: proc() -> (lo, hi: [3]f32) {
	return {BROKER_COUNTER.min_x, 0, BROKER_COUNTER.min_z}, {BROKER_COUNTER.max_x, COUNTER_HEIGHT, BROKER_COUNTER.max_z}
}

// The box of the board, in the same way.
broker_board_box :: proc() -> (lo, hi: [3]f32) {
	half := BROKER_BOARD_SIZE * 0.5
	return BROKER_BOARD_CENTER - half, BROKER_BOARD_CENTER + half
}

// What stands in the broker's room: the counter with a glowing plate on it, and the board with a glowing edge.
add_broker :: proc(l: ^Layout) {
	add_counter(l, BROKER_COUNTER)
	cx := (BROKER_COUNTER.min_x + BROKER_COUNTER.max_x) * 0.5
	cz := (BROKER_COUNTER.min_z + BROKER_COUNTER.max_z) * 0.5
	green := place_color(.Broker)
	add_box(l, {cx, COUNTER_HEIGHT + 0.006, cz}, {0.9, 0.012, 0.5}, green, 1)
	add_box(l, BROKER_BOARD_CENTER, BROKER_BOARD_SIZE, {26, 34, 40, 255}, 0, 0.3)
	edge := BROKER_BOARD_CENTER + {0, BROKER_BOARD_SIZE.y * 0.5 + 0.03, 0.02}
	add_box(l, edge, {BROKER_BOARD_SIZE.x + 0.1, 0.06, 0.08}, green, 1)
}

// The shop's room has a counter along its north wall, facing the door, with a medikit on it, a shelf of boxes behind,
// and a lit sign over that.
SHOP_COUNTER :: Rect{-1.5, -3.6, 1.5, -2.7}

// The box that the crosshair is tested against: the counter and what stands on it.
shop_counter_box :: proc() -> (lo, hi: [3]f32) {
	return {SHOP_COUNTER.min_x, 0, SHOP_COUNTER.min_z}, {SHOP_COUNTER.max_x, COUNTER_HEIGHT + 0.3, SHOP_COUNTER.max_z}
}

add_shop :: proc(l: ^Layout) {
	add_counter(l, SHOP_COUNTER)
	cz := (SHOP_COUNTER.min_z + SHOP_COUNTER.max_z) * 0.5
	amber := place_color(.Shop)
	red := [4]u8{220, 50, 50, 255}
	// The medikit: a white case with a red cross on its front.
	add_box(l, {0, COUNTER_HEIGHT + 0.11, cz}, {0.36, 0.22, 0.18}, {236, 238, 240, 255}, 0, 0.6)
	add_box(l, {0, COUNTER_HEIGHT + 0.11, cz + 0.093}, {0.14, 0.045, 0.006}, red, 0.4)
	add_box(l, {0, COUNTER_HEIGHT + 0.11, cz + 0.093}, {0.045, 0.14, 0.006}, red, 0.4)
	// The shelf on the wall with boxes on it, and the sign.
	add_box(l, {0, 1.55, -3.86}, {2.8, 0.05, 0.28}, COLOR_METAL, 0, 0.5)
	for x, i in ([5]f32{-1.1, -0.55, 0, 0.55, 1.1}) {
		height := f32(i % 2 == 0 ? 0.3 : 0.22)
		add_box(l, {x, 1.575 + height * 0.5, -3.86}, {0.34, height, 0.2}, {150, 120, 84, 255}, 0, 0.2)
	}
	add_box(l, {0, 2.35, -3.97}, {1.8, 0.4, 0.06}, amber, 1)
}

build_place :: proc(l: ^Layout, p: Place) {
	if p == .Lab {
		build(l)
		return
	}
	s := place_shape(p)
	l^ = {}
	thick := DOOR_WALL_THICK
	add_box(l, {0, -thick * 0.5, 0}, {s.half_w * 2 + 2 * thick, thick, s.half_d * 2 + 2 * thick}, COLOR_FLOOR, 0, 1)
	add_box(l, {0, s.height + thick * 0.5, 0}, {s.half_w * 2 + 2 * thick, thick, s.half_d * 2 + 2 * thick}, COLOR_CEILING)
	for side in Side {
		add_wall(l, s, side, COLOR_WALL)
	}
	for i in 0 ..< s.door_count {
		add_doorway(l, s, s.doors[i])
	}
	// Light panels along the middle of the ceiling, about every four metres, and for a room a pair of rows.
	count := max(1, int(s.half_w * 2 / 4))
	rows := s.half_d > 2 ? 2 : 1
	for row in 0 ..< rows {
		z := rows == 1 ? f32(0) : (f32(row) - 0.5) * s.half_d
		for col in 0 ..< count {
			x := -s.half_w + (f32(col) + 0.5) * (s.half_w * 2 / f32(count))
			add_box(l, {x, s.height - 0.03, z}, {2.0, 0.06, 0.28}, COLOR_LIGHT, 1)
		}
	}
	// A glowing line down the floor of a hallway, to show which way it goes.
	if p == .Hallway {
		add_box(l, {0, 0.005, 0}, {s.half_w * 2 - 0.4, 0.01, 0.06}, COLOR_GLOW, 1)
	}
	if p == .Broker {
		add_broker(l)
	}
	if p == .Shop {
		add_shop(l)
	}
	l.walk = place_walk(s)
	x, z, yaw := door_arrival(p, 0)
	l.spawn = {x, 0, z}
	l.spawn_yaw = yaw
}
