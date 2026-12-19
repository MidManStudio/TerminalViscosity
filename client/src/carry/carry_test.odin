// ============================================================================
// NOTICE: Full documentation, design decisions, and fix history for this file
// live in docs/client.md, section "carry_test.odin"
// ============================================================================

package carry

import "../chem"
import "../chemistry"
import "../lab"
import "core:math"
import "core:testing"

length :: proc(a: Vec3) -> f32 {
	return math.sqrt(dot(a, a))
}

// A layout, a player at the south edge of the island looking at its top, and
// an empty list of props.
make_scene :: proc() -> (l: ^lab.Layout, p: ^lab.Player, props: ^Props) {
	l = new(lab.Layout)
	p = new(lab.Player)
	props = new(Props)
	lab.build(l)
	lab.player_init(p, l)
	p.x, p.z = 0, 1.2
	props_init(props)
	return
}

free_scene :: proc(l: ^lab.Layout, p: ^lab.Player, props: ^Props) {
	free(l)
	free(p)
	free(props)
}

// Points the view at a spot in the world.
look_at :: proc(p: ^lab.Player, target: Vec3) {
	d := target - Vec3{p.x, lab.EYE_HEIGHT, p.z}
	p.yaw = math.atan2(d.x, -d.z)
	p.pitch = math.atan2(d.y, math.sqrt(d.x * d.x + d.z * d.z))
}

// Bands in the glass of each kind: up the outside, over the rim, down the inside.
glass_bands :: proc(k: Kind) -> int {
	switch k {
	case .Beaker, .Vial:
		return 5
	case .Flask:
		return 7
	case .Bottle:
		return 9
	}
	return 0
}

// Bands in the liquid solid of each kind.
liquid_bands :: proc(k: Kind) -> int {
	switch k {
	case .Beaker, .Vial:
		return 3
	case .Flask:
		return 4
	case .Bottle:
		return 5
	}
	return 0
}

vertices_for :: proc(bands: int) -> int {
	return bands * 2 * (SHAPE_SEGMENTS + 1)
}

check_shape :: proc(t: ^testing.T, s: ^Shape, name: string) {
	testing.expectf(t, s.vert_count > 0 && s.vert_count < MAX_SHAPE_VERTS, "%v: %v vertices", name, s.vert_count)
	testing.expectf(t, s.index_count > 0 && s.index_count < MAX_SHAPE_INDICES && s.index_count % 3 == 0, "%v: %v indices", name, s.index_count)
	for i in 0 ..< s.vert_count {
		n := length(s.normals[i])
		testing.expectf(t, abs(n - 1) < 1e-4, "%v: normal %v has length %v", name, i, n)
	}
	for i := 0; i < s.index_count; i += 3 {
		a, b, c := int(s.indices[i]), int(s.indices[i + 1]), int(s.indices[i + 2])
		testing.expectf(t, a < s.vert_count && b < s.vert_count && c < s.vert_count, "%v: index out of range", name)
		facing := cross(s.positions[b] - s.positions[a], s.positions[c] - s.positions[a])
		if length(facing) < 1e-9 {
			continue // a sliver where a band touches the axis
		}
		average := s.normals[a] + s.normals[b] + s.normals[c]
		testing.expectf(t, dot(facing, average) > 0, "%v: triangle %v faces inward", name, i / 3)
	}
}

@(test)
every_shape_faces_outward_and_fits :: proc(t: ^testing.T) {
	s := new(Shape)
	defer free(s)
	for k in Kind {
		vessel_shape(s, k)
		check_shape(t, s, "glass")
		testing.expect_value(t, s.vert_count, vertices_for(glass_bands(k)))
		liquid_shape(s, k)
		check_shape(t, s, "liquid")
		testing.expect_value(t, s.vert_count, vertices_for(liquid_bands(k)))
		has_cap := cap_shape(s, k)
		testing.expect_value(t, has_cap, k == .Bottle)
		if has_cap {
			check_shape(t, s, "cap")
			testing.expect_value(t, s.vert_count, vertices_for(3))
		}
	}
	box_build(s, {255, 255, 255, 255})
	check_shape(t, s, "box")
	testing.expect_value(t, s.vert_count, 24)
	testing.expect_value(t, s.index_count, 36)
}

@(test)
vessels_stay_inside_their_footprint :: proc(t: ^testing.T) {
	s := new(Shape)
	defer free(s)
	for k in Kind {
		d := kind_dims(k)
		for part in 0 ..< 3 {
			switch part {
			case 0:
				vessel_shape(s, k)
			case 1:
				liquid_shape(s, k)
			case:
				if !cap_shape(s, k) {
					continue
				}
			}
			for i in 0 ..< s.vert_count {
				p := s.positions[i]
				reach := math.sqrt(p.x * p.x + p.z * p.z)
				testing.expectf(t, reach <= d.radius + 1e-4 && p.y >= -1e-4 && p.y <= d.height + 1e-4, "%v part %v vertex %v is outside its size", k, part, i)
			}
		}
	}
}

@(test)
the_view_is_a_right_handed_set :: proc(t: ^testing.T) {
	p := new(lab.Player)
	defer free(p)
	for yaw := f32(-3); yaw < 3.2; yaw += 0.7 {
		for pitch := f32(-1.2); pitch <= 1.2; pitch += 0.4 {
			p.yaw, p.pitch = yaw, pitch
			v := view_of(p)
			forward := lab.player_forward(p)
			testing.expect(t, length(v.right - cross(v.up, v.back)) < 1e-4)
			testing.expect(t, length(v.back + forward) < 1e-4)
			testing.expect(t, abs(length(v.up) - 1) < 1e-4 && abs(length(v.right) - 1) < 1e-4)
			testing.expect(t, abs(dot(v.right, v.up)) < 1e-4 && abs(dot(v.up, v.back)) < 1e-4)
		}
	}
}

@(test)
the_defaults_stand_on_the_island :: proc(t: ^testing.T) {
	l, p, props := make_scene()
	defer free_scene(l, p, props)
	props_place_defaults(props, l)
	// The vessels on the island, and the vials in the racks, which are counted apart (see the rack tests).
	testing.expect_value(t, props.count, 23 + 24)
	empty := 0
	for i in 0 ..< props.count {
		pr := props.items[i]
		if pr.kind == .Vial {
			continue
		}
		testing.expect_value(t, pr.pos.y, lab.COUNTER_HEIGHT)
		testing.expectf(t, abs(pr.pos.x) < 5 && abs(pr.pos.z) < 0.7, "a vessel is off the island at %v", pr.pos)
		testing.expect(t, ml_of(&pr.mix) >= 0 && ml_of(&pr.mix) <= capacity_ml(pr.kind))
		testing.expect_value(t, main_of(&pr.mix) == 0, ml_of(&pr.mix) == 0)
		if main_of(&pr.mix) == 0 {
			empty += 1
		}
	}
	testing.expect_value(t, empty, 19)
	// One vessel of each of the chemicals the lab starts with, so every mix of them can be tried.
	for stock in 1 ..= STOCK_COUNT {
		found := 0
		for i in 0 ..< props.count {
			if main_of(&props.items[i].mix) == u16(stock) {
				found += 1
			}
		}
		testing.expectf(t, found == 1, "%v appears %v times", chem.compound_name(u16(stock)), found)
	}
}

@(test)
no_two_vessels_on_the_island_overlap :: proc(t: ^testing.T) {
	l, p, props := make_scene()
	defer free_scene(l, p, props)
	props_place_defaults(props, l)
	for i in 0 ..< props.count {
		for j in i + 1 ..< props.count {
			a, b := props.items[i], props.items[j]
			reach := kind_dims(a.kind).radius + kind_dims(b.kind).radius
			dx, dz := a.pos.x - b.pos.x, a.pos.z - b.pos.z
			testing.expectf(t, dx * dx + dz * dz > reach * reach, "vessels %v and %v overlap", i, j)
		}
	}
}

@(test)
a_vessel_cannot_hold_more_than_its_capacity :: proc(t: ^testing.T) {
	l, p, props := make_scene()
	defer free_scene(l, p, props)
	props_add(props, l, .Flask, 0, 0.35, u16(chemistry.Id.Water), 1e6)
	props_add(props, l, .Beaker, 1, 0.35, 0, 500) // no compound, so nothing in it
	testing.expect_value(t, ml_of(&props.items[0].mix), capacity_ml(.Flask))
	testing.expect_value(t, ml_of(&props.items[1].mix), 0)
}

@(test)
capacities_come_from_the_shape :: proc(t: ^testing.T) {
	for k in Kind {
		c := capacity_ml(k)
		if k == .Vial {
			testing.expectf(t, c > 25 && c < 40, "a vial holds %v ml", c)
		} else {
			testing.expectf(t, c > 400 && c < 1000, "%v holds %v ml", k, c)
		}
	}
	// A beaker is a plain cylinder inside, so it can be worked out by hand.
	d := kind_dims(.Beaker)
	inner := d.radius - VESSEL_WALL
	by_hand := math.PI * inner * inner * (d.height - VESSEL_WALL) * 1e6
	testing.expect(t, abs(capacity_ml(.Beaker) - by_hand) < 1)
}

@(test)
the_fill_height_matches_the_volume :: proc(t: ^testing.T) {
	for k in Kind {
		previous := f32(0)
		for ml := f32(0); ml <= capacity_ml(k); ml += 25 {
			h := fill_height(k, ml)
			testing.expectf(t, h >= previous, "%v: the level dropped at %v ml", k, ml)
			previous = h
			if ml > 0 {
				testing.expectf(t, abs(interior_volume(k, h) - ml) < 0.5, "%v: %v ml gave a level holding %v", k, ml, interior_volume(k, h))
			}
		}
		testing.expect_value(t, fill_height(k, 1e6), brim_height(k))
		testing.expect_value(t, fill_height(k, 0), VESSEL_WALL)
	}
}

@(test)
see_through_things_are_ordered_far_to_near :: proc(t: ^testing.T) {
	l, p, props := make_scene()
	defer free_scene(l, p, props)
	props_place_defaults(props, l)
	eye := Vec3{0.4, 1.7, 2.0}
	order: [MAX_PROPS]int
	n := far_to_near(props, eye, &order)
	testing.expect_value(t, n, props.count)
	for i in 1 ..< n {
		a := props.items[order[i - 1]].pos - eye
		b := props.items[order[i]].pos - eye
		testing.expect(t, dot(a, a) >= dot(b, b))
	}
}

@(test)
the_view_rises_with_a_jump :: proc(t: ^testing.T) {
	p := new(lab.Player)
	defer free(p)
	p.jump = 0.3
	testing.expect_value(t, view_of(p).eye.y, lab.EYE_HEIGHT + 0.3)
}

@(test)
the_crosshair_picks_a_prop_it_points_at :: proc(t: ^testing.T) {
	l, p, props := make_scene()
	defer free_scene(l, p, props)
	props_add(props, l, .Beaker, 0, 0.35)
	d := kind_dims(.Beaker)

	look_at(p, {0, lab.COUNTER_HEIGHT + d.height * 0.5, 0.35})
	update(props, l, p, 1.0 / 60)
	testing.expect_value(t, props.aimed, 0)
	testing.expect_value(t, state_of(props), State.Reaching)

	p.pitch = 0 // straight ahead, over the top of it
	update(props, l, p, 1.0 / 60)
	testing.expect_value(t, props.aimed, -1)
	testing.expect_value(t, state_of(props), State.Idle)

	p.x, p.z = 0, 3.2 // too far away
	look_at(p, {0, lab.COUNTER_HEIGHT + d.height * 0.5, 0.35})
	update(props, l, p, 1.0 / 60)
	testing.expect_value(t, props.aimed, -1)
}

@(test)
a_counter_hides_what_is_behind_it :: proc(t: ^testing.T) {
	l, p, props := make_scene()
	defer free_scene(l, p, props)
	eye := Vec3{0, lab.EYE_HEIGHT, 1.2}
	behind := Vec3{0, 0.05, -0.9} - eye // the floor behind the island
	testing.expect(t, hidden_by_counter(l, eye, behind / length(behind), length(behind)))
	on_top := Vec3{0, lab.COUNTER_HEIGHT + 0.05, 0.35} - eye
	testing.expect(t, !hidden_by_counter(l, eye, on_top / length(on_top), length(on_top)))
}

@(test)
grabbing_takes_the_aimed_prop_once :: proc(t: ^testing.T) {
	l, p, props := make_scene()
	defer free_scene(l, p, props)
	testing.expect(t, !grab(props)) // nothing aimed at yet
	props_add(props, l, .Flask, 0, 0.35)
	look_at(p, {0, lab.COUNTER_HEIGHT + 0.09, 0.35})
	update(props, l, p, 1.0 / 60)
	testing.expect(t, grab(props))
	testing.expect_value(t, props.held, 0)
	testing.expect(t, !grab(props))
	release(props)
	testing.expect_value(t, props.held, -1)
}

@(test)
a_held_prop_never_enters_a_counter_or_a_wall :: proc(t: ^testing.T) {
	l, p, props := make_scene()
	defer free_scene(l, p, props)
	for k in Kind {
		props_init(props)
		props_add(props, l, k, 0, 0.35)
		props.held = 0
		d := kind_dims(k)
		for x := f32(-11.5); x <= 11.5; x += 0.7 {
			for z := f32(-7.5); z <= 7.5; z += 0.5 {
				if lab.blocked(l, x, z) {
					continue
				}
				p.x, p.z = x, z
				for yaw := f32(0); yaw < math.TAU; yaw += 0.5 {
					for pitch := f32(-1.2); pitch <= 1.2; pitch += 0.4 {
						p.yaw, p.pitch = yaw, pitch
						update(props, l, p, 1.0 / 60)
						pos := props.items[0].pos
						inside := abs(pos.x) <= lab.ROOM_W * 0.5 && abs(pos.z) <= lab.ROOM_D * 0.5
						testing.expectf(t, inside && pos.y >= 0 && pos.y + d.height <= lab.ROOM_H + 1e-4, "%v left the room at %v", k, pos)
						if support_height(l, pos.x, pos.z, d.radius) > 0 {
							testing.expectf(t, pos.y >= lab.COUNTER_HEIGHT - 1e-4, "%v is inside a counter at %v", k, pos)
						}
					}
				}
			}
		}
	}
}

@(test)
a_vessel_in_open_space_sits_at_the_hold_point :: proc(t: ^testing.T) {
	l, p, props := make_scene()
	defer free_scene(l, p, props)
	p.x, p.z = 3, 4.5
	props_add(props, l, .Beaker, 3, 3)
	props.held = 0
	update(props, l, p, 1.0 / 60)
	grip, radius := grip_of(props, view_of(p))
	testing.expect(t, length(grip - Vec3{HOLD_RIGHT, -HOLD_DOWN, -HOLD_AHEAD}) < 1e-4)
	testing.expect_value(t, radius, kind_dims(.Beaker).radius)
}

@(test)
a_released_prop_falls_until_something_holds_it :: proc(t: ^testing.T) {
	l, p, props := make_scene()
	defer free_scene(l, p, props)
	props_add(props, l, .Bottle, 5, 5)
	props_add(props, l, .Beaker, 0, 0.35)
	props.items[0].pos.y = 1.5 // in the air above the floor
	props.items[1].pos.y = 1.8 // in the air above the island
	for _ in 0 ..< 120 {
		update(props, l, p, 1.0 / 60)
	}
	testing.expect_value(t, props.items[0].pos.y, 0)
	testing.expect_value(t, props.items[1].pos.y, lab.COUNTER_HEIGHT)
	testing.expect_value(t, props.items[0].vy, 0)
}

@(test)
the_hands_close_when_holding_and_open_again :: proc(t: ^testing.T) {
	h := new(Hands)
	defer free(h)
	for _ in 0 ..< 120 {
		hands_update(h, .Holding, 1.0 / 60)
	}
	testing.expect(t, h.curl[RIGHT] > 0.99 && h.lift[RIGHT] > 0.99)
	for _ in 0 ..< 120 {
		hands_update(h, .Idle, 1.0 / 60)
	}
	testing.expect(t, h.curl[RIGHT] < 0.2 && h.lift[RIGHT] < 0.01)
}

@(test)
every_hand_part_is_a_proper_box :: proc(t: ^testing.T) {
	h := new(Hands)
	defer free(h)
	p := new(lab.Player)
	defer free(p)
	p.yaw, p.pitch = 0.9, -0.4
	v := view_of(p)
	states := [?]State{.Idle, .Reaching, .Holding}
	for state in states {
		for _ in 0 ..< 120 {
			hands_update(h, state, 1.0 / 60)
		}
		placed: [MAX_HAND_PARTS]Placed
		n := hands_place(h, v, {HOLD_RIGHT, -HOLD_DOWN, -HOLD_AHEAD}, 0.05, &placed)
		testing.expect_value(t, n, 10)
		for i in 0 ..< n {
			a := placed[i].axes
			// A reflected box would be drawn inside out: the three edges must be right-handed.
			testing.expectf(t, dot(cross(a[0], a[1]), a[2]) > 0, "part %v is mirrored in state %v", i, state)
			offset := placed[i].origin - v.eye
			testing.expectf(t, length(offset) < 1.2, "part %v strays %v m from the eye", i, length(offset))
		}
	}
}

@(test)
an_unturned_part_follows_the_view :: proc(t: ^testing.T) {
	p := new(lab.Player)
	defer free(p)
	p.yaw, p.pitch = -0.6, 0.3
	v := view_of(p)
	placed := place_part({center = {0, 0, -1}, size = {1, 1, 1}, rot = Mat3(1)}, v)
	testing.expect(t, length(placed.axes[0] - v.right) < 1e-4)
	testing.expect(t, length(placed.axes[1] - v.up) < 1e-4)
	testing.expect(t, length(placed.axes[2] - v.back) < 1e-4)
	testing.expect(t, length(placed.origin - (v.eye - v.back)) < 1e-4) // one metre ahead
}

@(test)
a_turned_prop_keeps_a_right_handed_frame :: proc(t: ^testing.T) {
	for yaw := f32(-3); yaw < 3.2; yaw += 0.6 {
		pr := Prop{pos = {1, 2, 3}, yaw = yaw}
		placed := prop_placed(&pr)
		a := placed.axes
		testing.expect(t, dot(cross(a[0], a[1]), a[2]) > 0.999)
		testing.expect(t, placed.origin == Vec3{1, 2, 3})
	}
}

@(test)
removing_a_prop_keeps_the_other_indices_right :: proc(t: ^testing.T) {
	l, p, props := make_scene()
	defer free_scene(l, p, props)
	props_init(props)
	for x in 0 ..< 4 {
		props_add(props, l, .Beaker, f32(x) * 0.5, 0.35)
	}
	props.held, props.aimed = 3, 2
	props_remove(props, 1)
	testing.expect_value(t, props.count, 3)
	testing.expect_value(t, props.held, 2)
	testing.expect_value(t, props.aimed, 1)
	props_remove(props, 1) // the aimed one itself
	testing.expect_value(t, props.aimed, -1)
	testing.expect_value(t, props.held, 1)
	props_remove(props, 1) // the held one itself
	testing.expect_value(t, props.held, -1)
}

@(test)
health_drops_and_stays_down_and_ends_at_zero :: proc(t: ^testing.T) {
	h: Health
	health_init(&h)
	testing.expect_value(t, h.hp, HEALTH_MAX)
	testing.expect_value(t, h.poison, f32(0))
	health_hurt(&h, 30)
	testing.expect_value(t, h.hp, 70)
	testing.expect(t, h.flash >= 0.35)
	for _ in 0 ..< 60 { // a second: the flash fades
		health_update(&h, 1.0 / 60)
	}
	testing.expect_value(t, h.hp, 70)
	testing.expect(t, h.flash < 0.2)
	for _ in 0 ..< 60 * 60 { // a whole minute, and nothing comes back by itself
		health_update(&h, 1.0 / 60)
	}
	testing.expect_value(t, h.hp, 70)
	flash := h.flash
	health_hurt(&h, 0) // no damage is no hit: no change, and no flash
	health_hurt(&h, -10) // and a negative one does not heal
	testing.expect_value(t, h.hp, 70)
	testing.expect_value(t, h.flash, flash)
	testing.expect(t, !health_dead(&h))
	health_hurt(&h, 500)
	testing.expect_value(t, h.hp, 0)
	testing.expect(t, health_dead(&h))
	health_update(&h, 10) // the dead stay at zero
	testing.expect_value(t, h.hp, 0)
}

@(test)
a_poison_drains_health_slowly_for_as_long_as_it_lasts_and_nothing_wears_it_off :: proc(t: ^testing.T) {
	h: Health
	health_init(&h)
	health_poison(&h, 1)
	testing.expect_value(t, h.poison, f32(1))
	testing.expect_value(t, h.hp, HEALTH_MAX) // taking it in does no harm at once
	testing.expect_value(t, h.flash, f32(0)) // and is not a hit
	for _ in 0 ..< 60 * 10 {
		health_update(&h, 1.0 / 60)
	}
	testing.expect(t, near(h.hp, 80, 0.2), "a full poison takes 2 a second: 80 left after 10 s")
	for _ in 0 ..< 60 * 30 {
		health_update(&h, 1.0 / 60)
	}
	testing.expect(t, near(h.hp, 20, 0.5), "and 20 left after 40 s")
	testing.expect_value(t, h.poison, f32(1)) // still in them
	testing.expect(t, !health_dead(&h))
	for _ in 0 ..< 60 * 20 {
		health_update(&h, 1.0 / 60)
	}
	testing.expect_value(t, h.hp, 0)
	testing.expect(t, health_dead(&h))

	half: Health
	health_init(&half)
	health_poison(&half, 0.5)
	for _ in 0 ..< 60 * 10 {
		health_update(&half, 1.0 / 60)
	}
	testing.expect(t, near(half.hp, 90, 0.2), "half a poison takes half as much")
}

@(test)
poisons_add_up_to_one_and_a_negative_or_empty_one_changes_nothing :: proc(t: ^testing.T) {
	h: Health
	health_init(&h)
	health_poison(&h, 0.4)
	testing.expect(t, near(h.poison, 0.4), "the first")
	health_poison(&h, 0.4)
	testing.expect(t, near(h.poison, 0.8), "a second adds to it")
	health_poison(&h, -0.5)
	health_poison(&h, 0)
	testing.expect(t, near(h.poison, 0.8), "nothing takes it away")
	health_poison(&h, 0.4)
	testing.expect_value(t, h.poison, f32(1)) // to at most one
}

@(test)
a_poison_never_takes_health_below_zero :: proc(t: ^testing.T) {
	h: Health
	health_init(&h)
	h.hp = 1
	health_poison(&h, 1)
	health_update(&h, 10)
	testing.expect_value(t, h.hp, 0)
	testing.expect(t, health_dead(&h))
}

// ---- tipped vessels ----

@(test)
a_disc_is_cut_by_a_line_at_the_right_area :: proc(t: ^testing.T) {
	r := f32(0.05)
	disc := math.PI * r * r
	testing.expect_value(t, area_below(r, -r), 0)
	testing.expect_value(t, area_below(r, r), disc)
	testing.expect(t, abs(area_below(r, 0) - disc * 0.5) < 1e-7)
	previous := f32(-1)
	for c := -r; c <= r; c += r / 10 {
		a := area_below(r, c)
		testing.expect(t, a >= previous)
		previous = a
	}
	testing.expect_value(t, area_below(0, 0), 0)
}

@(test)
tipped_vessel_geometry_agrees_with_the_upright_one :: proc(t: ^testing.T) {
	for k in Kind {
		sl := slices_of(k)
		for fraction in ([]f32{0.2, 0.5, 0.8}) {
			plane := VESSEL_WALL + (brim_height(k) - VESSEL_WALL) * fraction
			exact := interior_volume(k, plane)
			approx := volume_in_slices(&sl, 0, plane)
			testing.expectf(t, abs(approx - exact) < capacity_ml(k) * 0.03, "%v: %v ml against %v", k, approx, exact)
		}
		testing.expect_value(t, capacity_at_tilt(k, 0), capacity_ml(k))
		testing.expect_value(t, fill_level_tilted(k, 200, 0), fill_height(k, 200))
	}
}

@(test)
the_level_in_a_tipped_vessel_holds_the_same_liquid :: proc(t: ^testing.T) {
	for k in Kind {
		sl := slices_of(k)
		for tilt in ([]f32{0.3, 0.7, 1.1}) {
			ml := capacity_ml(k) * 0.3
			level := fill_level_tilted(k, ml, tilt)
			testing.expectf(t, abs(volume_in_slices(&sl, tilt, level) - ml) < 2, "%v at %v holds %v ml", k, tilt, volume_in_slices(&sl, tilt, level))
		}
	}
}

@(test)
a_vessel_holds_less_the_further_it_tips :: proc(t: ^testing.T) {
	for k in Kind {
		previous := capacity_ml(k) + 1
		for tilt := f32(0); tilt <= TILT_MAX; tilt += 0.1 {
			c := capacity_at_tilt(k, tilt)
			testing.expectf(t, c <= previous + 0.5, "%v holds more at %v than before", k, tilt)
			previous = c
		}
		testing.expectf(t, capacity_at_tilt(k, TILT_MAX) < 5, "%v still holds %v ml at full tilt", k, capacity_at_tilt(k, TILT_MAX))
	}
}

@(test)
the_lip_is_the_lowest_point_of_the_rim :: proc(t: ^testing.T) {
	d := Vec3{0, 0, -1}
	for k in Kind {
		up := lip_offset(k, 0, d)
		testing.expect(t, abs(up.y - brim_height(k)) < 1e-5)
		side := lip_offset(k, math.PI / 2, d)
		testing.expect(t, abs(side.y + mouth_radius(k)) < 1e-5)
		testing.expect(t, abs(side.z + brim_height(k)) < 1e-5)
	}
}

@(test)
a_tipped_prop_keeps_a_right_handed_frame :: proc(t: ^testing.T) {
	for yaw := f32(-3); yaw < 3.2; yaw += 0.7 {
		for tilt := f32(0); tilt <= TILT_MAX; tilt += 0.25 {
			a := prop_axes(yaw, tilt)
			testing.expect(t, dot(cross(a[0], a[1]), a[2]) > 0.999)
			testing.expect(t, abs(length(a[1]) - 1) < 1e-5)
		}
	}
}

// ---- pouring ----

PourScene :: struct {
	l:     ^lab.Layout,
	p:     ^lab.Player,
	props: ^Props,
	st:    ^Stream,
}

pour_scene :: proc() -> PourScene {
	l, p, props := make_scene()
	st := new(Stream)
	stream_init(st)
	return {l, p, props, st}
}

free_pour_scene :: proc(s: PourScene) {
	stream_destroy(s.st)
	free(s.st)
	free_scene(s.l, s.p, s.props)
}

// One frame of everything that happens while pouring: the player and vessels,
// the liquid leaving, the simulation, and the vessels taking what falls.
pour_frame :: proc(s: PourScene, events: ^[MAX_EVENTS]Mix_Result, found: ^[dynamic]Mix_Result) {
	dt := f32(1.0 / 60)
	update(s.props, s.l, s.p, dt)
	pour_flow(s.props, s.st, s.l, dt)
	stream_step(s.st, 21)
	n := stream_capture(s.st, s.props, view_of(s.p).eye, events)
	for i in 0 ..< n {
		append(found, events[i])
	}
}

// A vessel held in the hands, pouring, with another one under the crosshair.
pour_setup :: proc(s: PourScene, held, target: chemistry.Id, held_ml, target_ml: f32) {
	props_init(s.props)
	props_add(s.props, s.l, .Beaker, 0, 0.9, u16(held), held_ml)
	props_add(s.props, s.l, .Beaker, 0, 0.35, u16(target), target_ml)
	s.props.held = 0
	s.props.pouring = true
	look_at(s.p, {0, lab.COUNTER_HEIGHT + kind_dims(.Beaker).height * 0.5, 0.35})
}

@(test)
the_crosshair_picks_a_second_vessel_while_one_is_held :: proc(t: ^testing.T) {
	s := pour_scene()
	defer free_pour_scene(s)
	pour_setup(s, .Water, .None, 300, 0)
	s.props.pouring = false
	update(s.props, s.l, s.p, 1.0 / 60)
	testing.expect_value(t, s.props.aimed, 1)
	testing.expect_value(t, pour_target(s.props), 1)
	testing.expect(t, s.props.aimed_t < POUR_REACH)

	s.p.z = 3.0 // too far to pour into
	look_at(s.p, {0, lab.COUNTER_HEIGHT + 0.065, 0.35})
	update(s.props, s.l, s.p, 1.0 / 60)
	testing.expect_value(t, pour_target(s.props), -1)

	s.p.z = 1.2
	look_at(s.p, {0, lab.COUNTER_HEIGHT + 0.065, 0.35})
	fill_with(&s.props.items[1].mix, u16(chemistry.Id.Water), capacity_ml(.Beaker)) // a full one cannot be poured into
	update(s.props, s.l, s.p, 1.0 / 60)
	testing.expect_value(t, pour_target(s.props), -1)
}

@(test)
nothing_leaves_a_vessel_that_is_only_slightly_tipped :: proc(t: ^testing.T) {
	s := pour_scene()
	defer free_pour_scene(s)
	pour_setup(s, .Water, .None, 300, 0)
	events: [MAX_EVENTS]Mix_Result
	found: [dynamic]Mix_Result
	defer delete(found)
	for _ in 0 ..< 4 {
		pour_frame(s, &events, &found)
	}
	testing.expect(t, s.props.items[0].tilt > 0.05 && s.props.items[0].tilt < 0.5)
	testing.expect_value(t, ml_of(&s.props.items[0].mix), 300)
	testing.expect_value(t, s.st.sim.count, 0)
}

@(test)
the_stream_goes_into_the_vessel_under_the_crosshair :: proc(t: ^testing.T) {
	s := pour_scene()
	defer free_pour_scene(s)
	pour_setup(s, .Water, .None, 300, 0)
	events: [MAX_EVENTS]Mix_Result
	found: [dynamic]Mix_Result
	defer delete(found)
	for _ in 0 ..< 360 {
		pour_frame(s, &events, &found)
	}
	testing.expect_value(t, ml_of(&s.props.items[0].mix), 0) // poured out
	testing.expect_value(t, main_of(&s.props.items[0].mix), 0)
	target := s.props.items[1]
	testing.expectf(t, ml_of(&target.mix) > 240 && ml_of(&target.mix) <= 300.5, "the target holds %v ml", ml_of(&target.mix))
	testing.expect_value(t, main_of(&target.mix), u16(chemistry.Id.Water))
	testing.expect_value(t, len(found), 0) // water into nothing is no reaction
}

@(test)
a_calm_pour_reacts_once_for_the_whole_pour :: proc(t: ^testing.T) {
	s := pour_scene()
	defer free_pour_scene(s)
	pour_setup(s, .Water, .Ethanol, 300, 200)
	events: [MAX_EVENTS]Mix_Result
	found: [dynamic]Mix_Result
	defer delete(found)
	for _ in 0 ..< 360 {
		pour_frame(s, &events, &found)
	}
	testing.expect_value(t, len(found), 1)
	if len(found) == 1 {
		testing.expect_value(t, found[0].kind, Mix_Kind.Mixed)
	}
	target := s.props.items[1]
	testing.expect_value(t, target.mix.count, 2)
	testing.expectf(t, ml_of(&target.mix) > 440, "the spirit is %v ml", ml_of(&target.mix))
	testing.expect(t, target.mix.heat_c < ROOM_C + 2.5, "and it warmed once, not with every drop")
}

@(test)
pouring_water_into_acid_spatters_and_pouring_it_into_the_hot_four_blasts_and_breaks_the_vessel :: proc(t: ^testing.T) {
	s := pour_scene()
	defer free_pour_scene(s)
	pour_setup(s, .Water, .Sulfuric_Acid, 300, 40)
	events: [MAX_EVENTS]Mix_Result
	found: [dynamic]Mix_Result
	defer delete(found)
	for _ in 0 ..< 360 {
		pour_frame(s, &events, &found)
	}
	testing.expect_value(t, len(found), 1)
	if len(found) == 1 {
		testing.expect_value(t, found[0].kind, Mix_Kind.Spatter)
		testing.expectf(t, found[0].damage > 0 && found[0].damage < 10, "the spatter did %v", found[0].damage)
	}
	testing.expect_value(t, s.props.count, 2) // the target survived

	pour_setup(s, .Water, .None, 300, 0)
	burst_mix(&s.props.items[1].mix, 100)
	chemistry.mix_add(&s.props.items[1].mix, .Water, 100, 1, 160) // all four are there, and the first drop starts it
	clear(&found)
	for _ in 0 ..< 360 {
		pour_frame(s, &events, &found)
	}
	testing.expect_value(t, len(found), 1)
	if len(found) == 1 {
		testing.expect_value(t, found[0].kind, Mix_Kind.Blast)
		testing.expectf(t, found[0].damage > 30 && found[0].damage < 100, "the blast did %v", found[0].damage)
	}
	testing.expect_value(t, s.props.count, 1) // the target broke
}

@(test)
a_drop_joins_a_vessel_and_only_the_first_starts_a_reaction :: proc(t: ^testing.T) {
	l, p, props := make_scene()
	defer free_scene(l, p, props)
	eye := Vec3{0, 1.6, 1.2}
	props_init(props)
	props_add(props, l, .Beaker, 0, 0.35, u16(chemistry.Id.Ethanol), 100)
	r := apply_droplet(props, 0, u16(chemistry.Id.Water), 50, eye)
	testing.expect_value(t, r.kind, Mix_Kind.Mixed)
	testing.expect_value(t, r.a, u16(chemistry.Id.Ethanol))
	testing.expect_value(t, r.b, u16(chemistry.Id.Water))
	testing.expect_value(t, props.items[0].mix.count, 2)
	testing.expect_value(t, ml_of(&props.items[0].mix), 150)
	again := apply_droplet(props, 0, u16(chemistry.Id.Water), 3.375, eye)
	testing.expect_value(t, again.kind, Mix_Kind.Nothing)
	testing.expect_value(t, ml_of(&props.items[0].mix), 153.375)
	// Spirit enough to make it a different mix, and then water enough to make it the one that reacts again.
	apply_droplet(props, 0, u16(chemistry.Id.Ethanol), 100, eye)
	later := apply_droplet(props, 0, u16(chemistry.Id.Water), 100, eye)
	testing.expect_value(t, later.kind, Mix_Kind.Mixed)
}

@(test)
a_drop_into_a_full_vessel_is_lost_and_a_spatter_loses_some_liquid :: proc(t: ^testing.T) {
	l, p, props := make_scene()
	defer free_scene(l, p, props)
	eye := Vec3{0, 1.6, 1.2}
	props_init(props)
	props_add(props, l, .Beaker, 0, 0.35, u16(chemistry.Id.Water), 1e6)
	testing.expect_value(t, apply_droplet(props, 0, u16(chemistry.Id.Ethanol), 3.375, eye).kind, Mix_Kind.Nothing)
	testing.expect_value(t, main_of(&props.items[0].mix), u16(chemistry.Id.Water))
	testing.expect_value(t, props.items[0].mix.count, 1)

	props_init(props)
	props_add(props, l, .Beaker, 0, 0.35, u16(chemistry.Id.Sulfuric_Acid), 100)
	r := apply_droplet(props, 0, u16(chemistry.Id.Water), 900, eye) // water into acid
	testing.expect_value(t, r.kind, Mix_Kind.Spatter)
	testing.expect(t, abs(ml_of(&props.items[0].mix) - capacity_ml(.Beaker) * (1 - chem.SPATTER_LOSS)) < 0.01 || ml_of(&props.items[0].mix) < capacity_ml(.Beaker), "some of it was thrown out")
	testing.expect(t, r.damage > 0 && r.damage < 10)
}

@(test)
a_reaction_that_makes_something_says_what_and_how_hot_it_got :: proc(t: ^testing.T) {
	l, p, props := make_scene()
	defer free_scene(l, p, props)
	props_init(props)
	props_add(props, l, .Bottle, 0, 0.35, u16(chemistry.Id.Water), 450)
	r := apply_droplet(props, 0, u16(chemistry.Id.Sulfuric_Acid), 50, {0, 1.6, 1.2})
	testing.expect_value(t, r.kind, Mix_Kind.Mixed)
	testing.expect_value(t, r.product, u16(chemistry.Id.Dilute_Sulfuric_Acid))
	testing.expect_value(t, r.heat, f32(60))
	testing.expect_value(t, r.steps.count, 1)
	testing.expect_value(t, props.items[0].mix.count, 1)
	testing.expect_value(t, props.items[0].mix.items[0].purity, f32(0.5)) // tap water makes the cloudy acid
	testing.expect_value(t, ml_of(&props.items[0].mix), 500)
}

@(test)
a_spatter_hurts_more_the_closer_the_player_is :: proc(t: ^testing.T) {
	l, p, props := make_scene()
	defer free_scene(l, p, props)
	props_init(props)
	props_add(props, l, .Bottle, 0, 0.35, u16(chemistry.Id.Sulfuric_Acid), 100)
	props_add(props, l, .Bottle, 0, 0.9, u16(chemistry.Id.Sulfuric_Acid), 100)
	near_hit := apply_droplet(props, 0, u16(chemistry.Id.Water), 900, {0, 1.2, 0.35 + 0.3})
	far_hit := apply_droplet(props, 1, u16(chemistry.Id.Water), 900, {0, 1.2, 0.9 + 0.8})
	testing.expect_value(t, near_hit.kind, Mix_Kind.Spatter)
	testing.expect_value(t, far_hit.kind, Mix_Kind.Spatter)
	testing.expectf(t, near_hit.damage > far_hit.damage && far_hit.damage > 0, "close %v, far %v", near_hit.damage, far_hit.damage)
}

@(test)
how_poisonous_a_liquid_is_comes_from_the_statuses_that_hurt_the_body :: proc(t: ^testing.T) {
	harm: chemistry.Harm
	testing.expect_value(t, poison_of(harm), f32(0))
	harm.count = 1
	for each in ([]struct {
			status: chemistry.Status,
			power:  f32,
		}{{.Corroding, 0.3}, {.Choking, 0.4}, {.Burning, 0.5}}) {
		harm.statuses[0] = {each.status, each.power, 4}
		testing.expect(t, near(poison_of(harm), each.power), "corroding, choking and burning count")
	}
	harm.statuses[0] = {.Drowsy, 0.6, 6}
	testing.expect_value(t, poison_of(harm), f32(0)) // drowsy hurts nothing
	harm.statuses[0] = {.Corroding, 0.3, 4}
	harm.statuses[1] = {.Choking, 0.4, 4}
	testing.expect(t, near(poison_of(harm), 0.3), "a status past the count is not in use")
	harm.count = 2
	testing.expect(t, near(poison_of(harm), 0.7), "two add up")
	harm.statuses[0] = {.Drowsy, 0.6, 6}
	testing.expect(t, near(poison_of(harm), 0.4), "and a drowsy one in front hides nothing behind it")
	harm.statuses[0] = {.Burning, 0.9, 4}
	testing.expect_value(t, poison_of(harm), f32(1)) // to at most one
}

@(test)
a_real_mixture_is_as_poisonous_as_the_pages_of_its_compounds_say :: proc(t: ^testing.T) {
	m: chemistry.Mixture
	fill_with(&m, id(.Sulfuric_Acid), 100)
	testing.expect(t, near(poison_of(chemistry.harm_of(&m)), 0.6), "sulfuric acid corrodes at 0.6")
	fill_with(&m, id(.Chlorine), 100)
	testing.expect(t, near(poison_of(chemistry.harm_of(&m)), 0.8), "chlorine chokes at 0.8")
	fill_with(&m, id(.Ethanol), 100)
	testing.expect_value(t, poison_of(chemistry.harm_of(&m)), f32(0)) // no status
	fill_with(&m, id(.Diethyl_Ether), 100)
	testing.expect_value(t, poison_of(chemistry.harm_of(&m)), f32(0)) // only drowsy
	fill_with(&m, id(.Water), 100)
	testing.expect_value(t, poison_of(chemistry.harm_of(&m)), f32(0))
}

@(test)
a_spatter_of_acid_poisons_more_the_closer_the_player_is_and_a_quiet_mix_poisons_nobody :: proc(t: ^testing.T) {
	l, p, props := make_scene()
	defer free_scene(l, p, props)
	props_init(props)
	props_add(props, l, .Bottle, 0, 0.35, u16(chemistry.Id.Sulfuric_Acid), 100)
	props_add(props, l, .Bottle, 0, 0.9, u16(chemistry.Id.Sulfuric_Acid), 100)
	near_eye, far_eye := Vec3{0, 1.2, 0.35 + 0.3}, Vec3{0, 1.2, 0.9 + 0.8}
	near_hit := apply_droplet(props, 0, u16(chemistry.Id.Water), 900, near_eye)
	far_hit := apply_droplet(props, 1, u16(chemistry.Id.Water), 900, far_eye)
	testing.expect_value(t, near_hit.kind, Mix_Kind.Spatter)
	testing.expect_value(t, far_hit.kind, Mix_Kind.Spatter)
	testing.expectf(t, near_hit.poison > far_hit.poison && far_hit.poison > 0, "close %v, far %v", near_hit.poison, far_hit.poison)
	testing.expect(t, near_hit.poison <= 1 && near_hit.poison > 0.05, "a close spatter of acid is a real poison, and not past one")
	// The poison is what the liquid is, by how much of the spatter reached the player.
	for i in 0 ..< 2 {
		hit, eye := i == 0 ? near_hit : far_hit, i == 0 ? near_eye : far_eye
		expected := poison_of(chemistry.harm_of(&props.items[i].mix)) * chem.exposure_of(hit.volatility, length(hit.at - eye))
		testing.expectf(t, near(hit.poison, expected, 1e-5), "poison %v, expected %v", hit.poison, expected)
	}

	props_init(props)
	props_add(props, l, .Bottle, 0, 0.35, u16(chemistry.Id.Water), 450)
	quiet := apply_droplet(props, 0, u16(chemistry.Id.Sulfuric_Acid), 50, {0, 1.6, 1.2})
	testing.expect_value(t, quiet.kind, Mix_Kind.Mixed)
	testing.expect_value(t, quiet.poison, f32(0))
}

@(test)
a_drop_is_cut_to_the_room_there_is_and_nothing_is_added_to_a_vessel_that_is_full :: proc(t: ^testing.T) {
	l, p, props := make_scene()
	defer free_scene(l, p, props)
	eye := Vec3{0, 1.6, 1.2}
	props_init(props)
	capacity := capacity_ml(.Bottle)
	props_add(props, l, .Bottle, 0, 0.35, u16(chemistry.Id.Ethanol), capacity - 1)
	props_add(props, l, .Bottle, 0, 0.9, u16(chemistry.Id.Ethanol), capacity - 0.0005)
	apply_droplet(props, 0, u16(chemistry.Id.Water), 3.375, eye)
	testing.expect(t, abs(ml_of(&props.items[0].mix) - capacity) < 0.001, "a drop that does not fit is cut to what does")
	apply_droplet(props, 1, u16(chemistry.Id.Water), 3.375, eye)
	testing.expect(t, ml_of(&props.items[1].mix) < capacity - 0.0004, "and with no room nothing goes in")
	empty: chemistry.Mixture
	fill_with(&empty, 0, 100) // no compound, nothing in the vessel
	testing.expect_value(t, ml_of(&empty), 0)
}

// ---- the bottle wall ----

@(test)
a_vessel_near_a_nozzle_is_found_only_when_it_is_in_the_right_place :: proc(t: ^testing.T) {
	l, p, props := make_scene()
	defer free_scene(l, p, props)
	st: Station
	station_init(&st)
	props_init(props)
	props_add(props, l, .Beaker, 11.5, 0.0, 0, 0)
	props.held = 0
	nozzle := lab.dispenser_nozzle(3)
	place :: proc(props: ^Props, x, y, z: f32) {
		props.items[0].pos = {x, y, z}
	}
	under := nozzle.y - 0.2 - kind_dims(.Beaker).height
	place(props, nozzle.x, under, nozzle.z)
	testing.expect_value(t, dispenser_under(&st, props), 3)
	place(props, nozzle.x, under, nozzle.z + 0.3)
	testing.expect_value(t, dispenser_under(&st, props), 3) // a little to the side is still found
	place(props, nozzle.x, under, nozzle.z + 0.6)
	testing.expect_value(t, dispenser_under(&st, props), 4) // nearer the next tap, which is the one
	place(props, nozzle.x - 0.6, under, nozzle.z)
	testing.expect_value(t, dispenser_under(&st, props), -1) // too far back
	place(props, nozzle.x, nozzle.y + 0.5, nozzle.z)
	testing.expect_value(t, dispenser_under(&st, props), -1) // above the tip
	place(props, nozzle.x, nozzle.y - 1.4, nozzle.z)
	testing.expect_value(t, dispenser_under(&st, props), -1) // far below
	place(props, nozzle.x, under, nozzle.z)
	props.items[0].tilt = 0.8
	testing.expect_value(t, dispenser_under(&st, props), -1) // tipped over
	props.items[0].tilt = 0
	fill_with(&props.items[0].mix, u16(chemistry.Id.Water), capacity_ml(.Beaker))
	testing.expect_value(t, dispenser_under(&st, props), -1) // already full
	fill_with(&props.items[0].mix, 0, 0)
	props.held = -1
	testing.expect_value(t, dispenser_under(&st, props), -1) // nothing held
}

@(test)
a_tap_fills_the_vessel_under_it_with_its_own_liquid :: proc(t: ^testing.T) {
	s := pour_scene()
	defer free_pour_scene(s)
	st: Station
	station_init(&st)
	props_init(s.props)
	props_add(s.props, s.l, .Beaker, 11.5, 0, 0, 0)
	s.props.held = 0
	nozzle := lab.dispenser_nozzle(1)
	s.props.items[0].pos = {nozzle.x, nozzle.y - 0.2 - kind_dims(.Beaker).height, nozzle.z}
	events: [MAX_EVENTS]Mix_Result
	for _ in 0 ..< 150 { // two and a half seconds
		station_flow(&st, s.st, s.l, 1, 1.0 / 60)
		stream_step(s.st, 21)
		stream_capture(s.st, s.props, {0, 1.6, 0}, &events)
	}
	v := s.props.items[0]
	testing.expect_value(t, main_of(&v.mix), u16(chemistry.Id.Ethanol)) // the second tap, after acetic acid
	testing.expectf(t, ml_of(&v.mix) > 200 && ml_of(&v.mix) < 300, "the vessel holds %v ml", ml_of(&v.mix))
}

@(test)
a_locked_tap_gives_nothing :: proc(t: ^testing.T) {
	s := pour_scene()
	defer free_pour_scene(s)
	st: Station
	station_init(&st)
	st.items[2].unlocked = false
	for _ in 0 ..< 30 {
		testing.expect(t, !station_flow(&st, s.st, s.l, 2, 1.0 / 60))
	}
	testing.expect_value(t, s.st.sim.count, 0)
	testing.expect(t, station_flow(&st, s.st, s.l, 1, 1.0 / 60))
	// The taps past the chemicals of the bottle wall have nothing in them, and give nothing.
	for _ in 0 ..< 30 {
		testing.expect(t, !station_flow(&st, s.st, s.l, STOCK_COUNT - WALL_FIRST + 1, 1.0 / 60))
	}
}

@(test)
the_bottles_are_the_color_of_their_liquid :: proc(t: ^testing.T) {
	colors := station_colors()
	for i in 0 ..< lab.DISPENSER_COUNT {
		if i >= STOCK_COUNT - WALL_FIRST + 1 {
			testing.expect_value(t, colors[i], [4]u8{70, 74, 80, 255}) // a tap with nothing in it is grey
			continue
		}
		c := chem.compound_color(u16(i + WALL_FIRST))
		testing.expect(t, abs(f32(colors[i].r) / 255 - c.r) < 0.01)
		testing.expect(t, abs(f32(colors[i].b) / 255 - c.b) < 0.01)
	}
}

// ---- the stream of drops ----

@(test)
a_drop_lands_wipes_away_and_the_box_sits_on_the_surface_under_it :: proc(t: ^testing.T) {
	s := pour_scene()
	defer free_pour_scene(s)
	testing.expect(t, stream_spawn(s.st, s.l, {0, 1.4, 0}, {0, 0, 0}, u16(chemistry.Id.Water)))
	testing.expect(t, abs(s.st.origin.y - (lab.COUNTER_HEIGHT - 2.9 * STREAM_DX)) < 1e-4)
	testing.expect(t, !s.st.air_floor)
	for _ in 0 ..< 600 {
		stream_step(s.st, 21)
	}
	testing.expect_value(t, s.st.sim.count, 0)
}

@(test)
a_drop_outside_the_box_or_in_a_full_stream_is_refused :: proc(t: ^testing.T) {
	s := pour_scene()
	defer free_pour_scene(s)
	testing.expect(t, stream_spawn(s.st, s.l, {0, 1.4, 0}, {}, 1))
	testing.expect(t, !stream_spawn(s.st, s.l, {5, 1.4, 0}, {}, 1)) // far from the box
	testing.expect(t, !stream_spawn(s.st, s.l, {0, 0.2, 0}, {}, 1)) // below its floor
	for i in 1 ..< MAX_STREAM {
		testing.expect(t, stream_spawn(s.st, s.l, {f32(i % 7) * 0.05 - 0.15, 1.4 + f32(i / 7) * 0.04, 0}, {}, 1))
	}
	testing.expect(t, !stream_spawn(s.st, s.l, {0, 1.4, 0.2}, {}, 1))
}

@(test)
a_pour_from_high_over_the_floor_has_its_box_in_the_air_and_drops_fall_out :: proc(t: ^testing.T) {
	s := pour_scene()
	defer free_pour_scene(s)
	testing.expect(t, stream_spawn(s.st, s.l, {-8, 2.2, 3}, {0, 0, 0}, 1))
	testing.expect(t, s.st.air_floor)
	for _ in 0 ..< 300 {
		stream_step(s.st, 21)
	}
	testing.expect_value(t, s.st.sim.count, 0)
}

@(test)
a_held_vessel_goes_out_of_the_hands_for_a_door_and_comes_back_as_it_was :: proc(t: ^testing.T) {
	props: Props
	props_init(&props)
	_, none := take_held(&props)
	testing.expect(t, !none, "nothing in the hands")
	for i in 0 ..< 3 {
		pr := Prop {
			kind = .Flask,
		}
		fill_with(&pr.mix, u16(chemistry.Id.Ethanol), f32(100 + i))
		props.items[props.count] = pr
		props.count += 1
	}
	props.held = 1
	props.items[1].tilt = 1.5
	props.items[1].vy = 2
	props.pouring = true
	out, ok := take_held(&props)
	testing.expect(t, ok, "taken")
	testing.expect_value(t, props.count, 2)
	testing.expect_value(t, props.held, -1)
	testing.expect(t, !props.pouring, "not pouring")
	testing.expect_value(t, out.tilt, f32(0))
	testing.expect_value(t, out.vy, f32(0))
	testing.expect(t, near(out.mix.items[0].ml, 101), "the liquid goes with it")
	testing.expect(t, near(props.items[0].mix.items[0].ml, 100) && near(props.items[1].mix.items[0].ml, 102), "the others stay, in order")

	back := Props{}
	props_init(&back)
	back.count = 2 // two vessels already stand on the counters
	testing.expect(t, give_held(&back, out), "given")
	testing.expect_value(t, back.count, 3)
	testing.expect_value(t, back.held, 2)
	testing.expect_value(t, back.items[2].kind, Kind.Flask)
	testing.expect(t, near(back.items[2].mix.items[0].ml, 101), "with its liquid")
	testing.expect(t, !give_held(&back, out), "the hands are full")
	testing.expect_value(t, back.count, 3)

	full: Props
	props_init(&full)
	full.count = MAX_PROPS
	testing.expect(t, !give_held(&full, out), "the list is full")
	testing.expect_value(t, full.held, -1)
}

@(test)
a_carried_vessel_is_upright_at_the_hold_point_wherever_the_player_is :: proc(t: ^testing.T) {
	// Far outside the lab, in the hallway, and turned: nothing keeps the vessel in the size of the lab.
	v := View {
		eye   = {30, 1.6, 2},
		right = {0, 0, -1},
		up    = {0, 1, 0},
		back  = {1, 0, 0},
	}
	pr := Prop {
		kind = .Bottle,
		tilt = 1,
		vy   = 3,
	}
	hold_free(&pr, v, 1.25)
	d := kind_dims(.Bottle)
	centre := hold_point(v)
	testing.expect(t, near(centre.x, 30 - 0.55) && near(centre.y, 1.6 - 0.20) && near(centre.z, 2 - 0.17), "the hold point: ahead, right and down of the eye")
	testing.expect(t, near(pr.pos.x, centre.x) && near(pr.pos.z, centre.z), "above its base")
	testing.expect(t, near(pr.pos.y, centre.y - d.height * 0.5), "the middle of it is at the hold point")
	testing.expect_value(t, pr.tilt, f32(0))
	testing.expect_value(t, pr.vy, f32(0))
	testing.expect_value(t, pr.yaw, f32(1.25))
}
