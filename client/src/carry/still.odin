// ============================================================================
// NOTICE: Full documentation, design decisions, and fix history for this file
// live in docs/client.md, section "still.odin"
// ============================================================================

package carry

import "../chemistry"
import "../lab"
import "core:math"

// The water still. Water is poured into its boiler, and a run in two stages turns it into distilled or ultra pure
// water: first the heat is held in a band until the water boils steadily, then the receiver is switched to catch the
// clean middle of what comes over. Every number here is a first guess.

BOILER_CAPACITY :: f32(1000) // ml
BOILER_MIN :: f32(50) // less than this is not worth a run
STILL_CAPTURE_PAD :: f32(0.02) // how far outside the funnel a falling drop still goes in
STILL_POUR_NEAR :: f32(0.95) // the player must stand this close to the funnel, over the floor, for a pour to get there

HEAT_START :: f32(0.1) // where the needle of the heat starts, of 0 to 1
HEAT_RISE :: f32(0.45) // how fast it climbs a second while the heat is pressed
HEAT_FALL :: f32(0.3) // and falls while it is not
HEAT_DRIFT :: f32(0.14) // the most that the flame wanders by, a second
BAND_LOW :: f32(0.55) // the steady boil is between these
BAND_HIGH :: f32(0.75)
HEAT_NEED :: f32(6) // seconds in the band before the water starts to come over

CUT_SECONDS :: f32(12) // the seconds it takes the whole boiler to come over
HEADS_LEAST :: f32(0.18) // the share of the run where the low boiling part ends, at least, and how much later at most
HEADS_SPAN :: f32(0.12)
TAILS_LEAST :: f32(0.70) // the share where the heavy part starts
TAILS_SPAN :: f32(0.12)
VAPOR_COLD :: f32(70) // what the vapor reads at the start and at the end of a run, in degrees
VAPOR_HOT :: f32(112)
BOIL_OVER_WEIGHT :: f32(0.5) // how much the time spent boiling over counts against the purity
PURITY_WORST :: f32(0.5) // what a run that caught anything gives at worst: the foot of the distilled band

Still_Stage :: enum u8 {
	Idle, // the boiler takes water
	Heating, // the heat is being brought to a steady boil
	Cutting, // it is coming over, and the receiver is switched
}

// What a run left in the receiver. No millilitres is nothing caught.
Still_Result :: struct {
	ml:     f32,
	purity: f32,
}

Still :: struct {
	boiler_ml:     f32,
	boiler_purity: f32,
	tank:          chemistry.Mixture, // what was caught, which a vessel is filled from at the spout
	stage:         Still_Stage,
	heat:          f32, // the needle
	clock:         f32, // seconds of the heating stage, which the wandering of the flame goes by
	held:          f32, // seconds in the band
	over:          f32, // seconds above it
	phase:         f32, // of the wandering of this run
	load_ml:       f32, // what was in the boiler when it started to come over
	feed_purity:   f32,
	ran:           f32, // how much of the run is done, 0 to 1
	collecting:    bool, // the receiver is under the condenser, and not the waste
	clean_ml:      f32, // caught from the middle
	dirty_ml:      f32, // caught from before and after it
	heads_end:     f32, // where the middle of this run starts and ends, as shares of it
	tails_start:   f32,
	runs:          u32, // how many runs have started, which picks how the next goes
	flow_acc:      f32, // liquid let out of the spout and not yet made into drops
	refused:       f32, // seconds until a refusal may be told again
	aimed:         bool, // the crosshair is on the still, and nothing nearer
	aimed_t:       f32,
	near:          bool, // the player stands close enough to pour into the funnel
	at:            lab.Placement, // where the still stands. It carries what is in it with it when it is moved
	standing:      bool, // whether it stands at all. A still that is picked up takes nothing in and gives nothing out
}

still_init :: proc(s: ^Still) {
	s^ = {
		at       = lab.STILL_START,
		standing = true,
	}
}

still_sync :: proc(s: ^Still, placed: ^lab.Placed) {
	pl, found := lab.placed_find(placed, .Still)
	s.standing = found
	if found {
		s.at = pl
	}
}

still_update :: proc(s: ^Still, dt: f32) {
	s.refused = max(s.refused - dt, 0)
}

// ---- A run ----

still_can_start :: proc(s: ^Still) -> bool {
	return s.stage == .Idle && s.standing && s.boiler_ml >= BOILER_MIN && ml_of(&s.tank) <= 0
}

// A number from 0 to 1 that looks arbitrary and is the same every time for the same `n`.
still_fraction :: proc(n: u32) -> f32 {
	h := (n + 1) * 2654435761
	return f32((h >> 12) & 0xffff) / 65535
}

still_start :: proc(s: ^Still) -> bool {
	if !still_can_start(s) {
		return false
	}
	s.runs += 1
	s.stage = .Heating
	s.heat = HEAT_START
	s.clock, s.held, s.over, s.ran = 0, 0, 0, 0
	s.clean_ml, s.dirty_ml = 0, 0
	s.collecting = false
	s.phase = still_fraction(s.runs * 3) * math.TAU
	s.heads_end = HEADS_LEAST + HEADS_SPAN * still_fraction(s.runs * 3 + 1)
	s.tails_start = TAILS_LEAST + TAILS_SPAN * still_fraction(s.runs * 3 + 2)
	return true
}

// How fast the flame is wandering up or down now.
still_drift :: proc(s: ^Still) -> f32 {
	return HEAT_DRIFT * (0.6 * math.sin(1.7 * s.clock + s.phase) + 0.4 * math.sin(3.9 * s.clock + 2 * s.phase))
}

still_in_band :: proc(s: ^Still) -> bool {
	return s.heat >= BAND_LOW && s.heat <= BAND_HIGH
}

// A frame of the first stage: the needle climbs while the heat is pressed and falls while it is not, and wanders. Time
// in the band brings the water to a steady boil, and then it starts to come over. Time above the band is boiling over.
still_heat_step :: proc(s: ^Still, pressed: bool, dt: f32) {
	if s.stage != .Heating {
		return
	}
	s.clock += dt
	push := pressed ? HEAT_RISE : -HEAT_FALL
	s.heat = clamp(s.heat + (push + still_drift(s)) * dt, 0, 1)
	switch {
	case s.heat > BAND_HIGH:
		s.over += dt
	case s.heat >= BAND_LOW:
		s.held += dt
	}
	if s.held >= HEAT_NEED {
		s.stage = .Cutting
		s.load_ml = s.boiler_ml
		s.feed_purity = s.boiler_purity
	}
}

// What the thermometer in the vapor reads: it climbs while the low boiling part comes over, stands at the boiling point
// of water through the middle, and climbs again for the heavy part.
still_vapor :: proc(s: ^Still) -> f32 {
	switch {
	case s.ran < s.heads_end:
		return VAPOR_COLD + (100 - VAPOR_COLD) * s.ran / s.heads_end
	case s.ran <= s.tails_start:
		return 100
	}
	return 100 + (VAPOR_HOT - 100) * (s.ran - s.tails_start) / (1 - s.tails_start)
}

// Swings the receiver: to catch, or back to the waste.
still_switch :: proc(s: ^Still) {
	if s.stage == .Cutting {
		s.collecting = !s.collecting
	}
}

// What the water that has been caught would be, by the share of it that was not from the middle and by how much of the
// heating was spent boiling over. It is never worse than what went in, and never below distilled.
still_purity :: proc(s: ^Still) -> f32 {
	caught := s.clean_ml + s.dirty_ml
	if caught <= 0 {
		return 0
	}
	heating := s.held + s.over
	bumped := heating > 0 ? s.over / heating : 0
	p := 1 - s.dirty_ml / caught - BOIL_OVER_WEIGHT * bumped
	return max(clamp(p, PURITY_WORST, 1), s.feed_purity)
}

still_finish :: proc(s: ^Still) -> (result: Still_Result) {
	ml := s.clean_ml + s.dirty_ml
	if ml >= 1 {
		purity := still_purity(s)
		chemistry.mix_add(&s.tank, .Water, ml, purity, ROOM_C)
		result = {ml, purity}
	}
	s.stage = .Idle
	s.collecting = false
	s.clean_ml, s.dirty_ml = 0, 0
	if s.boiler_ml < 1 {
		s.boiler_ml, s.boiler_purity = 0, 0
	}
	return
}

// A frame of the second stage. A share of the boiler comes over, into the receiver if it is switched there and down the
// waste if not. `done` is that the run ended in this frame.
still_cut_step :: proc(s: ^Still, dt: f32) -> (done: bool, result: Still_Result) {
	if s.stage != .Cutting {
		return
	}
	next := min(s.ran + dt / CUT_SECONDS, 1)
	step := next - s.ran
	// A frame can straddle an end of the middle, so the part of it that is inside is worked out and not guessed.
	middle := max(min(next, s.tails_start) - max(s.ran, s.heads_end), 0)
	s.ran = next
	take := min(step * s.load_ml, s.boiler_ml)
	s.boiler_ml -= take
	if s.collecting && step > 0 {
		share := clamp(middle / step, 0, 1)
		s.clean_ml += take * share
		s.dirty_ml += take * (1 - share)
	}
	if s.ran >= 1 - 1e-4 {
		return true, still_finish(s)
	}
	return
}

// Stops a run where it is. What was caught goes to the receiver, and what has not come over stays in the boiler.
still_stop :: proc(s: ^Still) -> Still_Result {
	switch s.stage {
	case .Cutting:
		return still_finish(s)
	case .Heating:
		s.stage = .Idle
	case .Idle:
	}
	return {}
}

// ---- Water in ----

// Puts water into the boiler. False, with nothing changed, for anything that is not water.
still_take_drop :: proc(s: ^Still, compound: u16, ml, purity: f32) -> bool {
	if chemistry.Id(compound) != .Water {
		return false
	}
	take := min(ml, BOILER_CAPACITY - s.boiler_ml)
	if take > 0 {
		s.boiler_purity = (s.boiler_purity * s.boiler_ml + purity * take) / (s.boiler_ml + take)
		s.boiler_ml += take
	}
	return true
}

// Lets the boiler take the drops that have fallen into the funnel. Anything that is not water is turned away, and the
// compound of it is given back to be told, once in a while.
still_capture :: proc(st: ^Stream, s: ^Still) -> (refused: u16) {
	if s.stage != .Idle || !s.standing {
		return 0
	}
	reach := lab.STILL_FUNNEL_RADIUS + STILL_CAPTURE_PAD
	mouth := lab.STILL_MOUTH
	for i := st.sim.count - 1; i >= 0; i -= 1 {
		w := lab.station_to_start(s.at, stream_position(st, i))
		dx, dz := w.x - mouth.x, w.z - mouth.z
		if dx * dx + dz * dz > reach * reach {
			continue
		}
		if w.y < mouth.y - 0.09 || w.y > mouth.y + lab.STILL_CAPTURE_ABOVE {
			continue
		}
		if !still_take_drop(s, st.compound[i], st.ml[i], st.purity[i]) && s.refused <= 0 {
			refused = st.compound[i]
			s.refused = REFUSED_GAP
		}
		stream_remove(st, i)
	}
	return
}

still_aim :: proc(s: ^Still, props: ^Props, v: View) -> bool {
	// The still is worked out as it is made, so the line of sight is turned back to there.
	eye, dir := lab.station_to_start(s.at, v.eye), lab.station_dir_to_start(s.at, -v.back)
	t, hit := ray_box(eye, dir, lab.STILL_AIM_LOW, lab.STILL_AIM_HIGH)
	s.aimed_t = t
	s.aimed = hit && s.standing && t <= REACH && (props.aimed == -1 || t < props.aimed_t)
	// Where the player stands, and not where the held vessel is, which moves as it tips and would take the offer back
	// in the middle of a pour.
	m := lab.still_mouth_at(s.at)
	dx, dz := v.eye.x - m.x, v.eye.z - m.z
	s.near = dx * dx + dz * dz <= STILL_POUR_NEAR * STILL_POUR_NEAR
	return s.aimed
}

// A pour is offered only from close by: the box that the liquid in the air is worked out in reaches a little over half
// a metre from the lip, and a drop cannot leave it, so from a step back it would all fall short.
still_pour_ready :: proc(s: ^Still, props: ^Props) -> bool {
	return props.held != -1 && s.aimed && s.near && s.stage == .Idle && pour_target(props) == -1
}

still_run_ready :: proc(s: ^Still, props: ^Props) -> bool {
	return props.held == -1 && s.aimed && still_can_start(s)
}

// Where a pour into the boiler is aimed.
still_mouth :: proc(s: ^Still) -> Vec3 {
	return lab.still_mouth_at(s.at) + Vec3{0, 0.03, 0}
}

// ---- The spout ----

still_spout_under :: proc(s: ^Still, props: ^Props) -> bool {
	return spout_under(&s.tank, s.standing, lab.still_spout_at(s.at), props)
}

still_rest_under :: proc(s: ^Still, props: ^Props) -> int {
	return spout_rest(&s.tank, s.standing, lab.still_spout_at(s.at), lab.STILL_TRAY_RADIUS, props)
}

still_flow :: proc(s: ^Still, st: ^Stream, l: ^lab.Layout, dt: f32, mouth: Vec3, speed: f32) -> bool {
	return spout_flow(&s.tank, &s.flow_acc, st, l, dt, lab.still_spout_at(s.at), mouth, speed)
}

// What the band of a purity of water is called.
water_grade :: proc(purity: f32) -> string {
	if form, found := chemistry.form_of(.Water, purity); found {
		switch form.id {
		case "distilled":
			return "distilled"
		case "ultra_pure":
			return "ultra pure"
		}
	}
	return "sink"
}
