// ============================================================================
// NOTICE: Full documentation, design decisions, and fix history for this file
// live in docs/client.md, section "test_balloons.odin"
// ============================================================================

package arena

import "../carry"
import "../chemistry"

// Balloons for the cheat panel, one for each thing a mixture can do when it lands. Each is made of real compounds and
// read by the same rules as a balloon from the lab, so what it does is what that mixture does.

Test_Balloon :: struct {
	name:    cstring,
	main:    chemistry.Id,
	other:   chemistry.Id, // a second compound, or none
	share:   f32, // how much of the whole the second is
	boiling: bool, // hot enough to be a gas
}

TEST_BALLOONS :: [?]Test_Balloon {
	{"water splash", .Water, .None, 0, false},
	{"acid splash", .Sulfuric_Acid, .None, 0, false},
	{"fire splash", .Ethanol, .None, 0, false},
	{"blast", .Diethyl_Ether, .None, 0, false},
	{"toxic blast", .Diethyl_Ether, .Acetaldehyde, 0.7, false},
	{"toxic gas", .Chlorine, .None, 0, false},
	{"fire gas", .Hydrogen, .None, 0, false},
	{"confusing gas", .Diethyl_Ether, .None, 0, true},
	{"smoke", .Water, .None, 0, true},
}

// Test balloon `i` as a slot of the basket. An `i` that is none gives a slot with nothing in it.
test_balloon :: proc(i: int) -> (slot: Slot) {
	list := TEST_BALLOONS
	if i < 0 || i >= len(list) {
		return
	}
	b := list[i]
	m: chemistry.Mixture
	chemistry.mix_add(&m, b.main, f32(PRACTICE_ML) * (1 - b.share), 1, carry.ROOM_C)
	if b.other != .None {
		chemistry.mix_add(&m, b.other, f32(PRACTICE_ML) * b.share, 1, carry.ROOM_C)
	}
	if b.boiling {
		m.heat_c = chemistry.mix_boils_c(&m) + 1
	}
	return {
		used     = true,
		mix      = m,
		compound = carry.main_of(&m),
		ml       = u16(PRACTICE_ML),
		burst    = chemistry.burst_of(&m),
		harm     = chemistry.throw_harm_of(&m),
	}
}

// Fills every place of the basket with test balloon `i`, as what the player came in with, so that a reload gives the
// same again. False, with nothing changed, for an `i` that is none.
fill_with_test_balloon :: proc(t: ^Thrower, slots, full: ^[carry.LOADOUT_SLOTS]Slot, i: int) -> bool {
	s := test_balloon(i)
	if !s.used {
		return false
	}
	for k in 0 ..< carry.LOADOUT_SLOTS {
		full[k] = s
	}
	slots^ = full^
	thrower_init(t, slots)
	return true
}
