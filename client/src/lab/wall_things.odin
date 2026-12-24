// ============================================================================
// NOTICE: Full documentation, design decisions, and fix history for this file
// live in docs/client.md, section "wall_things.odin"
// ============================================================================

package lab

// The things that hang on a wall and not on a counter: the loadout rack and the first aid cabinet. They are stations
// like the others, in `Placed`, and are picked up, carried as a copy and put down again, but a wall thing is put on
// a wall, at any place along it on the 5 cm grid where there is room, and it hangs one way: it is not turned by the
// player, the wall decides how it faces. There are three walls that take them, the north wall, the south wall and the
// bottle wall. A wall thing is made facing one way, and a placement turns it so that it faces into the room.

Wall :: enum u8 {
	North,
	Bottle,
	South,
}

WALL_COUNT :: 3

WALL_AIM_LOW :: f32(0.9) // how low on a wall the crosshair may be and still mean the wall
WALL_AIM_HIGH :: f32(3.0) // and how high
WALL_DEPTH_EPS :: f32(0.002) // how far from the place that the wall gives a thing may be, in metres, and still hang on the wall

// Whether a station of this kind hangs on a wall.
station_on_wall :: proc(kind: Station_Kind) -> bool {
	return kind == .Rack || kind == .Cabinet
}

// Whether a wall thing takes up the floor of the counter in front of it, so that no station may stand there. The rack
// does, because the balloons hang over the counter on arms. The cabinet hangs over it and takes up only the room over
// the counter from `wall_bottom` up.
wall_blocks_floor :: proc(kind: Station_Kind) -> bool {
	return kind == .Rack
}

// How high the lowest part of a wall thing is over the floor.
wall_bottom :: proc(kind: Station_Kind) -> f32 {
	low, _ := wall_local_box(kind)
	return low.y
}

// How far the origin of a wall thing is from the wall, which is where the thing is made at.
wall_offset :: proc(kind: Station_Kind) -> f32 {
	switch kind {
	case .Rack:
		return 0.10
	case .Cabinet:
		return 0.07
	case .None, .Hot_Plate, .Ice_Bath, .Scale, .Incinerator, .Hood, .Filler, .Oven, .Sink, .Paint, .Still:
	}
	return 0
}

// The box that the crosshair is tested against for a wall thing, as the thing is made. The rack is the board, the
// arms and the hooks, and the cabinet is the cabinet.
wall_local_box :: proc(kind: Station_Kind) -> (low, high: Vec3) {
	switch kind {
	case .Rack:
		return {8.05, 1.26, 7.31}, {9.55, 1.8, 7.96}
	case .Cabinet:
		return FIRST_AID_AIM_LOW, FIRST_AID_AIM_HIGH
	case .None, .Hot_Plate, .Ice_Bath, .Scale, .Incinerator, .Hood, .Filler, .Oven, .Sink, .Paint, .Still:
	}
	return {}, {}
}

// The way a wall faces into the room, as quarter turns from facing +z, which is the way the north wall faces.
wall_facing :: proc(w: Wall) -> u8 {
	switch w {
	case .North:
		return 0
	case .Bottle:
		return 1
	case .South:
		return 2
	}
	return 0
}

// The way a wall thing faces as it is made, in the same quarter turns. The cabinet is made on the north wall and the
// rack on the south wall.
kind_facing :: proc(kind: Station_Kind) -> u8 {
	return kind == .Rack ? 2 : 0
}

// How many quarter turns a thing of this kind has when it hangs on wall `w`.
wall_quarter :: proc(kind: Station_Kind, w: Wall) -> u8 {
	return (wall_facing(w) + 4 - kind_facing(kind)) % 4
}

// The floor that a wall thing's footprint has to be inside, along a wall: the length of the counter there, from the
// wall to the front edge of the counter.
wall_strip :: proc(w: Wall) -> Rect {
	a := counter_areas()
	switch w {
	case .North:
		n := a[COUNTER_NORTH]
		return {n.min_x, -ROOM_D * 0.5, n.max_x, n.max_z}
	case .South:
		s := a[COUNTER_SOUTH]
		return {s.min_x, s.min_z, s.max_x, ROOM_D * 0.5}
	case .Bottle:
		b := a[COUNTER_BOTTLE_WALL]
		return {b.min_x, b.min_z, ROOM_W * 0.5, b.max_z}
	}
	return {}
}

// The coordinate of the middle of a wall thing across the wall: z on the north and south walls, x on the bottle wall.
wall_depth :: proc(kind: Station_Kind, w: Wall) -> f32 {
	off := wall_offset(kind)
	switch w {
	case .North:
		return -ROOM_D * 0.5 + off
	case .South:
		return ROOM_D * 0.5 - off
	case .Bottle:
		return ROOM_W * 0.5 - off
	}
	return 0
}

// The wall that a thing of this kind, turned `quarter` quarters, with its middle at (x, z), hangs on, and whether it
// hangs on one at all: it has to face one of the three walls' way, and be where that wall puts it across the wall.
wall_of :: proc(kind: Station_Kind, x, z: f32, quarter: u8) -> (w: Wall, on_wall: bool) {
	switch (quarter + kind_facing(kind)) % 4 {
	case 0:
		w = .North
	case 1:
		w = .Bottle
	case 2:
		w = .South
	case:
		return .North, false // the west wall takes none
	}
	across := w == .Bottle ? x : z
	return w, abs(across - wall_depth(kind, w)) <= WALL_DEPTH_EPS
}

// Where the middle of a wall thing goes when the crosshair is at `s` along wall `w`: the point rounded to the grid and
// moved in just far enough that the whole thing is on the wall. `fits` is false when the thing is longer than the wall.
wall_fit :: proc(kind: Station_Kind, w: Wall, s: f32) -> (x, z: f32, fits: bool) {
	body := turn_rect(station_body(kind), wall_quarter(kind, w))
	strip := wall_strip(w)
	d := wall_depth(kind, w)
	if w == .Bottle {
		z, fits = fit_axis(strip.min_z - body.min_z, strip.max_z - body.max_z, snap_place(s))
		return d, z, fits
	}
	x, fits = fit_axis(strip.min_x - body.min_x, strip.max_x - body.max_x, snap_place(s))
	return x, d, fits
}

// The wall that the line from `eye` along `dir` meets first, how far along the line that is, where along the wall (x on
// the north and south walls, z on the bottle wall), and whether it meets one: it has to be between the heights
// `WALL_AIM_LOW` and `WALL_AIM_HIGH` and not past the ends of the wall by more than a counter overhangs.
wall_aimed :: proc(eye, dir: Vec3) -> (w: Wall, t, s: f32, found: bool) {
	t = 1e9
	for cand in Wall {
		tc := f32(-1)
		plane: f32
		switch cand {
		case .North:
			plane = -ROOM_D * 0.5
			if dir.z < -1e-4 {
				tc = (plane - eye.z) / dir.z
			}
		case .South:
			plane = ROOM_D * 0.5
			if dir.z > 1e-4 {
				tc = (plane - eye.z) / dir.z
			}
		case .Bottle:
			plane = ROOM_W * 0.5
			if dir.x > 1e-4 {
				tc = (plane - eye.x) / dir.x
			}
		}
		if tc <= 0 || tc >= t {
			continue
		}
		y := eye.y + dir.y * tc
		if y < WALL_AIM_LOW || y > WALL_AIM_HIGH {
			continue
		}
		along := cand == .Bottle ? eye.z + dir.z * tc : eye.x + dir.x * tc
		strip := wall_strip(cand)
		lo, hi := strip.min_x, strip.max_x
		if cand == .Bottle {
			lo, hi = strip.min_z, strip.max_z
		}
		if along < lo - COUNTER_REACH_PAST || along > hi + COUNTER_REACH_PAST {
			continue
		}
		w, t, s, found = cand, tc, along, true
	}
	return
}

// The box that the crosshair is tested against for the wall thing at `pl`: the box it is made with, turned and moved to
// where the thing hangs.
wall_aim_box :: proc(pl: Placement) -> (low, high: Vec3) {
	l, h := wall_local_box(pl.kind)
	a, b := station_point(pl, l), station_point(pl, h)
	return {min(a.x, b.x), l.y, min(a.z, b.z)}, {max(a.x, b.x), h.y, max(a.z, b.z)}
}

// Whether the wall thing at `pl` is over mount `mount` of the bottle wall, so that a dispenser cannot hang there, and
// the thing cannot hang where a dispenser does. A mount is a column of the board half a spacing to either side of its
// nozzle, and the thing is over it if its footprint is over any of that column.
wall_thing_over_mount :: proc(pl: Placement, mount: int) -> bool {
	if !station_on_wall(pl.kind) {
		return false
	}
	if w, on_wall := wall_of(pl.kind, pl.x, pl.z, pl.quarter); !on_wall || w != .Bottle {
		return false
	}
	z := dispenser_nozzle(mount).z
	b := world_body(pl)
	return b.max_z > z - MOUNT_HALF_WIDTH + PLACE_EPS && b.min_z < z + MOUNT_HALF_WIDTH - PLACE_EPS
}

// Whether any wall thing that hangs is over mount `mount` of the bottle wall.
mount_covered :: proc(p: ^Placed, mount: int) -> bool {
	for i in 0 ..< p.count {
		if wall_thing_over_mount(p.items[i], mount) {
			return true
		}
	}
	return false
}

// The shelves of the south wall as a floor area, with a hand's width to spare. Nothing may hang where they are.
shelves_area :: proc() -> Rect {
	return {SHELF_X0 - 0.25, SHELF_Z - SHELF_DEPTH * 0.5, SHELF_X1 + 0.25, SHELF_Z + SHELF_DEPTH * 0.5 + 0.1}
}

// Why a wall thing cannot hang where it is, or none: it is not on a wall or not wholly on one, it is in the way of a
// fixture, of another wall thing, or of a station that it would hang over or take the floor from. The vial racks are fixtures
// to a cabinet too, which hangs too high to meet them. The dispensers of the
// bottle wall are for the carrying code to say, because only it has the wall's mounts.
wall_place_problem :: proc(p: ^Placed, kind: Station_Kind, x, z: f32, quarter: u8) -> Place_Problem {
	w, on_wall := wall_of(kind, x, z, quarter)
	if !on_wall {
		return .Off_Wall
	}
	body := shift_rect(turn_rect(station_body(kind), quarter), x, z)
	if !rect_inside(wall_strip(w), body) {
		return .Off_Wall
	}
	if rects_intersect(shelves_area(), body) {
		return .Blocked_By_Fixture
	}
	for keep in fixture_keepouts() {
		if rects_intersect(keep, body) {
			return .Blocked_By_Fixture
		}
	}
	// Another station is in the way if the rack would take its floor, or if it reaches up to where the thing hangs. A wall
	// thing reaches above the lowest part of any other, so two of them never share a place on a wall.
	for i in 0 ..< p.count {
		other := p.items[i]
		if rects_intersect(world_body(other), body) && (wall_blocks_floor(kind) || station_top(other.kind) > wall_bottom(kind)) {
			return .Blocked_By_Station
		}
	}
	return .None
}
