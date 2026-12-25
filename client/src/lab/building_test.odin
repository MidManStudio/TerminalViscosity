// ============================================================================
// NOTICE: Full documentation, design decisions, and fix history for this file
// live in docs/client.md, section "building_test.odin"
// ============================================================================

package lab

import "core:math"
import "core:testing"

// Whether a point is inside a box.
box_has :: proc(b: Box, p: Vec3) -> bool {
	h := b.size * 0.5
	return abs(p.x - b.center.x) <= h.x && abs(p.y - b.center.y) <= h.y && abs(p.z - b.center.z) <= h.z
}

// Whether any box of the layout with this color has the point in it.
wall_has :: proc(l: ^Layout, p: Vec3) -> bool {
	for i in 0 ..< l.box_count {
		if l.boxes[i].color == COLOR_WALL && box_has(l.boxes[i], p) {
			return true
		}
	}
	return false
}

@(test)
every_door_leads_to_a_door_that_leads_back :: proc(t: ^testing.T) {
	for p in Place {
		s := place_shape(p)
		testing.expectf(t, s.door_count >= 1 && s.door_count <= MAX_DOORS, "%v has %d doors", p, s.door_count)
		for i in 0 ..< s.door_count {
			d := s.doors[i]
			far := place_shape(d.to)
			testing.expectf(t, d.arrives >= 0 && d.arrives < far.door_count, "%v door %d arrives at a door that is not there", p, i)
			back := far.doors[d.arrives]
			testing.expectf(t, back.to == p && back.arrives == i, "%v door %d: the door it leads to does not lead back", p, i)
			testing.expectf(t, d.to != p, "%v door %d leads to its own place", p, i)
		}
	}
}

@(test)
the_doors_of_the_building_are_where_they_were_put :: proc(t: ^testing.T) {
	lab_s := place_shape(.Lab)
	testing.expect_value(t, lab_s.door_count, 1)
	testing.expect_value(t, lab_s.doors[0], Door{.East, 6.2, .Hallway, 0})
	hall := place_shape(.Hallway)
	testing.expect_value(t, hall.door_count, 4)
	testing.expect_value(t, hall.doors[0], Door{.West, 0, .Lab, 0})
	testing.expect_value(t, hall.doors[1], Door{.North, -8, .Shop, 0})
	testing.expect_value(t, hall.doors[2], Door{.South, 0, .Range, 0})
	testing.expect_value(t, hall.doors[3], Door{.North, 8, .Broker, 0})
	testing.expect(t, hall.half_w == 18 && hall.half_d == 3 && hall.height == 4.2, "the hallway is 36 by 6 metres and 4.2 high")
	for p in ([3]Place{.Shop, .Range, .Broker}) {
		s := place_shape(p)
		testing.expectf(t, s.half_w == 5 && s.half_d == 4 && s.door_count == 1, "%v is a room of 10 by 8 metres with one door", p)
	}
	// A room's door is on the wall that the hallway's door for it faces: out of the north wall and into the south one.
	testing.expect_value(t, place_shape(.Shop).doors[0].side, Side.South)
	testing.expect_value(t, place_shape(.Range).doors[0].side, Side.North)
	testing.expect_value(t, place_shape(.Broker).doors[0].side, Side.South)
}

@(test)
every_door_fits_in_its_wall_and_nothing_crowds_it :: proc(t: ^testing.T) {
	for p in Place {
		s := place_shape(p)
		for i in 0 ..< s.door_count {
			d := s.doors[i]
			room := (d.side == .North || d.side == .South) ? s.half_w : s.half_d
			testing.expectf(t, abs(d.along) + DOOR_WIDTH * 0.5 + 0.3 <= room, "%v door %d is too near a corner", p, i)
			for j in i + 1 ..< s.door_count {
				e := s.doors[j]
				if e.side == d.side {
					testing.expectf(t, abs(e.along - d.along) >= DOOR_WIDTH + 1.0, "%v doors %d and %d are too near each other", p, i, j)
				}
			}
		}
	}
	testing.expect(t, DOOR_HEIGHT < place_shape(.Hallway).height - 0.4, "the lintel and the sign fit in the lowest place")
}

@(test)
a_place_has_a_name_and_a_color_of_its_own :: proc(t: ^testing.T) {
	testing.expect_value(t, PLACE_COUNT, 5)
	for p in Place {
		testing.expectf(t, len(place_name(p)) > 0, "%v has a name", p)
		for q in Place {
			if q != p {
				testing.expectf(t, place_name(p) != place_name(q) && place_color(p) != place_color(q), "%v and %v differ", p, q)
			}
		}
	}
	testing.expect_value(t, place_name(.Range), "firing range")
}

@(test)
a_door_is_in_its_wall_and_faces_into_the_place :: proc(t: ^testing.T) {
	testing.expect_value(t, side_inward(.North), [2]f32{0, 1})
	testing.expect_value(t, side_inward(.East), [2]f32{-1, 0})
	testing.expect_value(t, side_inward(.South), [2]f32{0, -1})
	testing.expect_value(t, side_inward(.West), [2]f32{1, 0})
	lab_s := place_shape(.Lab)
	testing.expect_value(t, door_center(lab_s, lab_s.doors[0]), [2]f32{12, 6.2})
	hall := place_shape(.Hallway)
	testing.expect_value(t, door_center(hall, hall.doors[0]), [2]f32{-18, 0})
	testing.expect_value(t, door_center(hall, hall.doors[1]), [2]f32{-8, -3})
	testing.expect_value(t, door_center(hall, hall.doors[2]), [2]f32{0, 3})
	testing.expect_value(t, door_center(hall, hall.doors[3]), [2]f32{8, -3})
}

@(test)
the_floor_that_goes_through_a_door_is_the_width_of_the_opening_less_a_margin :: proc(t: ^testing.T) {
	lab_s := place_shape(.Lab)
	z := door_zone(lab_s, lab_s.doors[0])
	testing.expect(t, abs(z.min_x - 11.45) < 1e-4 && abs(z.max_x - 12) < 1e-4 && abs(z.min_z - 5.5) < 1e-4 && abs(z.max_z - 6.9) < 1e-4, "the lab's door on the east wall")
	shop := place_shape(.Shop)
	z = door_zone(shop, shop.doors[0])
	testing.expect(t, abs(z.min_x + 0.7) < 1e-4 && abs(z.max_x - 0.7) < 1e-4 && abs(z.min_z - 3.45) < 1e-4 && abs(z.max_z - 4) < 1e-4, "the shop's door on the south wall")
	hall := place_shape(.Hallway)
	z = door_zone(hall, hall.doors[1])
	testing.expect(t, abs(z.min_x + 8.7) < 1e-4 && abs(z.max_x + 7.3) < 1e-4 && abs(z.min_z + 3) < 1e-4 && abs(z.max_z + 2.45) < 1e-4, "a door on the north wall")
	z = door_zone(hall, hall.doors[0])
	testing.expect(t, abs(z.min_x + 18) < 1e-4 && abs(z.max_x + 17.45) < 1e-4 && abs(z.min_z + 0.7) < 1e-4 && abs(z.max_z - 0.7) < 1e-4, "a door on the west wall")
}

@(test)
only_a_player_in_the_floor_of_a_door_goes_through_it :: proc(t: ^testing.T) {
	lab_s := place_shape(.Lab)
	i, hit := door_hit(lab_s, 11.6, 6.2)
	testing.expect(t, hit && i == 0, "at the door")
	_, hit = door_hit(lab_s, 11.3, 6.2)
	testing.expect(t, !hit, "not far enough in")
	_, hit = door_hit(lab_s, 11.6, 5.3)
	testing.expect(t, !hit, "beside the opening, at the south end of it")
	_, hit = door_hit(lab_s, 11.6, 7.0)
	testing.expect(t, !hit, "and at the north end")
	_, hit = door_hit(lab_s, 0, 0)
	testing.expect(t, !hit, "in the middle of the lab")
	hall := place_shape(.Hallway)
	// Walking down the middle of the hallway goes through no door, and each door is found by its own number.
	for k in 0 ..< 70 {
		_, hit = door_hit(hall, -17 + f32(k) * 0.5, 0)
		testing.expectf(t, !hit, "the middle of the hallway at %d", k)
	}
	for k in 0 ..< hall.door_count {
		z := door_zone(hall, hall.doors[k])
		found, ok := door_hit(hall, (z.min_x + z.max_x) * 0.5, (z.min_z + z.max_z) * 0.5)
		testing.expectf(t, ok && found == k, "the middle of the floor of door %d is door %d", k, found)
	}
}

@(test)
a_player_comes_out_of_a_door_in_front_of_it_facing_away_from_its_wall :: proc(t: ^testing.T) {
	x, z, yaw := door_arrival(.Lab, 0)
	testing.expect(t, abs(x - 10.7) < 1e-4 && abs(z - 6.2) < 1e-4 && abs(yaw + math.PI * 0.5) < 1e-4, "the lab: facing west")
	x, z, yaw = door_arrival(.Hallway, 0)
	testing.expect(t, abs(x + 16.7) < 1e-4 && abs(z) < 1e-4 && abs(yaw - math.PI * 0.5) < 1e-4, "the hallway's west end: facing east")
	x, z, yaw = door_arrival(.Hallway, 1)
	testing.expect(t, abs(x + 8) < 1e-4 && abs(z + 1.7) < 1e-4 && abs(abs(yaw) - math.PI) < 1e-4, "the north wall: facing south")
	x, z, yaw = door_arrival(.Hallway, 2)
	testing.expect(t, abs(x) < 1e-4 && abs(z - 1.7) < 1e-4 && abs(yaw) < 1e-4, "the south wall: facing north")
	x, z, yaw = door_arrival(.Shop, 0)
	testing.expect(t, abs(x) < 1e-4 && abs(z - 2.7) < 1e-4 && abs(yaw) < 1e-4, "a room: facing north")
	// A door that is not there puts the player in the middle, facing north, and does not crash.
	x, z, yaw = door_arrival(.Shop, 5)
	testing.expect(t, x == 0 && z == 0 && yaw == 0, "no such door")
	x, z, yaw = door_arrival(.Shop, -1)
	testing.expect(t, x == 0 && z == 0 && yaw == 0, "no door minus one")
}

@(test)
a_player_who_has_come_out_of_a_door_is_not_in_one_and_can_walk_to_each :: proc(t: ^testing.T) {
	for p in Place {
		l := new(Layout)
		defer free(l)
		build_place(l, p)
		s := place_shape(p)
		for i in 0 ..< s.door_count {
			x, z, yaw := door_arrival(p, i)
			testing.expectf(t, !blocked(l, x, z), "%v door %d: the arrival is in something", p, i)
			_, in_zone := door_hit(s, x, z)
			testing.expectf(t, !in_zone, "%v door %d: the arrival is in the floor of a door, and would go straight back", p, i)
			// Walk straight ahead, then turn round and walk back to the door that was come out of.
			player := Player{x = x, z = z, yaw = yaw}
			back := side_inward(s.doors[i].side) * -1
			reached := false
			for _ in 0 ..< 200 {
				player_move(&player, l, back, 1.0 / 60)
				if k, hit := door_hit(s, player.x, player.z); hit && k == i {
					reached = true
					break
				}
			}
			testing.expectf(t, reached, "%v door %d: the way back to it is blocked", p, i)
		}
	}
}

@(test)
the_door_numbers_are_the_ones_the_notes_say :: proc(t: ^testing.T) {
	testing.expect_value(t, DOOR_OPEN_AT, f32(3))
	testing.expect_value(t, DOOR_CLOSE_AT, f32(4))
	testing.expect_value(t, DOOR_SPEED, f32(2))
	testing.expect_value(t, DOOR_WALK_MS, f32(2.4))
	s := place_shape(.Lab)
	d := s.doors[0]
	testing.expect_value(t, door_distance(s, d, 9, 6.2), f32(3))
	testing.expect(t, abs(door_distance(s, d, 9, 10.2) - 5) < 1e-4, "and a 3 4 5 triangle")
}

@(test)
a_door_for_a_player_who_has_just_come_is_open_if_they_are_near_it :: proc(t: ^testing.T) {
	near := door_anim_start(2.8)
	testing.expect(t, near.open == 1 && near.want, "within 3 metres it is open")
	far := door_anim_start(3.2)
	testing.expect(t, far.open == 0 && !far.want, "farther it is shut")
}

@(test)
a_door_takes_half_a_second_to_open_and_to_shut_whatever_the_player_does :: proc(t: ^testing.T) {
	dt := f32(1.0 / 60)
	a: Door_Anim
	for _ in 0 ..< 15 {
		door_anim_step(&a, 2, dt)
	}
	testing.expect(t, abs(a.open - 0.5) < 0.01, "a quarter of a second is half way")
	for _ in 0 ..< 15 {
		door_anim_step(&a, 2, dt)
	}
	testing.expect(t, a.open > 0.99 && a.open <= 1, "half a second is open")
	for _ in 0 ..< 60 {
		door_anim_step(&a, 2, dt)
	}
	testing.expect_value(t, a.open, f32(1))
	for _ in 0 ..< 15 {
		door_anim_step(&a, 5, dt)
	}
	testing.expect(t, abs(a.open - 0.5) < 0.01 && !a.want, "going shut it takes as long")
	for _ in 0 ..< 60 {
		door_anim_step(&a, 5, dt)
	}
	testing.expect_value(t, a.open, f32(0))
	// A player who walks to and fro near the door moves it no differently from one who stands still: only the side of
	// 3 and 4 metres they are on matters.
	still, fro: Door_Anim
	for k in 0 ..< 20 {
		door_anim_step(&still, 2, dt)
		door_anim_step(&fro, k % 2 == 0 ? 1.0 : 2.9, dt)
	}
	testing.expect_value(t, fro.open, still.open)
}

@(test)
a_door_goes_on_the_way_it_was_going_between_three_and_four_metres :: proc(t: ^testing.T) {
	dt := f32(1.0 / 60)
	opening := Door_Anim{0.5, true}
	door_anim_step(&opening, 3.5, dt)
	testing.expect(t, opening.open > 0.5 && opening.want, "a door that was opening goes on opening")
	shutting := Door_Anim{0.5, false}
	door_anim_step(&shutting, 3.5, dt)
	testing.expect(t, shutting.open < 0.5 && !shutting.want, "and one that was shutting goes on shutting")
	// Beyond 4 metres an open door starts to shut, and within 3 a shut one starts to open.
	open := Door_Anim{1, true}
	door_anim_step(&open, 4.5, dt)
	testing.expect(t, open.open < 1 && !open.want)
	shut := Door_Anim{0, false}
	door_anim_step(&shut, 2.5, dt)
	testing.expect(t, shut.open > 0 && shut.want)
	// A step does not overshoot either end.
	big := Door_Anim{0.9, true}
	door_anim_step(&big, 1, 5)
	testing.expect_value(t, big.open, f32(1))
	small := Door_Anim{0.1, false}
	door_anim_step(&small, 9, 5)
	testing.expect_value(t, small.open, f32(0))
}

@(test)
the_ease_starts_and_ends_gently_and_stays_between_nothing_and_all :: proc(t: ^testing.T) {
	testing.expect_value(t, door_ease(0), f32(0))
	testing.expect_value(t, door_ease(1), f32(1))
	testing.expect_value(t, door_ease(0.5), f32(0.5))
	testing.expect(t, abs(door_ease(0.25) - 0.15625) < 1e-5 && abs(door_ease(0.75) - 0.84375) < 1e-5, "slow at the ends")
	testing.expect_value(t, door_ease(-3), f32(0))
	testing.expect_value(t, door_ease(7), f32(1))
	last := f32(0)
	for k in 0 ..= 40 {
		e := door_ease(f32(k) / 40)
		testing.expectf(t, e >= last, "it only rises: step %d", k)
		last = e
	}
}

@(test)
a_player_walks_on_through_a_door_the_way_it_goes_and_comes_to_a_stop_in_the_dark :: proc(t: ^testing.T) {
	hall := place_shape(.Hallway)
	// The west door of the hallway, in the wall at x = -18: through it is toward -x.
	x, z := door_walk_through(hall, hall.doors[0], -17.5, 0, 0.4)
	testing.expect(t, abs(x + 17.9) < 1e-4 && abs(z) < 1e-4, "along the way the door goes")
	// A door on the north wall goes toward -z, and one on the south wall toward +z.
	x, z = door_walk_through(hall, hall.doors[1], -8, -2.5, 0.5)
	testing.expect(t, abs(x + 8) < 1e-4 && abs(z + 3) < 1e-4, "the north door")
	x, z = door_walk_through(hall, hall.doors[2], 0, 2.5, 0.5)
	testing.expect(t, abs(x) < 1e-4 && abs(z - 3) < 1e-4, "the south door")
	lab_s := place_shape(.Lab)
	x, z = door_walk_through(lab_s, lab_s.doors[0], 11.6, 6.2, 0.4)
	testing.expect(t, abs(x - 12) < 1e-4 && abs(z - 6.2) < 1e-4, "the door of the lab, in the east wall")
	// It stops in the middle of the vestibule, 0.5 of wall and half of its 1.2 depth past the plane of the wall.
	x, _ = door_walk_through(hall, hall.doors[0], -18.9, 0, 1)
	testing.expect(t, abs(x + 19.1) < 1e-4, "it stops 1.1 metres through the plane of the wall")
	// And with no step it does not move.
	x, z = door_walk_through(hall, hall.doors[0], -17.5, 0.4, 0)
	testing.expect(t, abs(x + 17.5) < 1e-4 && abs(z - 0.4) < 1e-4, "no step, no move")
}

@(test)
a_player_off_the_line_down_the_doorway_is_drawn_toward_it_as_they_walk_through :: proc(t: ^testing.T) {
	hall := place_shape(.Hallway)
	// West door: 0.5 m to the south of the middle of the doorway, walking 0.5 m: 0.3 m nearer the line.
	_, z := door_walk_through(hall, hall.doors[0], -17.5, 0.5, 0.5)
	testing.expect(t, abs(z - 0.2) < 1e-4, "south of the middle it goes north")
	_, z = door_walk_through(hall, hall.doors[0], -17.5, -0.5, 0.5)
	testing.expect(t, abs(z + 0.2) < 1e-4, "and north of it south")
	// Near the line it comes onto it and does not cross it.
	_, z = door_walk_through(hall, hall.doors[0], -17.5, 0.1, 0.5)
	testing.expect(t, abs(z) < 1e-4, "it does not cross the line")
	// On the north wall the same, with x for z.
	x, _ := door_walk_through(hall, hall.doors[1], -7.5, -2.5, 0.5)
	testing.expect(t, abs(x + 7.8) < 1e-4, "east of the middle it goes west")
}

@(test)
every_place_but_the_labs_furniture_is_built_with_its_walls_and_doorways :: proc(t: ^testing.T) {
	for p in Place {
		l := new(Layout)
		defer free(l)
		build_place(l, p)
		s := place_shape(p)
		testing.expectf(t, l.box_count > 20 && l.box_count < MAX_BOXES / 2, "%v has %d boxes", p, l.box_count)
		testing.expectf(t, l.walk == place_walk(s), "%v: the floor that can be walked on is its own", p)
		if p != .Lab {
			testing.expectf(t, l.collider_count == (p == .Broker || p == .Shop ? 1 : 0), "%v has %d things to walk round", p, l.collider_count)
			x, z, yaw := door_arrival(p, 0)
			testing.expectf(t, l.spawn.x == x && l.spawn.z == z && l.spawn_yaw == yaw, "%v: the player starts at door 0", p)
		}
		// The opening of each door is open to a player, and the wall is shut on each side of it.
		for i in 0 ..< s.door_count {
			d := s.doors[i]
			c := door_center(s, d)
			out := side_inward(d.side) * -1
			perp := [2]f32{-out.y, out.x}
			in_wall := DOOR_WALL_THICK * 0.5
			mid := Vec3{c.x + out.x * in_wall, 1.2, c.y + out.y * in_wall}
			testing.expectf(t, !wall_has(l, mid), "%v door %d: the wall is across the opening", p, i)
			over := Vec3{mid.x, DOOR_HEIGHT + 0.3, mid.z}
			testing.expectf(t, wall_has(l, over), "%v door %d: there is no wall over the opening", p, i)
			for sgn in ([2]f32{-1, 1}) {
				beside := Vec3{mid.x + perp.x * sgn * (DOOR_WIDTH * 0.5 + 0.1), 1.2, mid.z + perp.y * sgn * (DOOR_WIDTH * 0.5 + 0.1)}
				inside := Vec3{mid.x + perp.x * sgn * (DOOR_WIDTH * 0.5 - 0.1), 1.2, mid.z + perp.y * sgn * (DOOR_WIDTH * 0.5 - 0.1)}
				testing.expectf(t, !wall_has(l, inside), "%v door %d: the opening is narrower than the door", p, i)
				testing.expectf(t, wall_has(l, beside), "%v door %d: there is no wall beside the opening", p, i)
			}
			// And a sign over it, in the color of where it goes.
			signed := false
			for k in 0 ..< l.box_count {
				b := l.boxes[k]
				if b.color == place_color(d.to) && b.emissive >= 1 && b.center.y > DOOR_HEIGHT + 0.2 && abs(b.center.x - c.x) < 0.1 + abs(side_inward(d.side).x) * 0.1 && abs(b.center.z - c.y) < 0.1 + abs(side_inward(d.side).y) * 0.1 {
					signed = true
				}
			}
			testing.expectf(t, signed, "%v door %d has no sign over it", p, i)
		}
	}
}

@(test)
the_walls_of_a_place_are_where_the_player_stops :: proc(t: ^testing.T) {
	hall := new(Layout)
	defer free(hall)
	build_place(hall, .Hallway)
	testing.expect(t, !blocked(hall, 0, 0), "the middle of the hallway")
	testing.expect(t, !blocked(hall, -17.6, 0), "at the west end, 30 cm from the wall")
	testing.expect(t, blocked(hall, -17.8, 0), "past that")
	testing.expect(t, !blocked(hall, 0, 2.65), "near the south wall of the hallway")
	testing.expect(t, blocked(hall, 0, 2.75), "and past it")
	testing.expect(t, !blocked(hall, 0, -2.65), "near the north wall")
	testing.expect(t, blocked(hall, 0, -2.75), "and past it")
	testing.expect(t, blocked(hall, 18.2, 0), "past the east end")
	// A layout that says nothing is the lab's room, as the layouts of the lab tests are.
	empty := Layout{}
	testing.expect(t, !blocked(&empty, 11.6, 0), "the lab at its east wall")
	testing.expect(t, blocked(&empty, 11.8, 0), "past it")
	testing.expect(t, blocked(&empty, 0, 7.8), "and the south wall")
	testing.expect(t, blocked(&empty, 0, -7.8), "and the north wall")
	testing.expect(t, blocked(&empty, -11.8, 0), "and the west wall")
	testing.expect_value(t, walk_bounds(&empty), Rect{-12, -8, 12, 8})
}

@(test)
the_lab_is_the_same_room_with_a_door_in_its_east_wall :: proc(t: ^testing.T) {
	l := new(Layout)
	defer free(l)
	build(l)
	// Its spawn and its counters are as they were, and its walkable floor is its room.
	testing.expect_value(t, l.spawn, Vec3{0, 0, 4.5})
	testing.expect_value(t, l.collider_count, COUNTER_COUNT)
	testing.expect_value(t, l.walk, place_walk(place_shape(.Lab)))
	// The door is where the counters leave a way: a player can stand in the floor of it.
	s := place_shape(.Lab)
	zone := door_zone(s, s.doors[0])
	mid_z := (zone.min_z + zone.max_z) * 0.5
	// The floor of the door reaches to the wall and a player's middle stops 30 cm short of it: 11.7, inside the floor.
	testing.expect(t, !blocked(l, zone.max_x - PLAYER_RADIUS, mid_z), "a player's furthest reach is free")
	testing.expect(t, zone.max_x - PLAYER_RADIUS > zone.min_x, "and is in the floor of the door")
	testing.expect(t, !blocked(l, zone.min_x + 0.05, zone.min_z + 0.05), "so is its south corner")
	testing.expect(t, !blocked(l, zone.min_x + 0.05, zone.max_z - 0.05), "and its north one, between the counter and the wall")
	// The east wall is in two pieces and a lintel, where it was one box.
	pieces := 0
	for i in 0 ..< l.box_count {
		b := l.boxes[i]
		if b.color == COLOR_WALL && abs(b.center.x - (ROOM_W * 0.5 + DOOR_WALL_THICK * 0.5)) < 1e-4 {
			pieces += 1
		}
	}
	testing.expect_value(t, pieces, 3)
}

@(test)
the_doors_of_a_wall_make_openings_whatever_order_they_are_listed_in :: proc(t: ^testing.T) {
	// Two doors on the north wall, the one at x 8 listed before the one at x -8, and a third at x 0.
	shape := Shape {
		half_w     = 18,
		half_d     = 1.5,
		height     = 3.0,
		doors      = {0 = {.North, 8, .Shop, 0}, 1 = {.North, -8, .Range, 0}, 2 = {.North, 0, .Broker, 0}},
		door_count = 3,
	}
	l := new(Layout)
	defer free(l)
	add_wall(l, shape, .North, COLOR_WALL)
	plane := -shape.half_d - DOOR_WALL_THICK * 0.5
	for x in ([3]f32{-8, 0, 8}) {
		testing.expectf(t, !wall_has(l, {x, 1.2, plane}), "the wall is open at x %v", x)
		testing.expectf(t, wall_has(l, {x, DOOR_HEIGHT + 0.3, plane}), "and closed over it at x %v", x)
	}
	for x in ([6]f32{-12, -4, -2, 2, 4, 12}) {
		testing.expectf(t, wall_has(l, {x, 1.2, plane}), "the wall is there between the doors at x %v", x)
	}
	// And at both ends, over the corners.
	testing.expect(t, wall_has(l, {-shape.half_w - 0.2, 1.2, plane}) && wall_has(l, {shape.half_w + 0.2, 1.2, plane}), "to the outside of the east and west walls")
	// Pieces do not overlap: a point in the middle of the wall is in one box of the wall, and the openings in none.
	count := 0
	for i in 0 ..< l.box_count {
		if box_has(l.boxes[i], {-4, 1.2, plane}) {
			count += 1
		}
	}
	testing.expect_value(t, count, 1)
}

@(test)
the_back_of_every_vestibule_is_lit_dimly_in_the_color_of_the_place_it_goes_to :: proc(t: ^testing.T) {
	l := new(Layout)
	defer free(l)
	build_place(l, .Hallway)
	hall := place_shape(.Hallway)
	for i in 0 ..< hall.door_count {
		glow := place_color(hall.doors[i].to)
		want := [4]u8{glow.r / 4, glow.g / 4, glow.b / 4, 255}
		found := 0
		for k in 0 ..< l.box_count {
			if l.boxes[k].color == want && l.boxes[k].emissive == 0.5 {
				found += 1
			}
		}
		testing.expectf(t, found == 1, "door %d: %d boxes lit in %v", i, found, want)
	}
}

@(test)
the_broker_room_has_a_counter_that_blocks_and_a_board_on_the_north_wall_and_the_way_in_is_clear :: proc(t: ^testing.T) {
	l: Layout
	build_place(&l, .Broker)
	shape := place_shape(.Broker)
	testing.expect_value(t, l.collider_count, 1)
	testing.expect_value(t, l.colliders[0], BROKER_COUNTER)
	// The player comes in at the south door and is not inside the counter, nor is the straight way north from there.
	x, z, _ := door_arrival(.Broker, 0)
	inside :: proc(r: Rect, x, z: f32) -> bool {
		return x > r.min_x && x < r.max_x && z > r.min_z && z < r.max_z
	}
	testing.expect(t, !inside(BROKER_COUNTER, x, z), "the arrival is clear of the counter")
	testing.expect(t, !inside(BROKER_COUNTER, 0, 0), "and the middle of the room")
	testing.expect(t, BROKER_COUNTER.min_x > 0.5, "the way north from the door is open")
	testing.expect(t, BROKER_COUNTER.min_x > -shape.half_w && BROKER_COUNTER.max_x < shape.half_w, "inside the room, sideways")
	testing.expect(t, BROKER_COUNTER.min_z > -shape.half_d && BROKER_COUNTER.max_z < shape.half_d, "inside the room, northward")
	lo, hi := broker_counter_box()
	testing.expect_value(t, lo, [3]f32{0.8, 0, -3.6})
	testing.expect_value(t, hi, [3]f32{3.8, COUNTER_HEIGHT, -2.7})
	// The board is a panel on the north wall, to the left of the way in, above the head of a short player's reach and
	// below the ceiling.
	blo, bhi := broker_board_box()
	testing.expect(t, abs(blo.x - -3.7) < 1e-4 && abs(bhi.x - -1.3) < 1e-4, "2.4 wide, centred on -2.5")
	testing.expect(t, abs(blo.y - 1.1) < 1e-4 && abs(bhi.y - 2.3) < 1e-4, "1.2 high, from 1.1 to 2.3")
	testing.expect(t, bhi.z <= -shape.half_d + 0.12 && blo.z >= -shape.half_d, "on the north wall")
	testing.expect(t, bhi.y < shape.height, "below the ceiling")
	testing.expect(t, bhi.x < BROKER_COUNTER.min_x, "the board is beside the counter and not behind it")
	// The other rooms have none of it, and the broker's has six more boxes than a room of the same size: the counter's
	// three, the plate on it, the board and the edge of the board.
	other: Layout
	build_place(&other, .Range)
	testing.expect_value(t, other.collider_count, 0)
	testing.expect_value(t, l.box_count, other.box_count + 6)
}
