// ============================================================================
// NOTICE: Full documentation, design decisions, and fix history for this file
// live in docs/client.md, section "chem_test.odin"
// ============================================================================

package chem

import "../chemistry"
import "core:testing"

@(test)
names_and_colours_come_from_the_pages :: proc(t: ^testing.T) {
	testing.expect_value(t, compound_name(u16(chemistry.Id.Ethanol)), "Ethanol")
	testing.expect_value(t, compound_name(0), "")
	testing.expect_value(t, string(compound_cname(u16(chemistry.Id.Water))), "Water")
	testing.expect_value(t, compound_color(0), [3]f32{1, 1, 1})
	c := compound_color(u16(chemistry.Id.Water))
	testing.expect(t, abs(c.b - f32(0xe8) / 255) < 0.001, "water is blue")
	testing.expect_value(t, compound_name(9999), "")
}

@(test)
the_hazard_levels_start_where_they_are_documented :: proc(t: ^testing.T) {
	testing.expect_value(t, hazard_of(0), Hazard.Calm)
	testing.expect_value(t, hazard_of(0.29), Hazard.Calm)
	testing.expect_value(t, hazard_of(0.3), Hazard.Spatter)
	testing.expect_value(t, hazard_of(0.59), Hazard.Spatter)
	testing.expect_value(t, hazard_of(0.6), Hazard.Blast)
	testing.expect_value(t, hazard_of(1), Hazard.Blast)
}

@(test)
damage_falls_with_distance_and_grows_with_volatility :: proc(t: ^testing.T) {
	for v in ([]f32{0.3, 0.45, 0.6, 0.7, 0.85, 1}) {
		previous := f32(1e9)
		for d := f32(0); d < 5; d += 0.25 {
			dmg := damage_of(v, d)
			testing.expect(t, dmg >= 0 && dmg <= previous)
			previous = dmg
		}
		testing.expect_value(t, damage_of(v, 5), 0)
	}
	testing.expect_value(t, damage_of(0.1, 0), 0)
	testing.expect(t, blast_damage(1, 1) > blast_damage(0.7, 1))
	testing.expect(t, blast_damage(0.6, 0) == BLAST_DAMAGE_MIN)
	testing.expect(t, blast_damage(1, 0) == BLAST_DAMAGE_MAX)
}

// Mixing happens with the vessel in the hands, so under a metre from the eye.
@(test)
the_worst_blast_at_arms_length_hurts_a_lot_but_does_not_kill :: proc(t: ^testing.T) {
	worst := damage_of(1, 0.8)
	testing.expectf(t, worst >= 60 && worst < 100, "the worst blast does %v at 0.8 m", worst)
	smaller := damage_of(0.7, 0.8)
	testing.expectf(t, smaller >= 20 && smaller < 100, "a smaller blast does %v at 0.8 m", smaller)
	spatter := damage_of(0.45, 0.8)
	testing.expectf(t, spatter > 0 && spatter < 10, "a spatter does %v at 0.8 m", spatter)
}

@(test)
a_spatter_and_a_blast_reach_the_radius_of_their_kind_and_hurt_by_the_share_that_reaches :: proc(t: ^testing.T) {
	// Pinned in absolute numbers: the radii are 1.5 m for a spatter, and from 2 m to 4 m for a blast by its power.
	testing.expect(t, abs(blast_radius(0.6) - 2) < 1e-4, "a blast just over the limit reaches 2 m")
	testing.expect(t, abs(blast_radius(0.8) - 3) < 1e-4, "half way up it reaches 3 m")
	testing.expect(t, abs(blast_radius(1) - 4) < 1e-4, "the strongest reaches 4 m")
	testing.expect(t, abs(spatter_damage(0.45, 0) - 10) < 1e-4, "a spatter half way up does 10 at point blank")
	testing.expect(t, abs(spatter_damage(0.45, 0.75) - 5) < 1e-4, "and half of that half way out")
	testing.expect_value(t, spatter_damage(0.45, 1.5), f32(0))
	testing.expect(t, abs(blast_damage(0.6, 1) - 15) < 1e-4, "the least blast does 30 at point blank, half of it at 1 m of 2")
	testing.expect(t, abs(blast_damage(1, 1) - 75) < 1e-4, "the strongest does 100, three quarters of it at 1 m of 4")
	testing.expect_value(t, blast_damage(0.6, 2), f32(0))
}

@(test)
exposure_is_how_much_of_a_reaction_reaches_and_falls_in_a_straight_line_to_the_radius :: proc(t: ^testing.T) {
	testing.expect(t, abs(exposure_of(0.45, 0) - 1) < 1e-4, "all of a spatter at point blank")
	testing.expect(t, abs(exposure_of(0.45, 0.75) - 0.5) < 1e-4, "half of it half way out")
	testing.expect_value(t, exposure_of(0.45, 1.5), f32(0))
	testing.expect(t, abs(exposure_of(0.6, 0) - 1) < 1e-4, "all of a blast at point blank")
	testing.expect(t, abs(exposure_of(0.6, 1) - 0.5) < 1e-4, "half of the least blast at 1 m")
	testing.expect(t, abs(exposure_of(1, 1) - 0.75) < 1e-4, "three quarters of the strongest at 1 m")
	testing.expect_value(t, exposure_of(0.6, 2), f32(0))
	testing.expect_value(t, exposure_of(1, 4), f32(0))
	testing.expect_value(t, exposure_of(0.29, 0), f32(0)) // a calm mix reaches nobody, even point blank
	testing.expect_value(t, exposure_of(0, 0), f32(0))
}
