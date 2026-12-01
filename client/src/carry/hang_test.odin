// ============================================================================
// NOTICE: Full documentation, design decisions, and fix history for this file
// live in docs/client.md, section "hang_test.odin"
// ============================================================================

package carry

import "../inventory"
import "../lab"
import "core:math"
import "core:testing"

// Where a wall thing hangs when it is put on wall `w` with the crosshair at `s` along the wall.
spot_on_wall :: proc(kind: lab.Station_Kind, w: lab.Wall, s: f32) -> lab.Placement {
	x, z, _ := lab.wall_fit(kind, w, s)
	return {kind, x, z, lab.wall_quarter(kind, w)}
}

// A line from `eye` toward `target`, for the aim that works from a ray.
ray_toward :: proc(eye, target: Vec3) -> Vec3 {
	d := target - eye
	return d / math.sqrt(d.x * d.x + d.y * d.y + d.z * d.z)
}

// Carries the station of this kind, which stands, as a copy: picked up off its wall.
pick_up_kind :: proc(props: ^Props, kind: lab.Station_Kind) -> (bp: Blueprint, ok: bool) {
	for i in 0 ..< props.placed.count {
		if props.placed.items[i].kind == kind {
			ok = blueprint_pick_up(&bp, props, i)
			return
		}
	}
	return
}

@(test)
the_rack_and_the_cabinet_are_items_that_go_in_the_bag_and_the_bar :: proc(t: ^testing.T) {
	testing.expect_value(t, station_item(.Rack), inventory.Item{.Rack, 0})
	testing.expect_value(t, station_item(.Cabinet), inventory.Item{.Cabinet, 0})
	testing.expect_value(t, item_station(inventory.Item{.Rack, 0}), lab.Station_Kind.Rack)
	testing.expect_value(t, item_station(inventory.Item{.Cabinet, 0}), lab.Station_Kind.Cabinet)
	testing.expect_value(t, station_name(.Rack), "loadout rack")
	testing.expect_value(t, station_name(.Cabinet), "first aid cabinet")
	testing.expect(t, item_carriable(station_item(.Rack)) && item_carriable(station_item(.Cabinet)), "both can be carried as copies")
	def := inventory.def_of(.Rack)
	testing.expect(t, def.max_stack == 1 && def.tags == {.Benchable}, "one to a slot, benchable and not mountable")
	// The wall of the dispensers takes only what can be mounted: neither of them.
	wall := starting_wall()
	testing.expect(t, !inventory.accepts(&wall, station_item(.Rack)), "no rack on a mount")
	testing.expect(t, !inventory.accepts(&wall, station_item(.Cabinet)), "and no cabinet")
	testing.expect(t, inventory.accepts(&wall, inventory.Item{.Dispenser, 0}), "a dispenser goes on one")
	bar: inventory.Container
	inventory.container_init(&bar, HOTBAR_SIZE, {.Benchable})
	testing.expect_value(t, inventory.add(&bar, station_item(.Rack), 1), 1)
	testing.expect_value(t, inventory.add(&bar, station_item(.Cabinet), 1), 1)
}

@(test)
the_crosshair_is_on_the_rack_and_the_cabinet_where_they_hang :: proc(t: ^testing.T) {
	l, p, props := make_scene()
	defer free_scene(l, p, props)
	pk: Pickup
	// The rack on the south wall, from the north of it, at its board.
	p.x, p.z = 8.8, 6.2
	look_at(p, {8.8, 1.55, 7.9})
	testing.expect(t, pickup_aim(&pk, props, view_of(p)), "aimed at the rack")
	testing.expect_value(t, props.placed.items[pk.index].kind, lab.Station_Kind.Rack)
	testing.expect(t, !pk.busy, "nothing stands on it")
	// The cabinet on the north wall.
	p.x, p.z = -8.2, -6.3
	look_at(p, {-8.2, 1.85, -7.9})
	testing.expect(t, pickup_aim(&pk, props, view_of(p)), "aimed at the cabinet")
	testing.expect_value(t, props.placed.items[pk.index].kind, lab.Station_Kind.Cabinet)
	// Too far.
	p.x, p.z = -8.2, -4.5
	look_at(p, {-8.2, 1.85, -7.9})
	testing.expect(t, !pickup_aim(&pk, props, view_of(p)), "out of reach")
}

@(test)
the_rack_is_picked_up_and_put_on_the_north_wall_turned_by_the_wall :: proc(t: ^testing.T) {
	l, p, props := make_scene()
	defer free_scene(l, p, props)
	wall := starting_wall()
	bp, ok := pick_up_kind(props, .Rack)
	testing.expect(t, ok, "picked up")
	testing.expect_value(t, props.placed.count, 10)
	testing.expect_value(t, bp.origin, Blueprint_Origin.Placed)
	testing.expect_value(t, bp.kind, lab.Station_Kind.Rack)
	// From 1.5 m from the north wall, at x 7: nothing stands there.
	eye := Vec3{7.0, 1.6, -6.5}
	blueprint_aim_ray(&bp, props, eye, ray_toward(eye, {7.0, 1.6, -8.0}), &wall)
	testing.expect_value(t, bp.problem, Blueprint_Problem.None)
	testing.expect(t, bp.ok, "it can hang there")
	testing.expect(t, near(bp.x, 7.0) && near(bp.z, -7.9), "at x 7 on the north wall")
	testing.expect_value(t, bp.quarter, u8(2))
	// Turning does nothing: the wall decides.
	testing.expect(t, !blueprint_can_turn(&bp), "a wall thing is not turned")
	blueprint_rotate(&bp)
	testing.expect_value(t, bp.quarter, u8(2))
	testing.expect(t, blueprint_place(&bp, props, &wall), "put on the wall")
	testing.expect(t, !bp.active, "no longer carried")
	testing.expect_value(t, props.placed.count, 11)
	rack, found := lab.placed_find(&props.placed, .Rack)
	testing.expect(t, found && near(rack.x, 7.0) && near(rack.z, -7.9) && rack.quarter == 2, "it hangs on the north wall")
}

@(test)
a_wall_thing_says_why_it_cannot_hang_where_the_crosshair_is :: proc(t: ^testing.T) {
	l, p, props := make_scene()
	defer free_scene(l, p, props)
	wall := starting_wall()
	bp, _ := pick_up_kind(props, .Rack)
	// Too far from the wall.
	eye := Vec3{7.0, 1.6, -4.0}
	blueprint_aim_ray(&bp, props, eye, ray_toward(eye, {7.0, 1.6, -8.0}), &wall)
	testing.expect_value(t, bp.problem, Blueprint_Problem.Out_Of_Reach)
	testing.expect(t, !bp.ok, "not ok out of reach")
	// On the floor, on no wall.
	eye = {0, 1.6, 0}
	blueprint_aim_ray(&bp, props, eye, ray_toward(eye, {0, 0, -3}), &wall)
	testing.expect_value(t, bp.problem, Blueprint_Problem.Not_On_Wall)
	testing.expect(t, !bp.ok, "not ok on no wall")
	// At the scale, which stands in the floor of the rack there.
	eye = {0, 1.6, -6.5}
	blueprint_aim_ray(&bp, props, eye, ray_toward(eye, {0, 1.6, -8.0}), &wall)
	testing.expect_value(t, bp.problem, Blueprint_Problem.Blocked_By_Station)
	// Under the shelves on the south wall.
	eye = {-6.0, 1.6, 6.5}
	blueprint_aim_ray(&bp, props, eye, ray_toward(eye, {-6.0, 1.6, 8.0}), &wall)
	testing.expect_value(t, bp.problem, Blueprint_Problem.Blocked_By_Fixture)
	// A vessel on the counter where its floor would be.
	remove_station(&props.placed, .Cabinet)
	props_add(props, l, .Beaker, 7.0, -7.6)
	eye = {7.0, 1.6, -6.5}
	blueprint_aim_ray(&bp, props, eye, ray_toward(eye, {7.0, 1.6, -8.0}), &wall)
	testing.expect_value(t, bp.problem, Blueprint_Problem.Blocked_By_Vessel)
	testing.expect(t, blueprint_words(.Not_On_Wall) != "" && blueprint_words(.Mount_Covered) != "", "the words are there")
}

@(test)
a_wall_thing_that_is_off_every_wall_is_said_to_be_off_the_wall :: proc(t: ^testing.T) {
	l, p, props := make_scene()
	defer free_scene(l, p, props)
	wall := starting_wall()
	testing.expect_value(t, station_problem(props, .Cabinet, 0, 0, 0, &wall), Blueprint_Problem.Not_On_Wall)
	testing.expect_value(t, station_problem(props, .Rack, 0, -7.9, 1, &wall), Blueprint_Problem.Not_On_Wall)
	// On a wall, with no room for another station, it is the number of stations that says no.
	for props.placed.count < lab.MAX_PLACED {
		lab.placed_add(&props.placed, {.Hot_Plate, 0, 0, 0})
	}
	testing.expect_value(t, station_problem(props, .Cabinet, 7.0, -7.93, 0, &wall), Blueprint_Problem.Too_Many)
}

@(test)
the_cabinet_is_not_kept_off_by_a_vessel_that_stands_under_it :: proc(t: ^testing.T) {
	l, p, props := make_scene()
	defer free_scene(l, p, props)
	wall := starting_wall()
	bp, ok := pick_up_kind(props, .Cabinet)
	testing.expect(t, ok, "the cabinet is picked up")
	props_add(props, l, .Beaker, 7.0, -7.9) // inside the cabinet's footprint, against the wall
	eye := Vec3{7.0, 1.6, -6.5}
	blueprint_aim_ray(&bp, props, eye, ray_toward(eye, {7.0, 1.9, -8.0}), &wall)
	testing.expect_value(t, bp.problem, Blueprint_Problem.None)
	testing.expect(t, blueprint_place(&bp, props, &wall), "hung over the vessel")
	// A tall station may not stand under it, and a low one may.
	pl, _ := lab.placed_find(&props.placed, .Cabinet)
	testing.expect(t, near(pl.x, 7.0) && near(pl.z, -7.93) && pl.quarter == 0, "at x 7 on the north wall")
	testing.expect_value(t, lab.can_place(&props.placed, .Oven, 7.0, -7.63, 0), lab.Place_Problem.Blocked_By_Station)
	testing.expect_value(t, lab.can_place(&props.placed, .Hot_Plate, 7.0, -7.63, 0), lab.Place_Problem.None)
}

@(test)
a_wall_thing_is_put_back_where_it_hung_or_in_the_bag_or_the_bar :: proc(t: ^testing.T) {
	l, p, props := make_scene()
	defer free_scene(l, p, props)
	wall := starting_wall()
	stock: Stock
	stock_init(&stock)
	before := props.placed
	bp, _ := pick_up_kind(props, .Cabinet)
	testing.expect_value(t, blueprint_cancel(&bp, props, &stock.bag, &stock.hotbar, &wall), Cancel_Result.Put_Back)
	testing.expect_value(t, props.placed, before)
	// Stowed in the bar, taken out again, and hung somewhere else.
	bp, _ = pick_up_kind(props, .Rack)
	testing.expect_value(t, blueprint_stow(&bp, &stock.bag, &stock.hotbar, 2), Cancel_Result.In_Bar)
	testing.expect_value(t, stock.hotbar.slots[2].item, inventory.Item{.Rack, 0})
	testing.expect(t, blueprint_take_from(&bp, props, &stock.hotbar, 2, .Hotbar), "taken out of the bar")
	testing.expect_value(t, bp.kind, lab.Station_Kind.Rack)
	eye := Vec3{7.0, 1.6, -6.5}
	blueprint_aim_ray(&bp, props, eye, ray_toward(eye, {7.0, 1.6, -8.0}), &wall)
	testing.expect(t, bp.ok && blueprint_place(&bp, props, &wall), "hung on the north wall")
	testing.expect_value(t, stock.hotbar.slots[2].count, u16(0))
	// If its place is taken when it is put back, it goes to the bag.
	bp, _ = pick_up_kind(props, .Cabinet)
	placed_cabinet := lab.Placement{.Cabinet, -8.2, -7.93, 0}
	lab.placed_add(&props.placed, placed_cabinet)
	testing.expect_value(t, blueprint_cancel(&bp, props, &stock.bag, &stock.hotbar, &wall), Cancel_Result.In_Bag)
	testing.expect_value(t, inventory.count_of(&stock.bag, station_item(.Cabinet)), 1)
}

@(test)
a_wall_thing_on_the_bottle_wall_keeps_off_the_dispensers_and_they_keep_off_it :: proc(t: ^testing.T) {
	l, p, props := make_scene()
	defer free_scene(l, p, props)
	wall := starting_wall() // dispensers on mounts 0, 1 and 2: z -4.05, -3.15 and -2.25
	bp, _ := pick_up_kind(props, .Cabinet)
	// Over mount 1 it is over a dispenser.
	eye := Vec3{10.4, 1.6, -3.15}
	blueprint_aim_ray(&bp, props, eye, ray_toward(eye, {12.0, 1.9, -3.15}), &wall)
	testing.expect_value(t, bp.problem, Blueprint_Problem.Mount_Taken)
	testing.expect(t, !bp.ok, "not ok over a dispenser")
	testing.expect(t, !blueprint_place(&bp, props, &wall), "and it is not put there")
	bp.ok = true // from an aim that is out of date
	testing.expect(t, !blueprint_place(&bp, props, &wall), "not even when the copy says that it is ok")
	testing.expect(t, bp.active, "it is still carried")
	// Without the wall to ask, there is no dispenser to be over.
	blueprint_aim_ray(&bp, props, eye, ray_toward(eye, {12.0, 1.9, -3.15}))
	testing.expect_value(t, bp.problem, Blueprint_Problem.None)
	// Over mounts 4 and 5, which are free, it hangs, turned to face west.
	eye = {10.4, 1.6, 0.0}
	blueprint_aim_ray(&bp, props, eye, ray_toward(eye, {12.0, 1.9, 0.0}), &wall)
	testing.expect_value(t, bp.problem, Blueprint_Problem.None)
	testing.expect_value(t, bp.quarter, u8(1))
	testing.expect(t, near(bp.x, 11.93) && near(bp.z, 0.0), "at z 0 on the bottle wall")
	testing.expect(t, blueprint_place(&bp, props, &wall), "put on the bottle wall")
	// A dispenser cannot go on a mount that it covers, and can on the next.
	dispenser := inventory.Item{.Dispenser, 0}
	bag: inventory.Container
	inventory.container_init(&bag, BAG_SIZE)
	inventory.put(&bag, 1, dispenser, 1)
	testing.expect(t, blueprint_take_from_bag(&bp, props, &bag, 1), "a dispenser is carried")
	aim_at_board(&bp, props, &wall, 10.0, 1.8, -0.45) // mount 4
	testing.expect_value(t, bp.mount, 4)
	testing.expect_value(t, bp.problem, Blueprint_Problem.Mount_Covered)
	testing.expect(t, !bp.ok && !blueprint_place(&bp, props, &wall), "not on a mount with the cabinet over it")
	// Even when the copy still says that it is ok, from an aim that is out of date, it is not put there.
	bp.ok = true
	testing.expect(t, !blueprint_place(&bp, props, &wall), "a stale ok does not put it on a covered mount")
	testing.expect_value(t, wall.slots[4].count, u16(0))
	testing.expect(t, bp.active, "and it is still carried")
	aim_at_board(&bp, props, &wall, 10.0, 1.8, 1.35) // mount 6
	testing.expect_value(t, bp.mount, 6)
	testing.expect_value(t, bp.problem, Blueprint_Problem.None)
	testing.expect(t, blueprint_place(&bp, props, &wall), "on the next one")
	// And the cabinet may not be put back over it afterwards.
	cab, _ := lab.placed_find(&props.placed, .Cabinet)
	testing.expect_value(t, station_problem(props, .Cabinet, cab.x, cab.z, cab.quarter, &wall), Blueprint_Problem.Blocked_By_Station) // itself, still standing
	lab.placed_remove(&props.placed, props.placed.count - 1)
	moved := spot_on_wall(.Cabinet, .Bottle, 1.35)
	testing.expect_value(t, station_problem(props, .Cabinet, moved.x, moved.z, moved.quarter, &wall), Blueprint_Problem.Mount_Taken)
}

@(test)
a_wall_thing_is_not_put_back_over_a_dispenser_that_took_its_mounts :: proc(t: ^testing.T) {
	l, p, props := make_scene()
	defer free_scene(l, p, props)
	wall := starting_wall()
	stock: Stock
	stock_init(&stock)
	lab.placed_remove(&props.placed, props.placed.count - 1) // the cabinet is carried: it hangs nowhere
	lab.placed_add(&props.placed, spot_on_wall(.Cabinet, .Bottle, 0.0)) // and is hung over mounts 4 and 5
	bp, _ := pick_up_kind(props, .Cabinet)
	testing.expect_value(t, bp.from.quarter, u8(1))
	// While it is carried a dispenser is put on mount 4, which was under it.
	testing.expect(t, inventory.put(&wall, 4, inventory.Item{.Dispenser, 0}, 1), "a dispenser on mount 4")
	testing.expect_value(t, blueprint_cancel(&bp, props, &stock.bag, &stock.hotbar, &wall), Cancel_Result.In_Bag)
	testing.expect_value(t, inventory.count_of(&stock.bag, station_item(.Cabinet)), 1)
	_, hangs := lab.placed_find(&props.placed, .Cabinet)
	testing.expect(t, !hangs, "it does not hang over the dispenser")
}

@(test)
the_hooks_are_where_the_rack_hangs_and_not_where_it_hung :: proc(t: ^testing.T) {
	l, p, props := make_scene()
	defer free_scene(l, p, props)
	f := fresh_filler()
	lo := new_loadout()
	remove_station(&props.placed, .Rack)
	lab.placed_add(&props.placed, spot_on_wall(.Rack, .North, 7.0))
	rack, _ := lab.placed_find(&props.placed, .Rack)
	for i in 0 ..< LOADOUT_SLOTS {
		c := lab.slot_clamp_at(rack, i)
		p.x, p.z = c.x, -5.9
		look_at(p, c)
		filler_aim(&f, props, view_of(p))
		loadout_aim(&lo, &f, props, view_of(p))
		testing.expect_value(t, lo.spot, Spot.Slot)
		testing.expect_value(t, lo.spot_slot, i)
	}
	// Where the hooks were nothing is found, with the rack gone from there.
	old := lab.slot_clamp(1)
	p.x, p.z = old.x, 6.9
	look_at(p, old)
	filler_aim(&f, props, view_of(p))
	loadout_aim(&lo, &f, props, view_of(p))
	testing.expect(t, lo.spot != .Slot, "no hook where the rack was")
	// And with the rack carried there are no hooks at all.
	remove_station(&props.placed, .Rack)
	c := lab.slot_clamp_at(rack, 0)
	p.x, p.z = c.x, -5.9
	look_at(p, c)
	filler_aim(&f, props, view_of(p))
	loadout_aim(&lo, &f, props, view_of(p))
	testing.expect(t, lo.spot != .Slot, "no hooks while it is carried")
	// Nor where the rack is made, as if it hung there: with no rack the hooks are nowhere, and not at the start.
	p.x, p.z = old.x, 6.9
	look_at(p, old)
	filler_aim(&f, props, view_of(p))
	loadout_aim(&lo, &f, props, view_of(p))
	testing.expect(t, lo.spot != .Slot, "no hooks at the start either while it is carried")
}

@(test)
the_cabinet_is_used_where_it_hangs_and_not_where_it_hung :: proc(t: ^testing.T) {
	l, p, props := make_scene()
	defer free_scene(l, p, props)
	fa: First_Aid
	remove_station(&props.placed, .Cabinet)
	lab.placed_add(&props.placed, spot_on_wall(.Cabinet, .South, 2.0))
	// On the south wall, from the north of it.
	p.x, p.z = 2.0, 6.4
	look_at(p, {2.0, 1.85, 7.9})
	update(props, l, p, 1.0 / 60)
	testing.expect(t, first_aid_aim(&fa, props, view_of(p)), "aimed at the cabinet where it hangs now")
	// None at all while it is carried, at once, with the crosshair where it was aimed.
	remove_station(&props.placed, .Cabinet)
	testing.expect(t, !first_aid_aim(&fa, props, view_of(p)), "nothing to aim at")
	testing.expect(t, !fa.aimed, "and it says so")
	// Hung again, and where it hung before, there is none.
	lab.placed_add(&props.placed, spot_on_wall(.Cabinet, .South, 2.0))
	p.x, p.z = -8.2, -6.3
	look_at(p, lab.FIRST_AID_CENTER)
	update(props, l, p, 1.0 / 60)
	testing.expect(t, !first_aid_aim(&fa, props, view_of(p)), "not where it was")
}
