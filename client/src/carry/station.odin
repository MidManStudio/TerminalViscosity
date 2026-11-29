// ============================================================================
// NOTICE: Full documentation, design decisions, and fix history for this file
// live in docs/client.md, section "station.odin"
// ============================================================================

package carry

import "../chemistry"
import "../inventory"
import "../lab"

STOCK_COUNT :: 4 // the chemicals the lab starts with: water, acetic acid, ethanol and sulfuric acid, numbers 1 to 4
WALL_FIRST :: 2 // the number of the chemical in the first tap of the bottle wall: water is not on it, the sink has that
DISPENSER_FLOW :: f32(110) // ml a second out of a nozzle
TAP_ASSIST :: f32(0.5) // how far sideways a held vessel may be from a nozzle, and the stream still finds its mouth
NOZZLE_NEAR :: f32(-0.35) // the top of the vessel may be this far over the tip, at most
NOZZLE_FAR :: f32(0.9) // and at most this far under it

// One tap. `unlocked` is the hook for progression: a locked tap gives nothing. A tap that holds no
// compound is locked.
Dispenser :: struct {
	compound: u16,
	unlocked: bool,
}

// The taps of the lab: those of the bottle wall, a tap for each of the chemicals the lab starts with
// except water, in the order of their numbers, and the taps after those locked, with nothing in
// them; and then the faucet of the sink, which gives water.
Station :: struct {
	items:         [lab.TAP_COUNT]Dispenser,
	flow_acc:      f32, // liquid let out and not yet made into drops, in ml
	sink_at:       lab.Placement, // where the sink stands, with the faucet
	sink_standing: bool, // whether it stands at all. With it picked up there is no faucet to fill from
}

// The taps as the lab starts: those of the wall as it starts, and the faucet.
station_init :: proc(st: ^Station) {
	st^ = {}
	wall: inventory.Container
	wall_default(&wall)
	station_sync(st, &wall)
	st.items[lab.SINK_TAP] = {compound = u16(chemistry.Id.Water), unlocked = true}
	st.sink_at, st.sink_standing = lab.SINK_START, true
}

// Takes where the sink stands, or that it does not stand, from the stations of the lab.
station_sink_sync :: proc(st: ^Station, placed: ^lab.Placed) {
	pl, found := lab.placed_find(placed, .Sink)
	st.sink_standing = found
	if found {
		st.sink_at = pl
	}
}

// Where the tip of tap `i` is, with the faucet where the sink stands.
station_nozzle :: proc(st: ^Station, i: int) -> Vec3 {
	if i == lab.SINK_TAP {
		return lab.sink_nozzle_at(st.sink_at)
	}
	return lab.tap_nozzle(i)
}

// The color of the bottle above each mount of the wall as it starts, from the liquid it holds, and which mounts
// have a dispenser. A mount with none has a grey color that is not used.
station_colors :: proc() -> [lab.DISPENSER_COUNT][4]u8 {
	wall: inventory.Container
	wall_default(&wall)
	colors, _ := wall_look(&wall)
	return colors
}

// The tap the held vessel is near enough to be filled from, or -1: one of the bottle wall, or the
// faucet of the sink. The vessel is upright and has room, within half a metre of the nozzle
// sideways, and not too far over or under the tip. The stream is aimed into its mouth, so it need
// not be exactly under the nozzle. When two taps are near, the nearer is the one.
dispenser_under :: proc(st: ^Station, props: ^Props) -> int {
	if props.held == -1 {
		return -1
	}
	pr := props.items[props.held]
	if pr.tilt > 0.2 || ml_of(&pr.mix) >= capacity_ml(pr.kind) - 0.5 {
		return -1
	}
	d := kind_dims(pr.kind)
	best := -1
	best_dist := f32(1e9)
	for i in 0 ..< lab.TAP_COUNT {
		if i == lab.SINK_TAP && !st.sink_standing {
			continue
		}
		n := station_nozzle(st, i)
		dx, dz := pr.pos.x - n.x, pr.pos.z - n.z
		dist := dx * dx + dz * dz
		if dist > TAP_ASSIST * TAP_ASSIST {
			continue
		}
		gap := n.y - (pr.pos.y + d.height)
		if gap < NOZZLE_NEAR || gap > NOZZLE_FAR {
			continue
		}
		if dist < best_dist {
			best, best_dist = i, dist
		}
	}
	return best
}

// Where a stream from a nozzle is aimed when a vessel is held: just over its rim.
tap_mouth :: proc(props: ^Props) -> Vec3 {
	pr := props.items[props.held]
	return {pr.pos.x, pr.pos.y + kind_dims(pr.kind).height + 0.03, pr.pos.z}
}

// Lets tap `i` run for `dt` seconds, straight down. False if it is locked.
station_flow :: proc(st: ^Station, stream: ^Stream, l: ^lab.Layout, i: int, dt: f32) -> bool {
	return station_flow_to(st, stream, l, i, dt, {}, false, 1)
}

// The same, aimed at `mouth` when `has_mouth` is set, and `speed` times faster than
// normal. A faster tap lets out drops that carry more, not more drops.
station_flow_to :: proc(st: ^Station, stream: ^Stream, l: ^lab.Layout, i: int, dt: f32, mouth: Vec3, has_mouth: bool, speed: f32) -> bool {
	if !st.items[i].unlocked {
		return false
	}
	drop := DROP_ML * speed
	st.flow_acc = min(st.flow_acc + DISPENSER_FLOW * speed * dt, 2 * drop)
	nozzle := station_nozzle(st, i)
	stream_mouth(stream, nozzle)
	vel := Vec3{0, -0.5, 0}
	if has_mouth {
		vel = arc_to(nozzle, mouth)
	}
	count := int(st.flow_acc / drop)
	for j in 0 ..< count {
		age := dt * f32(count - 1 - j) / f32(count) // spread along the way, as for a pour
		if !stream_spawn_ml(stream, l, nozzle + vel * age, vel, st.items[i].compound, drop, stock_purity(st.items[i].compound)) {
			break
		}
		st.flow_acc -= drop
	}
	return true
}
