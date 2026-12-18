// ============================================================================
// NOTICE: Full documentation, design decisions, and fix history for this file
// live in docs/client.md, section "death_test.odin"
// ============================================================================

package arena

import "../chemistry"
import "core:testing"

@(test)
a_body_falls_over_in_half_a_second_and_lies_until_two_and_a_half :: proc(t: ^testing.T) {
	for death in ([?]chemistry.Death{.None, .Soaked, .Blown, .Suffocated, .Burned}) {
		p := death_pose(death, 0)
		testing.expect(t, p.body && p.fall == 0 && p.melt == 0 && p.puddle == 0, "standing at the start")
		testing.expect(t, abs(death_pose(death, 0.25).fall - 0.5) < 1e-5, "half way over at a quarter of a second")
		testing.expect_value(t, death_pose(death, 0.5).fall, f32(1))
		testing.expect_value(t, death_pose(death, 2.0).fall, f32(1))
		testing.expect(t, death_pose(death, 2.4).body, "still there at 2.4 s")
		testing.expect(t, !death_pose(death, 2.6).body, "gone at 2.6 s")
		testing.expect_value(t, death_pose(death, 1).puddle, f32(0))
	}
}

@(test)
only_a_body_that_was_burned_is_on_fire_and_only_while_it_lies_there :: proc(t: ^testing.T) {
	testing.expect(t, death_pose(.Burned, 0).burning && death_pose(.Burned, 2.0).burning)
	testing.expect(t, !death_pose(.Burned, 2.6).burning, "out when the body is gone")
	for death in ([?]chemistry.Death{.None, .Soaked, .Melted, .Blown, .Suffocated}) {
		testing.expectf(t, !death_pose(death, 1).burning, "%v is not on fire", death)
	}
}

@(test)
a_melted_body_melts_where_it_stands_and_leaves_a_puddle_that_stays_four_seconds :: proc(t: ^testing.T) {
	p := death_pose(.Melted, 0)
	testing.expect(t, p.body && p.melt == 0 && p.puddle == 0 && p.fall == 0 && !p.burning, "whole at the start")
	half := death_pose(.Melted, 0.8)
	testing.expect(t, half.body && abs(half.melt - 0.5) < 1e-5 && abs(half.puddle - 0.5) < 1e-5, "half melted at 0.8 s")
	testing.expect(t, death_pose(.Melted, 1.5).body, "a body at 1.5 s")
	end := death_pose(.Melted, 1.7)
	testing.expect(t, !end.body && end.melt == 1 && end.puddle == 1, "no body after 1.6 s, all puddle")
	testing.expect(t, death_pose(.Melted, 3.9).puddle == 1, "the puddle stays")
	testing.expect(t, death_pose(.Melted, 4.1).puddle == 0, "and goes at 4 s")
	testing.expect_value(t, death_pose(.Melted, 0.8).fall, f32(0))
}

@(test)
a_time_before_the_start_is_the_start :: proc(t: ^testing.T) {
	testing.expect_value(t, death_pose(.Melted, -3), death_pose(.Melted, 0))
	testing.expect_value(t, death_pose(.None, -3), death_pose(.None, 0))
}

@(test)
the_ease_goes_from_nothing_to_all_and_is_slow_at_the_ends :: proc(t: ^testing.T) {
	testing.expect_value(t, ease01(0), f32(0))
	testing.expect_value(t, ease01(1), f32(1))
	testing.expect_value(t, ease01(0.5), f32(0.5))
	testing.expect(t, abs(ease01(0.25) - 0.15625) < 1e-6)
	testing.expect_value(t, ease01(-1), f32(0))
	testing.expect_value(t, ease01(4), f32(1))
}

@(test)
a_death_starts_where_the_player_stood_with_the_way_they_were_knocked_out :: proc(t: ^testing.T) {
	var := Player_View {
		id    = 2,
		hp    = 0,
		death = u8(chemistry.Death.Burned),
		pos   = {3, 0, -4},
		yaw   = 1.25,
	}
	fx: Death_Fx
	death_start(&fx, var)
	testing.expect(t, fx.active && fx.age == 0 && fx.death == .Burned && fx.pos == Vec3{3, 0, -4} && fx.yaw == 1.25)
	// A way that does not exist is the last there is, and not a number off the end of the table.
	var.death = 99
	death_start(&fx, var)
	testing.expect_value(t, fx.death, chemistry.Death.Suffocated)
	var.death = 0
	death_start(&fx, var)
	testing.expect_value(t, fx.death, chemistry.Death.None)
}

@(test)
a_death_goes_on_for_as_long_as_there_is_something_to_draw_and_then_ends :: proc(t: ^testing.T) {
	fx := Death_Fx {
		active = true,
		death  = .Burned,
	}
	for _ in 0 ..< 149 {
		death_step(&fx, 1.0 / 60)
	}
	testing.expect(t, fx.active, "a body that burned is there at 2.48 s")
	death_step(&fx, 0.1)
	testing.expect(t, !fx.active, "and not at 2.58")
	melted := Death_Fx {
		active = true,
		death  = .Melted,
	}
	for _ in 0 ..< 200 {
		death_step(&melted, 1.0 / 60)
	}
	testing.expect(t, melted.active, "a puddle is there at 3.3 s, after the body is gone")
	for _ in 0 ..< 50 {
		death_step(&melted, 1.0 / 60)
	}
	testing.expect(t, !melted.active, "and not at 4.2 s")
	idle := Death_Fx{}
	death_step(&idle, 5)
	testing.expect(t, !idle.active && idle.age == 0, "a death that is not going on stays so")
}
