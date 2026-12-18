// ============================================================================
// NOTICE: Full documentation, design decisions, and fix history for this file
// live in docs/client.md, section "burst_test.odin"
// ============================================================================

package chemistry

import "core:testing"

// A balloon of 100 ml of one compound, as poured at `at_c` degrees.
pure_mix :: proc(id: Id, at_c: f32 = 20) -> (m: Mixture) {
	mix_add(&m, id, 100, 1.0, at_c)
	return
}

@(test)
every_compound_on_its_own_becomes_what_its_page_says_it_should :: proc(t: ^testing.T) {
	cases := [?]struct {
		id:    Id,
		state: Balloon_State,
		kind:  Burst_Kind,
	}{
		{.Water, .Splash, .Splash_Regular},
		{.Acetic_Acid, .Splash, .Splash_Acidic},
		{.Ethanol, .Splash, .Splash_Exothermic},
		{.Sulfuric_Acid, .Splash, .Splash_Acidic},
		{.Dilute_Sulfuric_Acid, .Splash, .Splash_Acidic},
		{.Ethyl_Acetate, .Splash, .Splash_Regular},
		{.Diethyl_Ether, .Explode, .Blast_Push_Back},
		{.Ethylene, .Gas, .Gas_Burn},
		{.Sulfur_Dioxide, .Gas, .Gas_Toxic},
		{.Hydrogen, .Gas, .Gas_Burn},
		{.Oxygen, .Gas, .Gas_Smoke},
		{.Chlorine, .Gas, .Gas_Toxic},
		{.Ethyl_Hydrogen_Sulfate, .Splash, .Splash_Acidic},
		{.Acetaldehyde, .Explode, .Blast_Toxic},
		{.Ethane, .Gas, .Gas_Burn},
		{.Carbon_Dioxide, .Gas, .Gas_Toxic},
		{.Persulfate, .Splash, .Splash_Exothermic},
	}
	for c in cases {
		m := pure_mix(c.id)
		b := burst_of(&m)
		testing.expectf(t, b.state == c.state && b.kind == c.kind, "%v: got %v %v, want %v %v", c.id, b.state, b.kind, c.state, c.kind)
	}
	// Every compound is in the list: the table does not stop short of the pages.
	testing.expect_value(t, len(cases), len(Id) - 1)
}

@(test)
an_empty_balloon_is_a_plain_splash :: proc(t: ^testing.T) {
	m: Mixture
	testing.expect_value(t, burst_of(&m), PLAIN_BURST)
	testing.expect_value(t, mix_volatility(&m), f32(0))
	testing.expect_value(t, mix_boils_c(&m), f32(100))
	// And so is water, which is what a practice balloon and a bot's balloon hold.
	w := pure_mix(.Water)
	testing.expect_value(t, burst_of(&w), PLAIN_BURST)
}

@(test)
a_hot_enough_mixture_turns_to_gas_at_its_boiling_point :: proc(t: ^testing.T) {
	// Water boils at 100: below it is a splash, at it and over it is steam.
	cool := pure_mix(.Water, 99.9)
	testing.expect_value(t, balloon_state_of(&cool), Balloon_State.Splash)
	at := pure_mix(.Water, 100)
	testing.expect_value(t, balloon_state_of(&at), Balloon_State.Gas)
	over := pure_mix(.Water, 160)
	b := burst_of(&over)
	testing.expect_value(t, b.state, Balloon_State.Gas)
	testing.expect_value(t, b.kind, Burst_Kind.Gas_Smoke)
	// Ethanol boils at 78.4, and at 80 it is a gas that burns and not a liquid that splashes or blows.
	hot := pure_mix(.Ethanol, 80)
	b = burst_of(&hot)
	testing.expect_value(t, b.state, Balloon_State.Gas)
	testing.expect_value(t, b.kind, Burst_Kind.Gas_Burn)
	// Acetaldehyde boils at 20.2: a degree under it blows, and a degree over it is a gas.
	under := pure_mix(.Acetaldehyde, 20.1)
	testing.expect_value(t, balloon_state_of(&under), Balloon_State.Explode)
	past := pure_mix(.Acetaldehyde, 20.3)
	testing.expect_value(t, balloon_state_of(&past), Balloon_State.Gas)
}

@(test)
the_boiling_point_and_volatility_of_a_mixture_are_the_shares_of_its_compounds :: proc(t: ^testing.T) {
	m: Mixture
	mix_add(&m, .Diethyl_Ether, 30, 1.0, 20)
	mix_add(&m, .Water, 70, 1.0, 20)
	// 0.3 of 34.6 and 0.7 of 100.
	testing.expect(t, abs(mix_boils_c(&m) - 80.38) < 0.001, "the boiling point is 80.38")
	// Only the ether can be lit at 20 degrees: 0.3 of its 0.8.
	testing.expect(t, abs(mix_volatility(&m) - 0.24) < 0.0001, "the volatility is 0.24")
	// Water is never lit.
	w := pure_mix(.Water)
	testing.expect_value(t, mix_volatility(&w), f32(0))
	// A compound whose flash point is over the temperature gives off nothing that can be lit: acetic acid flashes at 39.
	a20 := pure_mix(.Acetic_Acid, 20)
	testing.expect_value(t, mix_volatility(&a20), f32(0))
	a40 := pure_mix(.Acetic_Acid, 40)
	testing.expect(t, abs(mix_volatility(&a40) - 0.2) < 0.0001, "at 40 degrees it can be lit, and is 0.2 unsafe")
	// A compound with no flash point is never lit, however hot.
	s := pure_mix(.Sulfuric_Acid, 300)
	testing.expect_value(t, mix_volatility(&s), f32(0))
}

@(test)
a_balloon_blows_when_volatile_enough_and_not_before :: proc(t: ^testing.T) {
	// The ether is 0.8 unsafe: at 70 percent of the volume it is 0.56, and at 50 percent 0.4.
	over: Mixture
	mix_add(&over, .Diethyl_Ether, 70, 1.0, 20)
	mix_add(&over, .Water, 30, 1.0, 20)
	testing.expect_value(t, balloon_state_of(&over), Balloon_State.Explode)
	under: Mixture
	mix_add(&under, .Diethyl_Ether, 50, 1.0, 20)
	mix_add(&under, .Water, 50, 1.0, 20)
	testing.expect_value(t, balloon_state_of(&under), Balloon_State.Splash)
	// Ethanol is 0.3 unsafe and cannot blow however much there is.
	e := pure_mix(.Ethanol)
	testing.expect_value(t, balloon_state_of(&e), Balloon_State.Splash)
	// And the threshold is the one written down.
	testing.expect_value(t, BALLOON_EXPLODE_AT, f32(0.5))
}

@(test)
the_kind_comes_from_the_harm_of_the_mixture :: proc(t: ^testing.T) {
	// Half ether and half water: the ether's drowsiness is no splash kind, so how it kills decides, and that is by fire.
	half: Mixture
	mix_add(&half, .Diethyl_Ether, 50, 1.0, 20)
	mix_add(&half, .Water, 50, 1.0, 20)
	b := burst_of(&half)
	testing.expect_value(t, b.state, Balloon_State.Splash)
	testing.expect_value(t, b.kind, Burst_Kind.Splash_Exothermic)
	// A little acid in water is under the share that gives a status, and the death is still the water's.
	weak: Mixture
	mix_add(&weak, .Sulfuric_Acid, 5, 1.0, 20)
	mix_add(&weak, .Water, 95, 1.0, 20)
	b = burst_of(&weak)
	testing.expect_value(t, b.kind, Burst_Kind.Splash_Regular)
	// Enough of it, and the acid decides.
	strong: Mixture
	mix_add(&strong, .Sulfuric_Acid, 40, 1.0, 20)
	mix_add(&strong, .Water, 60, 1.0, 20)
	b = burst_of(&strong)
	testing.expect_value(t, b.kind, Burst_Kind.Splash_Acidic)
	// Hot, the same mixture is a gas, and an acid gas is toxic.
	hot := strong
	hot.heat_c = 200
	b = burst_of(&hot)
	testing.expect_value(t, b.state, Balloon_State.Gas)
	testing.expect_value(t, b.kind, Burst_Kind.Gas_Toxic)
	// Ether in the air is a drowsy gas: confusing.
	ether := pure_mix(.Diethyl_Ether, 40)
	b = burst_of(&ether)
	testing.expect_value(t, b.state, Balloon_State.Gas)
	testing.expect_value(t, b.kind, Burst_Kind.Gas_Confuse)
	// Hydrogen kills by blowing, and as a splash that would be an impact: the kind for a state is from that state's list.
	testing.expect_value(t, burst_kind_of(&ether, .Splash), Burst_Kind.Splash_Exothermic)
	h := pure_mix(.Hydrogen)
	testing.expect_value(t, burst_kind_of(&h, .Splash), Burst_Kind.Splash_Exothermic)
	// Oxygen does nothing in particular, in any state.
	o := pure_mix(.Oxygen)
	testing.expect_value(t, burst_kind_of(&o, .Splash), Burst_Kind.Splash_Regular)
	testing.expect_value(t, burst_kind_of(&o, .Explode), Burst_Kind.Blast_Push_Back)
	testing.expect_value(t, burst_kind_of(&o, .Gas), Burst_Kind.Gas_Smoke)
	// The strongest status leads: sulfur dioxide's choking over a little burning.
	sd: Mixture
	mix_add(&sd, .Sulfur_Dioxide, 60, 1.0, 20)
	mix_add(&sd, .Ethylene, 40, 1.0, 20)
	testing.expect_value(t, burst_kind_of(&sd, .Gas), Burst_Kind.Gas_Toxic)
	// And the other way round.
	ed: Mixture
	mix_add(&ed, .Sulfur_Dioxide, 20, 1.0, 20)
	mix_add(&ed, .Ethylene, 80, 1.0, 20)
	testing.expect_value(t, burst_kind_of(&ed, .Gas), Burst_Kind.Gas_Burn)
}

@(test)
a_kind_belongs_to_the_state_it_is_listed_under :: proc(t: ^testing.T) {
	testing.expect_value(t, len(Burst_Kind), 15)
	testing.expect_value(t, len(Balloon_State), 3)
	testing.expect_value(t, burst_kind_state(.Splash_Regular), Balloon_State.Splash)
	testing.expect_value(t, burst_kind_state(.Splash_Endothermic), Balloon_State.Splash)
	testing.expect_value(t, burst_kind_state(.Blast_Push_Back), Balloon_State.Explode)
	testing.expect_value(t, burst_kind_state(.Blast_Freeze), Balloon_State.Explode)
	testing.expect_value(t, burst_kind_state(.Gas_Toxic), Balloon_State.Gas)
	testing.expect_value(t, burst_kind_state(.Gas_Confuse), Balloon_State.Gas)
	// Every compound alone, hot or not, gets a kind of its own state.
	for id in Id {
		if id == .None {
			continue
		}
		for temp in ([3]f32{20, 120, 400}) {
			m := pure_mix(id, temp)
			b := burst_of(&m)
			testing.expectf(t, burst_kind_state(b.kind) == b.state, "%v at %v: %v is not a kind of %v", id, temp, b.kind, b.state)
		}
	}
	// Each state and kind has a name, and no two kinds of one state share one.
	for s in Balloon_State {
		testing.expectf(t, len(balloon_state_name(s)) > 0, "state %v has a name", s)
	}
	for k in Burst_Kind {
		testing.expectf(t, len(burst_kind_name(k)) > 0, "kind %v has a name", k)
		for j in Burst_Kind {
			if j != k && burst_kind_state(j) == burst_kind_state(k) {
				testing.expectf(t, burst_kind_name(j) != burst_kind_name(k), "%v and %v have the same name", j, k)
			}
		}
	}
}

@(test)
every_status_gives_the_kind_the_table_says_in_every_state :: proc(t: ^testing.T) {
	// A status that means nothing in a state gives none, and the death is looked at instead.
	none := Burst_Kind(255)
	want := [Status][Balloon_State]Burst_Kind {
		.None      = {.Splash = none, .Explode = none, .Gas = none},
		.Burning   = {.Splash = .Splash_Exothermic, .Explode = none, .Gas = .Gas_Burn},
		.Corroding = {.Splash = .Splash_Acidic, .Explode = none, .Gas = .Gas_Toxic},
		.Choking   = {.Splash = none, .Explode = .Blast_Toxic, .Gas = .Gas_Toxic},
		.Drowsy    = {.Splash = none, .Explode = none, .Gas = .Gas_Confuse},
	}
	for status in Status {
		for state in Balloon_State {
			kind, found := kind_of_status(state, status)
			if want[status][state] == none {
				testing.expectf(t, !found, "%v in %v gives no kind, got %v", status, state, kind)
			} else {
				testing.expectf(t, found && kind == want[status][state], "%v in %v: got %v (found %v), want %v", status, state, kind, found, want[status][state])
			}
		}
	}
}

@(test)
every_death_gives_the_kind_the_table_says_in_every_state :: proc(t: ^testing.T) {
	none := Burst_Kind(255)
	want := [Death][Balloon_State]Burst_Kind {
		.None       = {.Splash = none, .Explode = none, .Gas = none},
		.Soaked     = {.Splash = none, .Explode = none, .Gas = none},
		.Melted     = {.Splash = .Splash_Acidic, .Explode = none, .Gas = none},
		.Burned     = {.Splash = .Splash_Exothermic, .Explode = none, .Gas = .Gas_Burn},
		.Blown      = {.Splash = .Splash_Impact, .Explode = none, .Gas = none},
		.Suffocated = {.Splash = none, .Explode = .Blast_Toxic, .Gas = .Gas_Toxic},
	}
	for death in Death {
		for state in Balloon_State {
			kind, found := kind_of_death(state, death)
			if want[death][state] == none {
				testing.expectf(t, !found, "%v in %v gives no kind, got %v", death, state, kind)
			} else {
				testing.expectf(t, found && kind == want[death][state], "%v in %v: got %v (found %v), want %v", death, state, kind, found, want[death][state])
			}
		}
	}
}

@(test)
the_names_on_the_screen_are_the_ones_written_down :: proc(t: ^testing.T) {
	testing.expect_value(t, balloon_state_name(.Splash), "splash")
	testing.expect_value(t, balloon_state_name(.Explode), "blast")
	testing.expect_value(t, balloon_state_name(.Gas), "gas")
	names := [Burst_Kind]string {
		.Splash_Regular     = "regular",
		.Splash_Acidic      = "acidic",
		.Splash_Impact      = "impact",
		.Splash_Exothermic  = "exothermic",
		.Splash_Endothermic = "endothermic",
		.Blast_Push_Back    = "push back",
		.Blast_Toxic        = "toxic",
		.Blast_Smother      = "smothering",
		.Blast_Freeze       = "freezing",
		.Gas_Toxic          = "toxic",
		.Gas_Smoke          = "smoke",
		.Gas_Freeze         = "freezing",
		.Gas_Burn           = "burning",
		.Gas_Flood          = "flood",
		.Gas_Confuse        = "confusing",
	}
	for kind in Burst_Kind {
		testing.expectf(t, burst_kind_name(kind) == names[kind], "%v is called %q, want %q", kind, burst_kind_name(kind), names[kind])
	}
}

@(test)
an_emptied_balloon_that_was_hot_is_still_nothing_in_particular :: proc(t: ^testing.T) {
	m: Mixture
	m.heat_c = 150
	testing.expect_value(t, balloon_state_of(&m), Balloon_State.Splash)
	testing.expect_value(t, burst_of(&m), PLAIN_BURST)
}

@(test)
a_compound_can_be_lit_at_its_flash_point_and_not_below_it :: proc(t: ^testing.T) {
	// Acetic acid flashes at 39 degrees and is 0.2 unsafe.
	below := pure_mix(.Acetic_Acid, 38.9)
	testing.expect_value(t, mix_volatility(&below), f32(0))
	at := pure_mix(.Acetic_Acid, 39)
	testing.expect(t, abs(mix_volatility(&at) - 0.2) < 0.0001, "at its flash point it can be lit")
}

@(test)
the_harm_in_a_throw_is_what_the_pages_say_for_each_compound_on_its_own :: proc(t: ^testing.T) {
	water := pure_mix(.Water)
	testing.expect_value(t, throw_harm_of(&water), PLAIN_HARM)
	testing.expect_value(t, PLAIN_HARM, Throw_Harm{damage = 20, death = u8(Death.Soaked)})
	// Sulfuric acid: 70 hit points, corroding at 0.6 for 6 seconds. It cannot be lit, so it is not volatile.
	acid := pure_mix(.Sulfuric_Acid)
	harm := throw_harm_of(&acid)
	testing.expect_value(t, harm.damage, u8(70))
	testing.expect_value(t, harm.volatility_q, u8(0))
	testing.expect_value(t, harm.statuses[0], Throw_Status{.Corroding, 153, 60})
	testing.expect_value(t, harm.statuses[1], Throw_Status{})
	testing.expect_value(t, harm.death, u8(Death.Melted)) // an acid melts the player it knocks out
	// Ether: 45, drowsy at 0.6 for 6 seconds, and 0.8 volatile.
	ether := pure_mix(.Diethyl_Ether)
	harm = throw_harm_of(&ether)
	testing.expect_value(t, harm.damage, u8(45))
	testing.expect_value(t, harm.volatility_q, u8(204))
	testing.expect_value(t, harm.statuses[0], Throw_Status{.Drowsy, 153, 60})
	testing.expect_value(t, harm.death, u8(Death.Burned))
	// Chlorine: 65, choking at 0.8 for 6 seconds.
	cl := pure_mix(.Chlorine)
	harm = throw_harm_of(&cl)
	testing.expect_value(t, harm.damage, u8(65))
	testing.expect_value(t, harm.statuses[0], Throw_Status{.Choking, 204, 60})
	// Ethylene: 35, burning at 0.5 for 4 seconds, and 0.7 volatile at 20 degrees.
	ethylene := pure_mix(.Ethylene)
	harm = throw_harm_of(&ethylene)
	testing.expect_value(t, harm.damage, u8(35))
	testing.expect_value(t, harm.volatility_q, u8(179))
	testing.expect_value(t, harm.statuses[0], Throw_Status{.Burning, 128, 40})
}

@(test)
the_harm_in_a_throw_follows_the_mixture_and_holds_two_statuses_at_most :: proc(t: ^testing.T) {
	// Half acid and half water: half of 70 and half of 20, and the acid's status at the share it has.
	m: Mixture
	mix_add(&m, .Sulfuric_Acid, 50, 1.0, 20)
	mix_add(&m, .Water, 50, 1.0, 20)
	harm := throw_harm_of(&m)
	testing.expect_value(t, harm.damage, u8(45))
	testing.expect_value(t, harm.statuses[0].status, Status.Corroding)
	testing.expect(t, harm.statuses[0].power_q > 0 && harm.statuses[0].power_q <= 153, "corroding is no stronger than the acid alone")
	// Three compounds with a status each: two of the statuses go in.
	three: Mixture
	mix_add(&three, .Sulfur_Dioxide, 40, 1.0, 20)
	mix_add(&three, .Ethylene, 30, 1.0, 20)
	mix_add(&three, .Diethyl_Ether, 30, 1.0, 20)
	h3 := throw_harm_of(&three)
	count := 0
	for s in h3.statuses {
		if s.status != .None {
			count += 1
		}
	}
	testing.expect_value(t, count, 2)
	// An empty balloon does nothing.
	empty: Mixture
	testing.expect_value(t, throw_harm_of(&empty), Throw_Harm{})
	// Every status of every compound alone is one that the world has a kind for, and a time and a power that go in a byte.
	for id in Id {
		if id == .None {
			continue
		}
		m1 := pure_mix(id)
		h := throw_harm_of(&m1)
		for s in h.statuses {
			if s.status != .None {
				testing.expectf(t, s.power_q > 0 && s.tenths > 0 && int(s.status) <= 4, "%v: %v", id, s)
			}
		}
	}
}

@(test)
a_status_has_a_bit_and_a_name :: proc(t: ^testing.T) {
	testing.expect_value(t, status_bit(.None), u8(0))
	testing.expect_value(t, status_bit(.Burning), u8(1))
	testing.expect_value(t, status_bit(.Corroding), u8(2))
	testing.expect_value(t, status_bit(.Choking), u8(4))
	testing.expect_value(t, status_bit(.Drowsy), u8(8))
	testing.expect_value(t, status_name(.None), "")
	testing.expect_value(t, status_name(.Burning), "burning")
	testing.expect_value(t, status_name(.Corroding), "corroding")
	testing.expect_value(t, status_name(.Choking), "choking")
	testing.expect_value(t, status_name(.Drowsy), "drowsy")
}
