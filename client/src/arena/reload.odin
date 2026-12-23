// ============================================================================
// NOTICE: Full documentation, design decisions, and fix history for this file
// live in docs/client.md, section "reload.odin"
// ============================================================================

package arena

import "../carry"

// The balloons in the basket are used up when they are thrown, and a basket that is short is filled again by a reload.
// An empty basket starts its reload by itself.
// A reload gives back the balloons the player came in with, the loadout of `slots_from_loadout`, after a wait.

RELOAD_S :: f32(2) // seconds a reload takes, a first guess

// A reload that is going on.
Reload :: struct {
	left: f32, // seconds of it that are left, 0 when none is going
}

reloading :: proc(r: Reload) -> bool {
	return r.left > 0
}

// How many balloons there are in the slots.
slots_held :: proc(slots: ^[carry.LOADOUT_SLOTS]Slot) -> (count: int) {
	for s in slots {
		if s.used {
			count += 1
		}
	}
	return
}

basket_empty :: proc(slots: ^[carry.LOADOUT_SLOTS]Slot) -> bool {
	return slots_held(slots) == 0
}

// Whether the basket holds fewer balloons than a full one, `full` being the slots the match started with.
basket_short :: proc(slots, full: ^[carry.LOADOUT_SLOTS]Slot) -> bool {
	return slots_held(slots) < slots_held(full)
}

// Uses the chosen balloon up after it is thrown, and chooses the next slot that still holds one, going on from the one
// that was used. When there is none the choice stays where it was.
throw_spent :: proc(t: ^Thrower, slots: ^[carry.LOADOUT_SLOTS]Slot) {
	if !slot_usable(slots, t.selected) {
		return
	}
	slots[t.selected].used = false
	for step in 1 ..< carry.LOADOUT_SLOTS {
		i := (t.selected + step) % carry.LOADOUT_SLOTS
		if slots[i].used {
			t.selected = i
			return
		}
	}
}

// Whether a throw can be charged: not during a reload, and with a balloon chosen.
can_throw :: proc(r: Reload, t: ^Thrower, slots: ^[carry.LOADOUT_SLOTS]Slot) -> bool {
	return !reloading(r) && slot_usable(slots, t.selected)
}

// Starts a reload if the basket is short and none is going. A throw that was being charged is let go of without
// throwing. Says whether it started.
reload_start :: proc(r: ^Reload, t: ^Thrower, slots, full: ^[carry.LOADOUT_SLOTS]Slot) -> bool {
	if reloading(r^) || !basket_short(slots, full) {
		return false
	}
	r.left = RELOAD_S
	thrower_cancel(t)
	return true
}

// Starts a reload by itself once the last balloon is gone, so an empty basket needs no press. A short basket that
// still holds one is left alone. Says whether it started.
reload_if_empty :: proc(r: ^Reload, t: ^Thrower, slots, full: ^[carry.LOADOUT_SLOTS]Slot) -> bool {
	return basket_empty(slots) && reload_start(r, t, slots, full)
}

// Runs a reload on by `dt` seconds. When it is over the basket is full again and the first balloon is chosen. Says
// whether it was over just now.
reload_step :: proc(r: ^Reload, t: ^Thrower, slots, full: ^[carry.LOADOUT_SLOTS]Slot, dt: f32) -> bool {
	if !reloading(r^) {
		return false
	}
	r.left -= dt
	if r.left > 0 {
		return false
	}
	r.left = 0
	slots^ = full^
	thrower_init(t, slots)
	return true
}
