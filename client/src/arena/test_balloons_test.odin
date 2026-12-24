// ============================================================================
// NOTICE: Full documentation, design decisions, and fix history for this file
// live in docs/client.md, section "test_balloons_test.odin"
// ============================================================================

package arena

import "../carry"
import "../chemistry"
import "core:testing"

@(test)
each_test_balloon_does_what_its_name_says :: proc(t: ^testing.T) {
	kinds := [?]chemistry.Burst_Kind{.Splash_Regular, .Splash_Acidic, .Splash_Exothermic, .Blast_Push_Back, .Blast_Toxic, .Gas_Toxic, .Gas_Burn, .Gas_Confuse, .Gas_Smoke}
	list := TEST_BALLOONS
	testing.expect_value(t, len(list), len(kinds))
	for want, i in kinds {
		s := test_balloon(i)
		testing.expectf(t, s.used && s.burst.kind == want, "%v is %v and not %v", list[i].name, s.burst.kind, want)
		testing.expect_value(t, s.burst.state, chemistry.burst_kind_state(want))
		testing.expect(t, s.ml == PRACTICE_ML && s.compound != 0)
	}
	testing.expect(t, !test_balloon(-1).used && !test_balloon(len(list)).used)
}

@(test)
a_test_balloon_fills_the_basket_and_a_reload_gives_it_back :: proc(t: ^testing.T) {
	full := ready_slots({true, false, false})
	s := full
	th := Thrower {
		selected = 0,
		charging = true,
	}
	testing.expect(t, !fill_with_test_balloon(&th, &s, &full, 99))
	testing.expect(t, th.charging, "nothing changed")
	testing.expect(t, fill_with_test_balloon(&th, &s, &full, 3))
	testing.expect_value(t, slots_held(&s), carry.LOADOUT_SLOTS)
	testing.expect(t, s == full && !th.charging)
	for k in 0 ..< carry.LOADOUT_SLOTS {
		throw_spent(&th, &s)
		_ = k
	}
	r: Reload
	testing.expect(t, reload_if_empty(&r, &th, &s, &full))
	reload_step(&r, &th, &s, &full, RELOAD_S)
	testing.expect(t, s == full && s[0].burst.kind == .Blast_Push_Back)
}
