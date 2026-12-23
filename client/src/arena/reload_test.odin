// ============================================================================
// NOTICE: Full documentation, design decisions, and fix history for this file
// live in docs/client.md, section "reload_test.odin"
// ============================================================================

package arena

import "../carry"
import "core:testing"

// Three balloons in the slots, the first chosen.
three_balloons :: proc() -> (s: [carry.LOADOUT_SLOTS]Slot, t: Thrower) {
	s = ready_slots({true, true, true})
	return
}

@(test)
a_thrown_balloon_is_used_up_and_the_next_is_chosen :: proc(t: ^testing.T) {
	s, th := three_balloons()
	throw_spent(&th, &s)
	testing.expect(t, !s[0].used && s[1].used && s[2].used, "only the thrown one is gone")
	testing.expect_value(t, th.selected, 1)
	throw_spent(&th, &s)
	testing.expect_value(t, th.selected, 2)
	testing.expect_value(t, slots_held(&s), 1)
}

@(test)
the_next_balloon_is_the_next_slot_that_has_one_and_wraps_round :: proc(t: ^testing.T) {
	s := ready_slots({true, false, true})
	th := Thrower {
		selected = 2,
	}
	throw_spent(&th, &s)
	testing.expect_value(t, th.selected, 0)
	testing.expect(t, !s[2].used && s[0].used)
	s = ready_slots({false, true, true})
	th.selected = 1
	throw_spent(&th, &s)
	testing.expect_value(t, th.selected, 2)
}

@(test)
the_last_balloon_leaves_the_basket_empty_and_the_choice_where_it_was :: proc(t: ^testing.T) {
	s := ready_slots({false, true, false})
	th := Thrower {
		selected = 1,
	}
	throw_spent(&th, &s)
	testing.expect(t, basket_empty(&s))
	testing.expect_value(t, th.selected, 1)
	testing.expect(t, !can_throw({}, &th, &s), "nothing to throw")
	// And a second call with nothing chosen uses nothing up.
	throw_spent(&th, &s)
	testing.expect(t, basket_empty(&s))
}

@(test)
a_reload_only_starts_for_a_basket_that_is_short :: proc(t: ^testing.T) {
	full := ready_slots({true, true, true})
	s := full
	th := Thrower {}
	r: Reload
	testing.expect(t, !reload_start(&r, &th, &s, &full), "a full basket needs none")
	testing.expect(t, !reloading(r))
	s[1].used = false
	testing.expect(t, reload_start(&r, &th, &s, &full), "one short starts it")
	testing.expect_value(t, r.left, RELOAD_S)
	testing.expect(t, !reload_start(&r, &th, &s, &full), "and it does not start again while it goes")
	// A basket that came with one balloon is full with one.
	one := ready_slots({false, true, false})
	r = {}
	testing.expect(t, !reload_start(&r, &th, &one, &one))
}

@(test)
a_reload_takes_its_time_and_then_fills_the_basket_and_chooses_the_first :: proc(t: ^testing.T) {
	full := ready_slots({true, true, true})
	s := ready_slots({false, false, false})
	th := Thrower {
		selected = 2,
	}
	r: Reload
	testing.expect(t, reload_start(&r, &th, &s, &full))
	for _ in 0 ..< 119 {
		testing.expect(t, !reload_step(&r, &th, &s, &full, 1.0 / 60), "not yet")
	}
	testing.expect(t, basket_empty(&s), "still empty a tick before it is over")
	testing.expect(t, reloading(r))
	testing.expect(t, reload_step(&r, &th, &s, &full, 1.0 / 60) || reload_step(&r, &th, &s, &full, 1.0 / 60), "then it is over")
	testing.expect(t, s == full, "the basket is full again")
	testing.expect_value(t, th.selected, 0)
	testing.expect(t, !reloading(r))
	testing.expect(t, !reload_step(&r, &th, &s, &full, 1.0 / 60), "and nothing happens after")
}

@(test)
a_reload_lets_go_of_a_throw_that_was_charging_and_blocks_throws_while_it_goes :: proc(t: ^testing.T) {
	full := ready_slots({true, true, true})
	s := ready_slots({true, false, false})
	th := Thrower {
		selected = 0,
		charging = true,
		charge = 0.5,
	}
	r: Reload
	testing.expect(t, can_throw(r, &th, &s))
	testing.expect(t, reload_start(&r, &th, &s, &full))
	testing.expect(t, !th.charging && th.charge == 0, "the charge is let go")
	testing.expect(t, !can_throw(r, &th, &s), "no throw during a reload, though a balloon is chosen")
}

@(test)
a_basket_is_short_by_what_it_came_with :: proc(t: ^testing.T) {
	full := ready_slots({true, true, false})
	s := ready_slots({true, false, false})
	testing.expect(t, basket_short(&s, &full))
	s = ready_slots({false, true, true}) // as many, in other slots
	testing.expect(t, !basket_short(&s, &full))
	testing.expect_value(t, slots_held(&full), 2)
}

@(test)
a_throw_with_nothing_chosen_uses_nothing_up_and_moves_no_choice :: proc(t: ^testing.T) {
	s := ready_slots({false, true, true})
	th := Thrower {
		selected = 0,
	}
	throw_spent(&th, &s)
	testing.expect_value(t, th.selected, 0)
	testing.expect_value(t, slots_held(&s), 2)
}

@(test)
a_reload_leaves_nothing_going_and_takes_two_seconds :: proc(t: ^testing.T) {
	testing.expect_value(t, RELOAD_S, 2)
	full := ready_slots({true, true, true})
	s := ready_slots({false, false, false})
	th := Thrower {}
	r: Reload
	testing.expect(t, reload_start(&r, &th, &s, &full))
	testing.expect(t, reload_step(&r, &th, &s, &full, RELOAD_S + 0.5), "a step longer than what is left ends it")
	testing.expect_value(t, r.left, 0)
}

@(test)
an_empty_basket_reloads_with_no_press_and_a_short_one_waits_for_one :: proc(t: ^testing.T) {
	full := ready_slots({true, true, true})
	s := ready_slots({false, true, false})
	th := Thrower {
		selected = 1,
	}
	r: Reload
	testing.expect(t, !reload_if_empty(&r, &th, &s, &full), "one balloon left is not out of balloons")
	testing.expect(t, !reloading(r))
	throw_spent(&th, &s)
	testing.expect(t, reload_if_empty(&r, &th, &s, &full), "the last one gone starts it")
	testing.expect_value(t, r.left, RELOAD_S)
	testing.expect(t, !reload_if_empty(&r, &th, &s, &full), "and only once")
	// A match that came with no balloons has none to give back.
	none := ready_slots({false, false, false})
	r = {}
	testing.expect(t, !reload_if_empty(&r, &th, &none, &none))
}
