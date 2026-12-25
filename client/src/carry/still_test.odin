// ============================================================================
// NOTICE: Full documentation, design decisions, and fix history for this file
// live in docs/client.md, section "still_test.odin"
// ============================================================================

package carry

import "../chemistry"
import "../lab"
import "core:testing"

TICK :: f32(1.0 / 60)

// A still with `ml` of sink water in its boiler.
loaded_still :: proc(ml: f32) -> (s: Still) {
	still_init(&s)
	still_take_drop(&s, id(.Water), ml, SINK_PURITY)
	return
}

// Starts a run and keeps the needle in the band until it starts to come over. Gives the frames it took.
heat_through :: proc(s: ^Still) -> (frames: int) {
	still_start(s)
	for s.stage == .Heating && frames < 2000 {
		still_heat_step(s, s.heat < 0.65, TICK)
		frames += 1
	}
	return
}

// Runs the second stage with the receiver switched in `late` seconds after the middle starts and out as long after it
// ends, and with a middle of a known place.
cut_late :: proc(s: ^Still, late: f32) -> (result: Still_Result) {
	heat_through(s)
	s.over = 0
	s.heads_end, s.tails_start = 0.24, 0.76
	from, to := s.heads_end + late / CUT_SECONDS, s.tails_start + late / CUT_SECONDS
	for s.stage == .Cutting {
		mid := s.ran + TICK / CUT_SECONDS * 0.5
		if (mid >= from && mid < to) != s.collecting {
			still_switch(s)
		}
		if done, r := still_cut_step(s, TICK); done {
			result = r
		}
	}
	return
}

@(test)
a_run_needs_water_and_an_empty_receiver :: proc(t: ^testing.T) {
	s := loaded_still(BOILER_MIN - 1)
	testing.expect(t, !still_can_start(&s) && !still_start(&s), "too little to be worth it")
	still_take_drop(&s, id(.Water), 1, SINK_PURITY)
	testing.expect(t, still_can_start(&s))
	chemistry.mix_add(&s.tank, .Water, 10, 1, ROOM_C)
	testing.expect(t, !still_can_start(&s), "the last catch is still in the receiver")
	s.tank = {}
	testing.expect(t, still_start(&s))
	testing.expect_value(t, s.stage, Still_Stage.Heating)
	testing.expect(t, !still_start(&s), "one run at a time")
}

@(test)
the_needle_climbs_while_pressed_falls_while_not_and_only_the_band_counts :: proc(t: ^testing.T) {
	s := loaded_still(500)
	still_start(&s)
	at := s.heat
	still_heat_step(&s, true, TICK)
	testing.expect(t, s.heat > at, "up")
	at = s.heat
	still_heat_step(&s, false, TICK)
	testing.expect(t, s.heat < at, "down")
	testing.expect_value(t, s.held, 0)
	s.heat = 0.65
	still_heat_step(&s, true, TICK)
	testing.expect(t, s.held == TICK && s.over == 0, "in the band")
	s.heat = 0.95
	still_heat_step(&s, true, TICK)
	testing.expect(t, s.held == TICK && s.over == TICK, "boiling over")
}

@(test)
holding_the_heat_brings_the_water_over_after_the_time_in_the_band :: proc(t: ^testing.T) {
	s := loaded_still(400)
	frames := heat_through(&s)
	testing.expect_value(t, s.stage, Still_Stage.Cutting)
	testing.expect(t, f32(frames) * TICK >= HEAT_NEED, "not sooner than the time asked")
	testing.expect(t, f32(frames) * TICK < HEAT_NEED + 4, "and not much later for a steady hand")
	testing.expect_value(t, s.load_ml, 400)
	testing.expect(t, !s.collecting, "to the waste until it is switched")
}

@(test)
a_clean_catch_is_ultra_pure :: proc(t: ^testing.T) {
	s := loaded_still(1000)
	r := cut_late(&s, 0)
	testing.expect(t, r.purity >= 0.99, "only the middle")
	testing.expect(t, abs(r.ml - 520) < 8, "which is 0.52 of the boiler")
	testing.expect_value(t, s.stage, Still_Stage.Idle)
	testing.expect_value(t, s.boiler_ml, 0)
	testing.expect(t, abs(ml_of(&s.tank) - r.ml) < 0.01)
	form, found := chemistry.form_of(.Water, r.purity)
	testing.expect(t, found && form.id == "ultra_pure")
}

@(test)
catching_everything_is_distilled_and_takes_all_of_the_water :: proc(t: ^testing.T) {
	s := loaded_still(600)
	heat_through(&s)
	s.over = 0
	s.heads_end, s.tails_start = 0.24, 0.76
	still_switch(&s)
	r: Still_Result
	for s.stage == .Cutting {
		if done, got := still_cut_step(&s, TICK); done {
			r = got
		}
	}
	testing.expect(t, abs(r.ml - 600) < 0.5)
	testing.expect(t, abs(r.purity - 0.52) < 0.01, "48 percent of it was not from the middle")
	form, found := chemistry.form_of(.Water, r.purity)
	testing.expect(t, found && form.id == "distilled")
}

@(test)
a_quick_hand_gets_ultra_pure_and_a_slow_one_distilled :: proc(t: ^testing.T) {
	quick := loaded_still(500)
	testing.expect(t, cut_late(&quick, 0.25).purity >= 0.95)
	slow := loaded_still(500)
	p := cut_late(&slow, 1).purity
	testing.expect(t, p < 0.95 && p > 0.75)
}

@(test)
catching_nothing_gives_nothing_and_the_water_has_gone :: proc(t: ^testing.T) {
	s := loaded_still(300)
	heat_through(&s)
	done, r := still_cut_step(&s, CUT_SECONDS)
	testing.expect(t, done)
	testing.expect(t, r.ml == 0 && ml_of(&s.tank) == 0 && s.boiler_ml == 0)
}

@(test)
one_long_frame_is_split_at_the_ends_of_the_middle :: proc(t: ^testing.T) {
	s := loaded_still(1000)
	heat_through(&s)
	s.heads_end, s.tails_start = 0.25, 0.75
	still_switch(&s)
	still_cut_step(&s, CUT_SECONDS * 0.5)
	testing.expect(t, abs(s.clean_ml - 250) < 0.5 && abs(s.dirty_ml - 250) < 0.5)
}

@(test)
boiling_over_costs_purity :: proc(t: ^testing.T) {
	s: Still
	s.clean_ml = 100
	s.held, s.over = 6, 0
	testing.expect_value(t, still_purity(&s), 1)
	s.over = 3
	testing.expect(t, abs(still_purity(&s) - (1 - BOIL_OVER_WEIGHT / 3)) < 1e-5)
	s.dirty_ml, s.clean_ml = 100, 0
	testing.expect_value(t, still_purity(&s), PURITY_WORST)
}

@(test)
water_purer_than_the_run_is_not_made_worse :: proc(t: ^testing.T) {
	s: Still
	s.dirty_ml = 100
	s.held = HEAT_NEED
	s.feed_purity = 0.97
	testing.expect_value(t, still_purity(&s), 0.97)
}

@(test)
a_stopped_run_keeps_what_was_caught_and_the_rest_stays_in_the_boiler :: proc(t: ^testing.T) {
	s := loaded_still(800)
	still_start(&s)
	testing.expect_value(t, still_stop(&s).ml, 0)
	testing.expect(t, s.stage == .Idle && s.boiler_ml == 800, "stopped while heating, nothing is lost")
	heat_through(&s)
	s.heads_end, s.tails_start = 0.25, 0.75
	still_cut_step(&s, CUT_SECONDS * 0.25)
	still_switch(&s)
	still_cut_step(&s, CUT_SECONDS * 0.25)
	r := still_stop(&s)
	testing.expect(t, abs(r.ml - 200) < 0.5)
	testing.expect(t, abs(s.boiler_ml - 400) < 0.5)
	testing.expect_value(t, s.stage, Still_Stage.Idle)
}

@(test)
each_run_has_its_middle_somewhere_else_and_inside_its_limits :: proc(t: ^testing.T) {
	s := loaded_still(500)
	last := f32(-1)
	moved := 0
	for _ in 0 ..< 40 {
		still_start(&s)
		testing.expect(t, s.heads_end >= HEADS_LEAST && s.heads_end <= HEADS_LEAST + HEADS_SPAN)
		testing.expect(t, s.tails_start >= TAILS_LEAST && s.tails_start <= TAILS_LEAST + TAILS_SPAN)
		if abs(s.heads_end - last) > 0.01 {
			moved += 1
		}
		last = s.heads_end
		still_stop(&s)
	}
	testing.expect(t, moved > 30, "it cannot be done by the clock")
}

@(test)
the_vapor_reads_a_steady_hundred_only_through_the_middle :: proc(t: ^testing.T) {
	s: Still
	s.heads_end, s.tails_start = 0.2, 0.8
	s.ran = 0
	testing.expect_value(t, still_vapor(&s), VAPOR_COLD)
	s.ran = 0.1
	testing.expect(t, abs(still_vapor(&s) - (VAPOR_COLD + 100) * 0.5) < 0.01)
	for at in ([]f32{0.2, 0.5, 0.8}) {
		s.ran = at
		testing.expect_value(t, still_vapor(&s), 100)
	}
	s.ran = 0.81
	testing.expect(t, still_vapor(&s) > 100)
	s.ran = 1
	testing.expect(t, abs(still_vapor(&s) - VAPOR_HOT) < 0.01)
}

@(test)
the_boiler_takes_only_water_up_to_its_fill :: proc(t: ^testing.T) {
	s: Still
	still_init(&s)
	testing.expect(t, !still_take_drop(&s, id(.Ethanol), 10, 1))
	testing.expect_value(t, s.boiler_ml, 0)
	testing.expect(t, still_take_drop(&s, id(.Water), 100, 0.25))
	testing.expect(t, still_take_drop(&s, id(.Water), 300, 0.65))
	testing.expect(t, abs(s.boiler_purity - 0.55) < 1e-5, "the mean by volume")
	still_take_drop(&s, id(.Water), BOILER_CAPACITY, 0.55)
	testing.expect_value(t, s.boiler_ml, BOILER_CAPACITY)
}

@(test)
drops_in_the_funnel_go_to_the_boiler_and_others_are_turned_away :: proc(t: ^testing.T) {
	scene := pour_scene()
	defer free_pour_scene(scene)
	s: Still
	still_init(&s)
	over := still_mouth(&s)
	still := Vec3{}
	testing.expect(t, stream_spawn_ml(scene.st, scene.l, over, still, id(.Water), 5, SINK_PURITY, ROOM_C))
	testing.expect_value(t, still_capture(scene.st, &s), 0)
	testing.expect(t, s.boiler_ml == 5 && scene.st.sim.count == 0)
	stream_spawn_ml(scene.st, scene.l, over + {0.4, 0, 0}, still, id(.Water), 5, SINK_PURITY, ROOM_C)
	still_capture(scene.st, &s)
	testing.expect(t, s.boiler_ml == 5 && scene.st.sim.count == 1, "beside the funnel")
	stream_clear(scene.st)
	stream_spawn_ml(scene.st, scene.l, over, still, id(.Ethanol), 5, 1, ROOM_C)
	testing.expect_value(t, still_capture(scene.st, &s), id(.Ethanol))
	testing.expect(t, s.boiler_ml == 5 && scene.st.sim.count == 0, "turned away and gone")
	s.stage = .Cutting
	stream_spawn_ml(scene.st, scene.l, over, still, id(.Water), 5, SINK_PURITY, ROOM_C)
	still_capture(scene.st, &s)
	testing.expect(t, s.boiler_ml == 5, "shut while it runs")
}

@(test)
a_still_that_is_picked_up_takes_nothing_and_runs_nothing :: proc(t: ^testing.T) {
	s := loaded_still(500)
	placed := lab.default_placed()
	still_sync(&s, &placed)
	testing.expect(t, s.standing && still_can_start(&s))
	for i in 0 ..< placed.count {
		if placed.items[i].kind == .Still {
			lab.placed_remove(&placed, i)
			break
		}
	}
	still_sync(&s, &placed)
	testing.expect(t, !s.standing && !still_can_start(&s))
	testing.expect_value(t, s.boiler_ml, 500)
}

@(test)
the_still_has_room_where_the_lab_starts_it :: proc(t: ^testing.T) {
	p := lab.default_placed()
	for i in 0 ..< p.count {
		if p.items[i].kind == .Still {
			lab.placed_remove(&p, i)
			break
		}
	}
	st := lab.STILL_START
	testing.expect_value(t, lab.can_place(&p, .Still, st.x, st.z, st.quarter), lab.Place_Problem.None)
}

@(test)
what_was_caught_fills_a_vessel_on_the_tray_and_keeps_its_purity :: proc(t: ^testing.T) {
	scene := pour_scene()
	defer free_pour_scene(scene)
	s: Still
	still_init(&s)
	n := lab.still_spout_at(s.at)
	props_add(scene.props, scene.l, .Beaker, n.x, n.z)
	scene.props.items[0].pos = {n.x, lab.COUNTER_HEIGHT + 0.02, n.z}
	testing.expect_value(t, still_rest_under(&s, scene.props), -1)
	chemistry.mix_add(&s.tank, .Water, 200, 0.97, ROOM_C)
	testing.expect_value(t, still_rest_under(&s, scene.props), 0)
	events: [MAX_EVENTS]Mix_Result
	for _ in 0 ..< 600 {
		if i := still_rest_under(&s, scene.props); i != -1 {
			still_flow(&s, scene.st, scene.l, TICK, oven_rest_mouth(scene.props, i), 1)
		}
		stream_step(scene.st, 21)
		stream_capture(scene.st, scene.props, {0, 1.6, 0}, &events)
	}
	beaker := &scene.props.items[0].mix
	testing.expect(t, ml_of(beaker) > 190, "it went in")
	testing.expect(t, beaker.count == 1 && abs(beaker.items[0].purity - 0.97) < 1e-3)
	testing.expect_value(t, ml_of(&s.tank), 0)
}

@(test)
a_pour_is_offered_only_from_close_enough_that_it_all_lands :: proc(t: ^testing.T) {
	offered := 0
	rows := [][2]f32{{0, -6.98}, {0.25, -6.85}, {-0.25, -6.75}, {0, -6.6}, {0.45, -6.4}}
	for row in rows {
		scene := pour_scene()
		defer free_pour_scene(scene)
		s: Still
		still_init(&s)
		m := still_mouth(&s)
		scene.p.x, scene.p.z = m.x + row.x, row.y
		look_at(scene.p, m - {0, 0.13, 0})
		props_add(scene.props, scene.l, .Beaker, 0, 0, id(.Water), 300)
		scene.props.held = 0
		ready := 0
		for _ in 0 ..< 900 {
			scene.props.pouring = true
			update(scene.props, scene.l, scene.p, TICK)
			still_aim(&s, scene.props, view_of(scene.p))
			if still_pour_ready(&s, scene.props) {
				ready += 1
				pour_flow_to(scene.props, scene.st, scene.l, TICK, still_mouth(&s), true)
			}
			stream_step(scene.st, 21)
			still_capture(scene.st, &s)
		}
		if ready > 0 {
			offered += 1
			testing.expectf(t, s.boiler_ml > 295, "from (%v, %v) only %v ml of 300 arrived", row.x, row.y, s.boiler_ml)
		} else {
			testing.expect_value(t, ml_of(&scene.props.items[0].mix), 300)
		}
	}
	testing.expect(t, offered >= 2 && offered < len(rows), "offered from the counter and not from a step back")
}

@(test)
a_pour_from_a_step_back_arrives_in_every_funnel :: proc(t: ^testing.T) {
	// Far enough back that the lip is past the edge of the counter, over the floor.
	for which in 0 ..< 3 {
		scene := pour_scene()
		defer free_pour_scene(scene)
		o: Oven
		oven_init(&o)
		f: Filler
		filler_init(&f)
		s: Still
		still_init(&s)
		m := which == 0 ? lab.mixer_port_at(o.at, 1) : which == 1 ? lab.filler_mouth_at(f.at) : lab.still_mouth_at(s.at)
		scene.p.x, scene.p.z = m.x, m.z + (m.z < 0 ? f32(1.05) : f32(-1.05))
		look_at(scene.p, m - {0, 0.12, 0})
		props_add(scene.props, scene.l, .Beaker, 0, 0, id(.Water), 300)
		scene.props.held = 0
		events: [MAX_EVENTS]Oven_Event
		fills: [MAX_EVENTS]Fill_Result
		for _ in 0 ..< 700 {
			scene.props.pouring = true
			update(scene.props, scene.l, scene.p, TICK)
			switch which {
			case 0:
				oven_aim(&o, scene.props, view_of(scene.p))
				if oven_pour_ready(&o, scene.props) {
					pour_flow_to(scene.props, scene.st, scene.l, TICK, oven_mouth(&o), true)
				}
				stream_step(scene.st, 21)
				oven_capture(scene.st, &o, &events)
			case 1:
				filler_aim(&f, scene.props, view_of(scene.p))
				if filler_pour_ready(&f, scene.props) {
					pour_flow_to(scene.props, scene.st, scene.l, TICK, filler_mouth(&f), true)
				}
				stream_step(scene.st, 21)
				filler_capture(scene.st, &f, view_of(scene.p).eye, &fills)
			case:
				still_aim(&s, scene.props, view_of(scene.p))
				if still_pour_ready(&s, scene.props) {
					pour_flow_to(scene.props, scene.st, scene.l, TICK, still_mouth(&s), true)
				}
				stream_step(scene.st, 21)
				still_capture(scene.st, &s)
			}
		}
		got := s.boiler_ml + ml_of(&f.mix)
		for port in o.ports {
			got += port.ml
		}
		testing.expectf(t, got > 295, "funnel %d got %v ml of 300", which, got)
	}
}
