// ============================================================================
// NOTICE: Full documentation, design decisions, and fix history for this file
// live in docs/client.md, section "burst.odin"
// ============================================================================

package chemistry

// What a balloon becomes when it lands. A balloon splashes, explodes or turns to gas, and the mixture in it decides
// which: the volatility and the boiling point of the mixture decide the state, and the harm of its compounds
// decides the kind. This is the locked design in docs/DESIGN.md. The numbers here are first guesses, and so is
// which harm makes which kind.

Balloon_State :: enum u8 {
	Splash,
	Explode,
	Gas,
}

// The kinds of every state, one after the other, so a kind says its state by where it is: the splash kinds are the
// first five, the exploder kinds the next four and the gas kinds the last six. The wire carries a state and a
// kind, and the simulation checks that they belong together (`BURST_KIND_FIRST`).
Burst_Kind :: enum u8 {
	// Splash
	Splash_Regular,
	Splash_Acidic, // melts the player on death
	Splash_Impact,
	Splash_Exothermic, // sets the player on fire, like a Molotov
	Splash_Endothermic, // freezes
	// Explode
	Blast_Push_Back,
	Blast_Toxic, // leaves fumes
	Blast_Smother, // strips the oxygen away
	Blast_Freeze,
	// Gas
	Gas_Toxic,
	Gas_Smoke,
	Gas_Freeze,
	Gas_Burn,
	Gas_Flood, // makes a flood
	Gas_Confuse,
}

BURST_KIND_FIRST :: [Balloon_State]Burst_Kind{.Splash = .Splash_Regular, .Explode = .Blast_Push_Back, .Gas = .Gas_Toxic}

// What a balloon will do when it lands.
Burst :: struct {
	state: Balloon_State,
	kind:  Burst_Kind,
}

// The balloon of nothing in particular: a splash of water, which is what a practice balloon and a bot's balloon are.
PLAIN_BURST :: Burst{.Splash, .Splash_Regular}

BALLOON_EXPLODE_AT :: f32(0.5) // a mixture at least this volatile explodes where it lands

// The part of a compound that goes off when it is lit, as a share of itself: how unsafe it is, if it gives off a vapour
// that can be lit at `at_c` degrees, which is when its flash point is at or below that, and none if it does not.
// A flash point of -1 is the pages' way of saying that there is none.
compound_volatility :: proc(c: ^Compound, at_c: f32) -> f32 {
	if c.flash_c == -1 || c.flash_c > at_c {
		return 0
	}
	return c.unsafe
}

// The volatility of a mixture, from 0 to 1: the volatility of each compound, by its share of the volume, at the
// mixture's temperature. An empty mixture is 0.
mix_volatility :: proc(m: ^Mixture) -> f32 {
	total := mix_volume(m)
	if total <= 0 {
		return 0
	}
	v := f32(0)
	for i in 0 ..< m.count {
		v += m.items[i].ml / total * compound_volatility(compound_of(m.items[i].compound), m.heat_c)
	}
	return v
}

// The boiling point of a mixture in degrees: the boiling points of the compounds, by their share of the volume. An
// empty mixture has none, and is reported as the boiling point of water.
mix_boils_c :: proc(m: ^Mixture) -> f32 {
	total := mix_volume(m)
	if total <= 0 {
		return 100
	}
	b := f32(0)
	for i in 0 ..< m.count {
		b += m.items[i].ml / total * compound_of(m.items[i].compound).boils_c
	}
	return b
}

// The state of a balloon of this mixture: a gas if the mixture is at or over its boiling point, an explosion if it
// is volatile enough (`BALLOON_EXPLODE_AT`), and a splash if neither. A gas is checked first, because a mixture
// that is boiling is not a liquid to splash or to explode.
balloon_state_of :: proc(m: ^Mixture) -> Balloon_State {
	switch {
	case mix_volume(m) <= 0:
		return .Splash
	case m.heat_c >= mix_boils_c(m):
		return .Gas
	case mix_volatility(m) >= BALLOON_EXPLODE_AT:
		return .Explode
	}
	return .Splash
}

// The kind that a status gives a balloon in this state, if it gives one: what it does to the player says what the
// balloon is. A status that means nothing in this state gives none.
kind_of_status :: proc(state: Balloon_State, status: Status) -> (kind: Burst_Kind, found: bool) {
	switch state {
	case .Splash:
		#partial switch status {
		case .Corroding:
			return .Splash_Acidic, true
		case .Burning:
			return .Splash_Exothermic, true
		}
	case .Explode:
		#partial switch status {
		case .Choking:
			return .Blast_Toxic, true
		}
	case .Gas:
		#partial switch status {
		case .Choking, .Corroding:
			return .Gas_Toxic, true
		case .Burning:
			return .Gas_Burn, true
		case .Drowsy:
			return .Gas_Confuse, true
		}
	}
	return
}

// The same for how the mixture kills, which is what is left when no status says anything.
kind_of_death :: proc(state: Balloon_State, death: Death) -> (kind: Burst_Kind, found: bool) {
	switch state {
	case .Splash:
		#partial switch death {
		case .Melted:
			return .Splash_Acidic, true
		case .Burned:
			return .Splash_Exothermic, true
		case .Blown:
			return .Splash_Impact, true
		}
	case .Explode:
		#partial switch death {
		case .Suffocated:
			return .Blast_Toxic, true
		}
	case .Gas:
		#partial switch death {
		case .Suffocated:
			return .Gas_Toxic, true
		case .Burned:
			return .Gas_Burn, true
		}
	}
	return
}

// The kind of a balloon of this mixture in this state, from its harm: the strongest status it carries comes first,
// and when that says nothing for this state, how it kills does, and when that says nothing the state's plain kind.
// Some kinds are not reachable yet, because no compound's harm is cold, or a flood, or takes the oxygen away: the
// endothermic splash, the smothering and the freezing blast, and the freezing and flooding gas.
burst_kind_of :: proc(m: ^Mixture, state: Balloon_State) -> Burst_Kind {
	harm := harm_of(m)
	lead := Status.None
	power := f32(0)
	for k in 0 ..< harm.count {
		if harm.statuses[k].power > power {
			lead, power = harm.statuses[k].status, harm.statuses[k].power
		}
	}
	if kind, found := kind_of_status(state, lead); found {
		return kind
	}
	if kind, found := kind_of_death(state, harm.death); found {
		return kind
	}
	switch state {
	case .Splash:
		return .Splash_Regular
	case .Explode:
		return .Blast_Push_Back
	case .Gas:
		return .Gas_Smoke
	}
	return .Splash_Regular
}

// What a balloon of this mixture does when it lands.
burst_of :: proc(m: ^Mixture) -> Burst {
	state := balloon_state_of(m)
	return {state, burst_kind_of(m, state)}
}

// Which state a kind belongs to.
burst_kind_state :: proc(kind: Burst_Kind) -> Balloon_State {
	first := BURST_KIND_FIRST
	state := Balloon_State.Splash
	for s in Balloon_State {
		if kind >= first[s] {
			state = s
		}
	}
	return state
}

balloon_state_name :: proc(state: Balloon_State) -> string {
	switch state {
	case .Splash:
		return "splash"
	case .Explode:
		return "blast"
	case .Gas:
		return "gas"
	}
	return ""
}

burst_kind_name :: proc(kind: Burst_Kind) -> string {
	switch kind {
	case .Splash_Regular:
		return "regular"
	case .Splash_Acidic:
		return "acidic"
	case .Splash_Impact:
		return "impact"
	case .Splash_Exothermic:
		return "exothermic"
	case .Splash_Endothermic:
		return "endothermic"
	case .Blast_Push_Back:
		return "push back"
	case .Blast_Toxic:
		return "toxic"
	case .Blast_Smother:
		return "smothering"
	case .Blast_Freeze:
		return "freezing"
	case .Gas_Toxic:
		return "toxic"
	case .Gas_Smoke:
		return "smoke"
	case .Gas_Freeze:
		return "freezing"
	case .Gas_Burn:
		return "burning"
	case .Gas_Flood:
		return "flood"
	case .Gas_Confuse:
		return "confusing"
	}
	return ""
}

// A status as it goes in a throw: which one, how strong from 0 to 255 for 0 to 1, and how long in tenths of a second.
Throw_Status :: struct {
	status:  Status,
	power_q: u8,
	tenths:  u8,
}

// What a balloon does to the player it bursts on, as the throw carries it to the world, which has no table of the
// compounds: the hit points at a point blank, the volatility from 0 to 255 for 0 to 1, and the statuses.
Throw_Harm :: struct {
	damage:       u8,
	volatility_q: u8,
	death:        u8, // how it kills, a `Death` as a number: 0 none in particular, 1 soaked, 2 melted, 3 burned, 4 blown, 5 suffocated
	statuses:     [MAX_STATUSES]Throw_Status,
}

// The harm of a balloon of water, which is a practice balloon and a bot's balloon: 20 hit points, a soaking for a death,
// and nothing else.
PLAIN_HARM :: Throw_Harm{damage = 20, death = u8(Death.Soaked)}

// What a balloon of this mixture does to a player, from the harm of its compounds (`harm_of`) and its volatility.
throw_harm_of :: proc(m: ^Mixture) -> Throw_Harm {
	harm := harm_of(m)
	out := Throw_Harm {
		damage       = u8(clamp(harm.damage + 0.5, 0, 255)),
		volatility_q = u8(clamp(mix_volatility(m) * 255 + 0.5, 0, 255)),
		death        = u8(harm.death),
	}
	for k in 0 ..< harm.count { // `harm_of` holds at most `MAX_STATUSES`
		hit := harm.statuses[k]
		out.statuses[k] = {hit.status, u8(clamp(hit.power * 255 + 0.5, 0, 255)), u8(clamp(hit.seconds * 10 + 0.5, 0, 255))}
	}
	return out
}

// The bit of a status in the set of them that the world reports for a player, and 0 for none: a shift of an eight bit
// number by 255 is nothing in Odin, and that is what none, taking one from 0, comes to.
status_bit :: proc(status: Status) -> u8 {
	return 1 << (u8(status) - 1)
}

status_name :: proc(status: Status) -> string {
	switch status {
	case .None:
		return ""
	case .Burning:
		return "burning"
	case .Corroding:
		return "corroding"
	case .Choking:
		return "choking"
	case .Drowsy:
		return "drowsy"
	}
	return ""
}
