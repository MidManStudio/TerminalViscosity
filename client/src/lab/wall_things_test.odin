// ============================================================================
// NOTICE: Full documentation, design decisions, and fix history for this file
// live in docs/client.md, section "wall_things_test.odin"
// ============================================================================

package lab

import "core:math"
import "core:testing"

// The lab's stations with the rack and the cabinet taken off their walls, for tests that put them somewhere else.
without_wall_things :: proc() -> Placed {
	p := default_placed()
	for k in ([2]Station_Kind{.Rack, .Cabinet}) {
		for i in 0 ..< p.count {
			if p.items[i].kind == k {
				placed_remove(&p, i)
				break
			}
		}
	}
	return p
}

// The direction from `eye` toward `target`, a unit vector.
ray_to :: proc(eye, target: Vec3) -> Vec3 {
	d := target - eye
	return d / math.sqrt(d.x * d.x + d.y * d.y + d.z * d.z)
}

// Puts a wall thing on wall `w` at the place along it that `wall_fit` gives for `s`, as the crosshair would.
hang :: proc(kind: Station_Kind, w: Wall, s: f32) -> Placement {
	x, z, _ := wall_fit(kind, w, s)
	return {kind, x, z, wall_quarter(kind, w)}
}

@(test)
a_wall_thing_faces_into_the_room_from_every_wall :: proc(t: ^testing.T) {
	// The cabinet is made on the north wall, the rack on the south wall.
	testing.expect_value(t, wall_quarter(.Cabinet, .North), u8(0))
	testing.expect_value(t, wall_quarter(.Cabinet, .Bottle), u8(1))
	testing.expect_value(t, wall_quarter(.Cabinet, .South), u8(2))
	testing.expect_value(t, wall_quarter(.Rack, .South), u8(0))
	testing.expect_value(t, wall_quarter(.Rack, .Bottle), u8(3))
	testing.expect_value(t, wall_quarter(.Rack, .North), u8(2))
	// A thing that faces the way the west wall faces hangs on no wall.
	_, on := wall_of(.Cabinet, -11.9, 0, 3)
	testing.expect(t, !on, "the west wall takes nothing")
	_, on = wall_of(.Rack, -11.9, 0, 1)
	testing.expect(t, !on, "not the rack either")
}

@(test)
a_wall_thing_has_the_footprint_and_the_height_that_the_fixed_one_had :: proc(t: ^testing.T) {
	// The cabinet's floor was the overhead keep-out: the box that is aimed at, seen from above.
	testing.expect(t, placed_rect_close(world_body(CABINET_START), {FIRST_AID_AIM_LOW.x, FIRST_AID_AIM_LOW.z, FIRST_AID_AIM_HIGH.x, FIRST_AID_AIM_HIGH.z}), "the cabinet's footprint is the old overhead area")
	// The rack's floor was the fixture keep-out of the hooks, with a hand's width to spare.
	testing.expect(t, placed_rect_close(world_body(RACK_START), {8.05, 7.28, 9.55, 7.98}), "the rack's footprint is the old keep-out")
	testing.expect(t, placed_close(station_top(.Rack), 1.8) && placed_close(station_top(.Cabinet), 2.2), "the highest part is the top of the box that is aimed at")
	testing.expect(t, placed_close(wall_bottom(.Rack), 1.26) && placed_close(wall_bottom(.Cabinet), 1.5), "and the lowest part the bottom of it")
	testing.expect(t, wall_bottom(.Hot_Plate) == 0 && wall_bottom(.Hood) == 0, "a station on a counter has its lowest part at 0, so every station is in the way of another")
	// Every wall thing reaches above the lowest part of the cabinet, which is what keeps two of them from sharing a place.
	for kind in ([2]Station_Kind{.Rack, .Cabinet}) {
		testing.expectf(t, station_top(kind) > wall_bottom(.Cabinet), "%v reaches above the cabinet's lowest part", kind)
	}
	// Two cabinets do not share a place either.
	p := without_wall_things()
	one := hang(.Cabinet, .North, 3.0)
	placed_add(&p, one)
	testing.expect_value(t, can_place(&p, .Cabinet, one.x, one.z, one.quarter), Place_Problem.Blocked_By_Station)
	// And the rack may not be put where a cabinet hangs.
	rack := hang(.Rack, .North, 3.0)
	testing.expect_value(t, can_place(&p, .Rack, rack.x, rack.z, rack.quarter), Place_Problem.Blocked_By_Station)
}

@(test)
the_start_places_are_on_the_walls_they_were_on :: proc(t: ^testing.T) {
	w, on := wall_of(RACK_START.kind, RACK_START.x, RACK_START.z, RACK_START.quarter)
	testing.expect(t, on && w == .South, "the rack is on the south wall")
	w, on = wall_of(CABINET_START.kind, CABINET_START.x, CABINET_START.z, CABINET_START.quarter)
	testing.expect(t, on && w == .North, "the cabinet is on the north wall")
	// The origins are the middle of the hooks and the middle of the cabinet, which the old constants were written round.
	testing.expect(t, placed_close(RACK_START.x, SLOT_FIRST_X + SLOT_SPACING * f32(LOADOUT_SLOTS - 1) * 0.5), "the rack is made round the middle of its hooks")
	testing.expect(t, placed_close(RACK_START.z, 7.9), "its board is at z 7.9")
	testing.expect(t, placed_close(CABINET_START.x, FIRST_AID_CENTER.x) && placed_close(CABINET_START.z, FIRST_AID_CENTER.z), "the cabinet is made round its middle")
	p := without_wall_things()
	testing.expect_value(t, can_place(&p, .Rack, RACK_START.x, RACK_START.z, 0), Place_Problem.None)
	testing.expect_value(t, can_place(&p, .Cabinet, CABINET_START.x, CABINET_START.z, 0), Place_Problem.None)
}

@(test)
a_wall_thing_hangs_a_fixed_distance_from_its_wall :: proc(t: ^testing.T) {
	testing.expect(t, placed_close(wall_depth(.Rack, .North), -7.9), "the rack on the north wall")
	testing.expect(t, placed_close(wall_depth(.Rack, .South), 7.9), "on the south wall")
	testing.expect(t, placed_close(wall_depth(.Rack, .Bottle), 11.9), "on the bottle wall")
	testing.expect(t, placed_close(wall_depth(.Cabinet, .North), -7.93), "the cabinet on the north wall")
	testing.expect(t, placed_close(wall_depth(.Cabinet, .South), 7.93), "on the south wall")
	testing.expect(t, placed_close(wall_depth(.Cabinet, .Bottle), 11.93), "on the bottle wall")
	// Not that far, and it is on no wall.
	_, on := wall_of(.Cabinet, 0, -7.9, 0)
	testing.expect(t, !on, "3 cm off the place that the wall gives")
	_, on = wall_of(.Cabinet, 0, -7.929, 0)
	testing.expect(t, on, "a millimetre off is on the wall")
}

@(test)
the_strips_are_the_counters_out_to_the_walls :: proc(t: ^testing.T) {
	testing.expect(t, placed_rect_close(wall_strip(.North), {-11.5, -8.0, 11.5, -7.28}), "north")
	testing.expect(t, placed_rect_close(wall_strip(.South), {-11.5, 7.28, 11.5, 8.0}), "south")
	testing.expect(t, placed_rect_close(wall_strip(.Bottle), {11.28, -4.8, 12.0, 4.8}), "bottle")
}

@(test)
a_wall_thing_is_fitted_along_its_wall_and_kept_on_it :: proc(t: ^testing.T) {
	x, z, fits := wall_fit(.Cabinet, .North, 0.02)
	testing.expect(t, fits && placed_close(x, 0.0) && placed_close(z, -7.93), "on the grid, on the north wall")
	x, z, fits = wall_fit(.Cabinet, .North, 3.37)
	testing.expect(t, fits && placed_close(x, 3.35), "rounded to 5 cm")
	// At the ends it is moved in until the whole of it is on the wall: the cabinet is 0.6 wide, the rack 1.5.
	x, _, fits = wall_fit(.Cabinet, .North, 12.0)
	testing.expect(t, fits && placed_close(x, 11.2), "the cabinet at the east end of the north wall")
	x, _, fits = wall_fit(.Rack, .South, -12.0)
	testing.expect(t, fits && placed_close(x, -10.75), "the rack at the west end of the south wall")
	x, _, fits = wall_fit(.Cabinet, .North, -12.0)
	testing.expect(t, fits && placed_close(x, -11.2), "the cabinet at the west end of the north wall")
	x, _, fits = wall_fit(.Rack, .South, 12.0)
	testing.expect(t, fits && placed_close(x, 10.75), "the rack at the east end of the south wall")
	_, z, fits = wall_fit(.Rack, .Bottle, -4.7)
	testing.expect(t, fits && placed_close(z, -4.05), "the rack at the north end of the bottle wall")
	_, z, fits = wall_fit(.Rack, .Bottle, 4.7)
	testing.expect(t, fits && placed_close(z, 4.05), "the rack at the south end of the bottle wall, turned so that it is 1.5 along z")
	x, z, fits = wall_fit(.Rack, .Bottle, 0.0)
	testing.expect(t, fits && placed_close(x, 11.9) && placed_close(z, 0.0), "the middle of the bottle wall")
	_, z, fits = wall_fit(.Rack, .Bottle, 1.37)
	testing.expect(t, fits && placed_close(z, 1.35), "rounded to 5 cm along the bottle wall too")
	// Wherever along a wall the crosshair is, what is fitted is on the wall.
	for kind in ([2]Station_Kind{.Rack, .Cabinet}) {
		for w in Wall {
			for k in 0 ..< 700 {
				s := -12.3 + f32(k) * 0.037
				fx, fz, ok := wall_fit(kind, w, s)
				if !ok {
					testing.expectf(t, false, "%v on %v at %.3f does not fit", kind, w, s)
					return
				}
				if can_place(&Placed{}, kind, fx, fz, wall_quarter(kind, w)) == .Off_Wall {
					testing.expectf(t, false, "%v on %v fitted from %.3f to (%.3f, %.3f) is off the wall", kind, w, s, fx, fz)
					return
				}
			}
		}
	}
}

@(test)
a_wall_thing_hangs_on_each_of_the_three_walls_and_not_off_them :: proc(t: ^testing.T) {
	p := Placed{}
	for kind in ([2]Station_Kind{.Rack, .Cabinet}) {
		for w in Wall {
			pl := hang(kind, w, 0.0)
			testing.expectf(t, can_place(&p, kind, pl.x, pl.z, pl.quarter) == .None, "%v on the %v wall at its middle", kind, w)
		}
		// Not in the middle of the room, not turned the wrong way, not away from the wall.
		testing.expect_value(t, can_place(&p, kind, 0, 0, 0), Place_Problem.Off_Wall)
		pl := hang(kind, .North, 0.0)
		testing.expect_value(t, can_place(&p, kind, pl.x, pl.z, (pl.quarter + 1) % 4), Place_Problem.Off_Wall)
		testing.expect_value(t, can_place(&p, kind, pl.x, pl.z + 0.1, pl.quarter), Place_Problem.Off_Wall)
		// Past the end of the wall.
		testing.expect_value(t, can_place(&p, kind, 11.6, pl.z, pl.quarter), Place_Problem.Off_Wall)
	}
	// The west wall takes none: turned to face east, at the west wall.
	testing.expect_value(t, can_place(&p, .Cabinet, -11.93, 0, 3), Place_Problem.Off_Wall)
	testing.expect_value(t, can_place(&p, .Rack, -11.9, 0, 1), Place_Problem.Off_Wall)
}

@(test)
two_wall_things_are_not_in_the_same_place_on_a_wall :: proc(t: ^testing.T) {
	p := without_wall_things()
	rack := hang(.Rack, .North, 0.0)
	testing.expect(t, placed_add(&p, rack), "the rack hangs on the north wall")
	cab := hang(.Cabinet, .North, 0.0)
	testing.expect_value(t, can_place(&p, .Cabinet, cab.x, cab.z, cab.quarter), Place_Problem.Blocked_By_Station)
	// Side by side they touch, and that is allowed: the rack is 1.5 wide and the cabinet 0.6.
	next := hang(.Cabinet, .North, 1.05)
	testing.expect(t, placed_close(next.x, 1.05), "the cabinet is fitted at 1.05")
	testing.expect_value(t, can_place(&p, .Cabinet, next.x, next.z, next.quarter), Place_Problem.None)
	near := hang(.Cabinet, .North, 1.0)
	testing.expect_value(t, can_place(&p, .Cabinet, near.x, near.z, near.quarter), Place_Problem.Blocked_By_Station)
	// The rack takes the floor of what is under it, however low that is: a hot plate is lower than the rack's lowest part.
	q := without_wall_things()
	placed_add(&q, Placement{.Hot_Plate, -3.5, -7.63, 0})
	over := hang(.Rack, .North, -3.5)
	testing.expect_value(t, can_place(&q, .Rack, over.x, over.z, over.quarter), Place_Problem.Blocked_By_Station)
	cab_over := hang(.Cabinet, .North, -3.5)
	testing.expect_value(t, can_place(&q, .Cabinet, cab_over.x, cab_over.z, cab_over.quarter), Place_Problem.None)
	// On another wall they do not meet.
	south := hang(.Cabinet, .South, 0.0)
	testing.expect_value(t, can_place(&p, .Cabinet, south.x, south.z, south.quarter), Place_Problem.None)
}

@(test)
nothing_hangs_where_the_shelves_are_and_the_rack_not_where_the_vials_are :: proc(t: ^testing.T) {
	p := without_wall_things()
	for kind in ([2]Station_Kind{.Rack, .Cabinet}) {
		under := hang(kind, .South, -6.0)
		testing.expectf(t, can_place(&p, kind, under.x, under.z, under.quarter) == .Blocked_By_Fixture, "%v on the south wall under the shelves", kind)
		past := hang(kind, .South, 0.0)
		testing.expectf(t, can_place(&p, kind, past.x, past.z, past.quarter) == .None, "%v past the end of the shelves", kind)
	}
	// The edges of the shelves' floor, with 5 cm to spare each way: the area reaches 25 cm past the first and the last bracket.
	west_in := hang(.Cabinet, .South, -10.7)
	testing.expect_value(t, can_place(&p, .Cabinet, west_in.x, west_in.z, west_in.quarter), Place_Problem.Blocked_By_Fixture)
	west_out := hang(.Cabinet, .South, -10.8)
	testing.expect_value(t, can_place(&p, .Cabinet, west_out.x, west_out.z, west_out.quarter), Place_Problem.None)
	east_in := hang(.Cabinet, .South, -2.5)
	testing.expect_value(t, can_place(&p, .Cabinet, east_in.x, east_in.z, east_in.quarter), Place_Problem.Blocked_By_Fixture)
	east_out := hang(.Cabinet, .South, -2.4)
	testing.expect_value(t, can_place(&p, .Cabinet, east_out.x, east_out.z, east_out.quarter), Place_Problem.None)
	// The vial racks stand on the north counter at -10.4 and -9.6. The rack would take their floor, the cabinet hangs over it.
	rack := hang(.Rack, .North, -10.0)
	testing.expect_value(t, can_place(&p, .Rack, rack.x, rack.z, rack.quarter), Place_Problem.Blocked_By_Fixture)
	cab := hang(.Cabinet, .North, -10.0)
	testing.expect_value(t, can_place(&p, .Cabinet, cab.x, cab.z, cab.quarter), Place_Problem.None)
}

@(test)
the_rack_takes_the_floor_in_front_of_it_and_the_cabinet_only_what_is_tall :: proc(t: ^testing.T) {
	p := default_placed()
	// While the rack hangs at the start, no station may be where the hooks are: the old fixture, now a station.
	testing.expect_value(t, can_place(&p, .Hot_Plate, 8.8, 7.63, 0), Place_Problem.Blocked_By_Station)
	testing.expect_value(t, can_place(&p, .Hot_Plate, 7.8, 7.63, 0), Place_Problem.Blocked_By_Station) // a hot plate is 0.6 wide: it reaches 5 cm into the rack's floor
	testing.expect_value(t, can_place(&p, .Hot_Plate, 7.75, 7.63, 0), Place_Problem.None) // touching the floor of the rack is not in it
	testing.expect_value(t, can_place(&p, .Hot_Plate, 7.2, 7.63, 0), Place_Problem.None) // clear of it
	// The cabinet: low things may be under it, tall things may not.
	testing.expect_value(t, can_place(&p, .Hot_Plate, -8.2, -7.63, 0), Place_Problem.None)
	testing.expect_value(t, can_place(&p, .Hood, -8.2, -7.63, 0), Place_Problem.Blocked_By_Station)
	// Take both off their walls and the places are free.
	q := without_wall_things()
	testing.expect_value(t, can_place(&q, .Hot_Plate, 8.8, 7.63, 0), Place_Problem.None)
	testing.expect_value(t, can_place(&q, .Hood, -8.2, -7.63, 0), Place_Problem.None)
	// And the cabinet moved to the south wall hangs over what stands there: the filler is tall, the incinerator too.
	over_filler := hang(.Cabinet, .South, 6.0)
	testing.expect_value(t, can_place(&q, .Cabinet, over_filler.x, over_filler.z, over_filler.quarter), Place_Problem.Blocked_By_Station)
	clear := hang(.Cabinet, .South, 0.0)
	testing.expect_value(t, can_place(&q, .Cabinet, clear.x, clear.z, clear.quarter), Place_Problem.None)
	placed_add(&q, clear)
	// Now the cabinet is over x -0.3 to 0.3 on the south wall, and a tall station may not be put under it.
	testing.expect_value(t, can_place(&q, .Filler, 0.0, 7.63, 0), Place_Problem.Blocked_By_Station)
	testing.expect_value(t, can_place(&q, .Hot_Plate, 0.0, 7.63, 0), Place_Problem.None)
}

@(test)
the_rack_has_the_same_floor_on_every_wall :: proc(t: ^testing.T) {
	// The rack's floor is 1.5 wide and 0.7 deep, along the wall and out from it.
	for w in Wall {
		pl := hang(.Rack, w, 0.0)
		b := shift_rect(turn_rect(station_body(.Rack), pl.quarter), pl.x, pl.z)
		switch w {
		case .North:
			testing.expect(t, placed_rect_close(b, {-0.75, -7.98, 0.75, -7.28}), "north")
		case .South:
			testing.expect(t, placed_rect_close(b, {-0.75, 7.28, 0.75, 7.98}), "south")
		case .Bottle:
			testing.expect(t, placed_rect_close(b, {11.28, -0.75, 11.98, 0.75}), "bottle")
		}
	}
}

@(test)
the_crosshair_finds_the_wall_it_is_on :: proc(t: ^testing.T) {
	eye := Vec3{0, 1.6, 0}
	w, d, s, found := wall_aimed(eye, {0, 0, -1})
	testing.expect(t, found && w == .North && placed_close(d, 8.0) && placed_close(s, 0.0), "straight north")
	w, d, s, found = wall_aimed(eye, {0, 0, 1})
	testing.expect(t, found && w == .South && placed_close(d, 8.0) && placed_close(s, 0.0), "straight south")
	w, d, s, found = wall_aimed({0, 1.6, 2}, {1, 0, 0})
	testing.expect(t, found && w == .Bottle && placed_close(d, 12.0) && placed_close(s, 2.0), "toward the bottle wall at z 2")
	// A slanting line meets the north wall first and where the line is at, not where the eye is.
	w, d, s, found = wall_aimed(eye, {0.6, 0, -0.8})
	testing.expect(t, found && w == .North && placed_close(d, 10.0) && placed_close(s, 6.0), "a slanting line")
	// A slanting line toward the bottle wall meets it at its z, which is not the eye's.
	w, d, s, found = wall_aimed({10, 1.6, 0}, {0.98058, 0, -0.19612})
	testing.expect(t, found && w == .Bottle && placed_close(d, 2.0396) && abs(s + 0.4) < 0.001, "a slanting line toward the bottle wall")
	// Away from every wall, too low, too high, or past the end of a wall.
	_, _, _, found = wall_aimed(eye, {-1, 0, 0})
	testing.expect(t, !found, "the west wall takes none")
	_, _, _, found = wall_aimed(eye, {0, -0.3, -1})
	testing.expect(t, !found, "at the counters, 8 m away: the height is under 0.9")
	_, _, _, found = wall_aimed({0, 1.6, 7}, {0, 1, 0.2})
	testing.expect(t, !found, "up at the ceiling of the south wall")
	_, _, _, found = wall_aimed({11.9, 1.6, 0}, {0, 0, -1})
	testing.expect(t, !found, "at the corner, past the end of the north counter")
	// The heights at the edges: 0.9 and 3 m, measured where the line meets the wall.
	_, _, _, found = wall_aimed(eye, ray_to(eye, {0, 0.95, -8}))
	testing.expect(t, found, "95 cm up the wall is on it")
	_, _, _, found = wall_aimed(eye, ray_to(eye, {0, 0.85, -8}))
	testing.expect(t, !found, "85 cm is not")
	_, _, _, found = wall_aimed(eye, ray_to(eye, {0, 2.95, -8}))
	testing.expect(t, found, "2.95 m is on it")
	_, _, _, found = wall_aimed(eye, ray_to(eye, {0, 3.05, -8}))
	testing.expect(t, !found, "3.05 m is not")
	// The ends: a counter overhangs by 4 cm, and the line may be that far past the end of the wall.
	_, _, _, found = wall_aimed({11.52, 1.6, 0}, {0, 0, -1})
	testing.expect(t, found, "2 cm past the end of the north counter is still the wall")
	_, _, _, found = wall_aimed({11.56, 1.6, 0}, {0, 0, -1})
	testing.expect(t, !found, "6 cm is not")
	_, _, _, found = wall_aimed({-11.56, 1.6, 0}, {0, 0, 1})
	testing.expect(t, !found, "nor at the west end of the south wall")
	_, _, _, found = wall_aimed({10, 1.6, 4.82}, {1, 0, 0})
	testing.expect(t, found, "2 cm past the end of the bottle wall")
	_, _, _, found = wall_aimed({10, 1.6, 4.86}, {1, 0, 0})
	testing.expect(t, !found, "6 cm is not")
	_, _, _, found = wall_aimed({10, 1.6, -4.86}, {1, 0, 0})
	testing.expect(t, !found, "nor at the north end of it")
}

@(test)
the_box_that_is_aimed_at_hangs_where_the_thing_does :: proc(t: ^testing.T) {
	low, high := wall_aim_box(CABINET_START)
	testing.expect(t, vec_close(low, FIRST_AID_AIM_LOW) && vec_close(high, FIRST_AID_AIM_HIGH), "the cabinet at the start is the old box")
	low, high = wall_aim_box(RACK_START)
	testing.expect(t, vec_close(low, {8.05, 1.26, 7.31}) && vec_close(high, {9.55, 1.8, 7.96}), "and the rack")
	// A pick up aims at the same box for a wall thing as the crosshair does for a hung one.
	for kind in ([2]Station_Kind{.Rack, .Cabinet}) {
		for w in Wall {
			pl := hang(kind, w, 0.5)
			a, b := station_aim_box(pl)
			c, d := wall_aim_box(pl)
			testing.expectf(t, vec_close(a, c) && vec_close(b, d), "%v on %v is aimed at in its own box", kind, w)
		}
	}
	// The cabinet on the south wall: its front is toward -z.
	cab := hang(.Cabinet, .South, 2.0)
	low, high = wall_aim_box(cab)
	testing.expect(t, vec_close(low, {1.7, 1.5, 7.82}) && vec_close(high, {2.3, 2.2, 7.99}), "the cabinet on the south wall")
	// The rack on the north wall.
	rack := hang(.Rack, .North, 0.0)
	low, high = wall_aim_box(rack)
	testing.expect(t, vec_close(low, {-0.75, 1.26, -7.96}) && vec_close(high, {0.75, 1.8, -7.31}), "the rack on the north wall")
	// The rack on the bottle wall: its depth runs along x.
	rack = hang(.Rack, .Bottle, 1.0)
	low, high = wall_aim_box(rack)
	testing.expect(t, vec_close(low, {11.31, 1.26, 0.25}) && vec_close(high, {11.96, 1.8, 1.75}), "the rack on the bottle wall")
}

@(test)
a_wall_thing_over_the_bottle_wall_covers_the_mounts_it_is_over :: proc(t: ^testing.T) {
	p := without_wall_things()
	for i in 0 ..< DISPENSER_COUNT {
		testing.expectf(t, !mount_covered(&p, i), "mount %d is free", i)
	}
	cab := hang(.Cabinet, .Bottle, 0.0) // 0.6 wide, over z -0.3 to 0.3: mounts 4 and 5 meet at z 0
	placed_add(&p, cab)
	for i in 0 ..< DISPENSER_COUNT {
		testing.expectf(t, mount_covered(&p, i) == (i == 4 || i == 5), "mount %d with the cabinet at z 0", i)
	}
	// A wall thing on another wall covers no mount.
	q := without_wall_things()
	placed_add(&q, hang(.Cabinet, .North, 0.0))
	for i in 0 ..< DISPENSER_COUNT {
		testing.expectf(t, !mount_covered(&q, i), "mount %d with the cabinet on the north wall", i)
	}
	// The rack is 1.5 along the wall: at z 0 it is over mounts 4 and 5 and its edges just touch 3 and 6. A mount that it only
	// touches is not covered.
	r := without_wall_things()
	placed_add(&r, hang(.Rack, .Bottle, 0.0))
	for i in 0 ..< DISPENSER_COUNT {
		testing.expectf(t, mount_covered(&r, i) == (i == 4 || i == 5), "mount %d with the rack at z 0", i)
	}
	// Moved a grid step along, it is over a third mount.
	r2 := without_wall_things()
	placed_add(&r2, hang(.Rack, .Bottle, 0.2))
	testing.expect(t, mount_covered(&r2, 3) == false && mount_covered(&r2, 6), "the rack at z 0.2 is over mount 6")
	testing.expect(t, wall_thing_over_mount(hang(.Rack, .Bottle, 0.0), 4), "one thing and one mount")
	testing.expect(t, !wall_thing_over_mount(hang(.Rack, .North, 0.0), 4), "a thing on the north wall is over no mount")
	testing.expect(t, !wall_thing_over_mount(Placement{.Hot_Plate, 11.63, 0, 0}, 4), "a station is over no mount")
	testing.expect(t, !wall_thing_over_mount(Placement{.Hot_Plate, 12.0, 0, 1}, 4), "not even one that is turned and at the wall")
}

@(test)
the_things_on_the_walls_are_built_where_they_hang :: proc(t: ^testing.T) {
	// The rack and the cabinet at the start are built as they were when they were fixed: 16 boxes and 6.
	one := Placed{}
	placed_add(&one, RACK_START)
	l := new(Layout)
	defer free(l)
	add_placed(l, one)
	testing.expect_value(t, l.box_count, 16)
	board := l.boxes[0]
	testing.expect(t, placed_close(board.center.x, 8.8) && placed_close(board.center.y, 1.55) && placed_close(board.center.z, 7.9), "the board is where it was")
	// On the north wall it is turned half round: the board is on the other side of the room and the arms point south.
	moved := Placed{}
	placed_add(&moved, hang(.Rack, .North, 0.0))
	l2 := new(Layout)
	defer free(l2)
	add_placed(l2, moved)
	testing.expect_value(t, l2.box_count, 16)
	testing.expect(t, placed_close(l2.boxes[0].center.x, 0.0) && placed_close(l2.boxes[0].center.y, 1.55) && placed_close(l2.boxes[0].center.z, -7.9), "the board on the north wall")
	arm := l2.boxes[1]
	testing.expect(t, arm.center.z > -7.9 + 0.2 && arm.center.z < -7.4, "its first arm reaches out from the wall")
	// Every box of a thing hung on any wall is inside the aim box of the thing, which is what the crosshair is tested against.
	for kind in ([2]Station_Kind{.Rack, .Cabinet}) {
		for w in Wall {
			pl := hang(kind, w, 0.0)
			ps := Placed{}
			placed_add(&ps, pl)
			lw := new(Layout)
			defer free(lw)
			add_placed(lw, ps)
			low, high := wall_aim_box(pl)
			for i in 0 ..< lw.box_count {
				c := lw.boxes[i].center
				testing.expectf(t, c.x >= low.x - 0.05 && c.x <= high.x + 0.05 && c.y >= low.y - 0.05 && c.y <= high.y + 0.05 && c.z >= low.z - 0.05 && c.z <= high.z + 0.05, "%v on %v: box %d is out of the aim box", kind, w, i)
			}
		}
	}
}

@(test)
the_hooks_and_their_lights_move_with_the_rack :: proc(t: ^testing.T) {
	for i in 0 ..< LOADOUT_SLOTS {
		testing.expect(t, vec_close(slot_clamp_at(RACK_START, i), slot_clamp(i)), "at the start a hook is where it was")
		testing.expect(t, vec_close(slot_light_at(RACK_START, i), slot_light(i)), "and its light")
	}
	// On the north wall the rack is turned half round: the first hook is at the east end, and the arms point south.
	north := hang(.Rack, .North, 0.0)
	testing.expect(t, vec_close(slot_clamp_at(north, 0), {0.4, 1.52, -7.45}), "the first hook")
	testing.expect(t, vec_close(slot_clamp_at(north, 2), {-0.4, 1.52, -7.45}), "the last hook")
	testing.expect(t, vec_close(slot_light_at(north, 1), {0.0, 1.74, -7.88}), "the light of the middle hook")
	// On the bottle wall it is turned so that the hooks run along z.
	bottle := hang(.Rack, .Bottle, 0.0)
	testing.expect(t, vec_close(slot_clamp_at(bottle, 0), {11.45, 1.52, 0.4}), "the first hook on the bottle wall")
	testing.expect(t, vec_close(slot_clamp_at(bottle, 2), {11.45, 1.52, -0.4}), "the last")
}

@(test)
a_moved_rack_and_cabinet_are_written_and_read_back :: proc(t: ^testing.T) {
	p := without_wall_things()
	placed_add(&p, hang(.Rack, .Bottle, 1.35))
	placed_add(&p, hang(.Cabinet, .South, 2.0))
	text := placed_serialize(&p)
	defer delete(text)
	back, found, _, rejected := placed_deserialize(text)
	testing.expect(t, found, "found")
	testing.expect_value(t, rejected, 0)
	testing.expect_value(t, back, p)
	// A line that puts the rack off every wall is kept aside and not lost.
	_, _, aside, count := placed_deserialize("placedset 1\nplaced 10 0 0 0\n")
	testing.expect_value(t, count, 1)
	testing.expect_value(t, aside[0].kind, Station_Kind.Rack)
}
