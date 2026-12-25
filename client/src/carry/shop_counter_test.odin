// ============================================================================
// NOTICE: Full documentation, design decisions, and fix history for this file
// live in docs/client.md, section "shop_counter_test.odin"
// ============================================================================

package carry

import "../lab"
import "core:testing"

@(test)
the_shop_counter_is_aimed_at_from_in_front_of_it_and_not_from_the_door :: proc(t: ^testing.T) {
	l := new(lab.Layout)
	defer free(l)
	lab.build_place(l, .Shop)
	p: lab.Player
	lab.player_init(&p, l)
	p.x, p.z = 0, -2.0
	look_at(&p, {0, lab.COUNTER_HEIGHT + 0.1, -3.1})
	testing.expect(t, shop_aim(view_of(&p)), "in front of it, looking at the medikit")
	look_at(&p, {0, lab.COUNTER_HEIGHT, 3})
	testing.expect(t, !shop_aim(view_of(&p)), "looking the other way")
	p.z = 3
	look_at(&p, {0, lab.COUNTER_HEIGHT + 0.1, -3.1})
	testing.expect(t, !shop_aim(view_of(&p)), "too far to reach")
	// The counter cannot be walked through.
	p.x, p.z = 0, -2.0
	for _ in 0 ..< 200 {
		lab.player_move(&p, l, {0, -1}, 1.0 / 60)
	}
	testing.expect(t, p.z > lab.SHOP_COUNTER.max_z, "stopped by the counter")
}
