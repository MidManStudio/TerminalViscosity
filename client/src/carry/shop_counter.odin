// ============================================================================
// NOTICE: Full documentation, design decisions, and fix history for this file
// live in docs/client.md, section "shop_counter.odin"
// ============================================================================

package carry

import "../lab"

// Whether the crosshair is on the counter of the shop, within reach of the hands.
shop_aim :: proc(v: View) -> bool {
	lo, hi := lab.shop_counter_box()
	t, hit := ray_box(v.eye, -v.back, lo, hi)
	return hit && t <= REACH
}
