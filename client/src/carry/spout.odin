// ============================================================================
// NOTICE: Full documentation, design decisions, and fix history for this file
// live in docs/client.md, section "spout.odin"
// ============================================================================

package carry

import "../chemistry"
import "../lab"

// Filling a vessel from the tank of a station, at its spout: what the reaction oven and the water still share. The
// station says where its tank is, where the tip of its spout is, and whether it stands.

SPOUT_FLOW :: f32(110) // ml a second out of a spout, at normal speed

// How close, over the floor, the player has to stand to a funnel for a pour from a held vessel to get there.
POUR_STAND_REACH :: f32(1.15)

// Whether a pour into `mouth` would arrive. The box that the liquid in the air is worked out in is 1.32 m wide, and a
// drop cannot leave it, so from too far off it falls short. It goes by where the player stands and not where the held
// vessel is, which moves as it tips.
stands_to_pour :: proc(v: View, mouth: Vec3) -> bool {
	dx, dz := v.eye.x - mouth.x, v.eye.z - mouth.z
	return dx * dx + dz * dz <= POUR_STAND_REACH * POUR_STAND_REACH
}

// Whether the held vessel is near enough to the spout to be filled from it, by the same rule as a tap: upright, with
// room, within half a metre sideways, and not too far over or under the tip, and there is liquid in the tank.
spout_under :: proc(tank: ^chemistry.Mixture, standing: bool, nozzle: Vec3, props: ^Props) -> bool {
	if props.held == -1 || ml_of(tank) <= 0 || !standing {
		return false
	}
	pr := props.items[props.held]
	if pr.tilt > 0.2 || ml_of(&pr.mix) >= capacity_ml(pr.kind) - 0.5 {
		return false
	}
	dx, dz := pr.pos.x - nozzle.x, pr.pos.z - nozzle.z
	if dx * dx + dz * dz > TAP_ASSIST * TAP_ASSIST {
		return false
	}
	gap := nozzle.y - (pr.pos.y + kind_dims(pr.kind).height)
	return gap >= NOZZLE_NEAR && gap <= NOZZLE_FAR
}

// A vessel standing on the drip tray under the spout, or -1: not held, upright, with room in it, and its middle on the
// tray. It is filled without being held.
spout_rest :: proc(tank: ^chemistry.Mixture, standing: bool, nozzle: Vec3, tray_radius: f32, props: ^Props) -> int {
	if ml_of(tank) <= 0 || !standing {
		return -1
	}
	for i in 0 ..< props.count {
		pr := props.items[i]
		if i == props.held || pr.tilt > 0.2 || ml_of(&pr.mix) >= capacity_ml(pr.kind) - 0.5 {
			continue
		}
		dx, dz := pr.pos.x - nozzle.x, pr.pos.z - nozzle.z
		if dx * dx + dz * dz <= tray_radius * tray_radius && pr.pos.y <= lab.STATION_RESTING {
			return i
		}
	}
	return -1
}

// Lets the spout run for `dt` seconds, `speed` times faster than normal, aimed at `mouth`. A faster spout lets out
// drops that carry more. The tank is emptied as the liquid leaves, and the last of it goes as a smaller drop. False if
// the tank is empty. `flow_acc` is the station's own store of liquid let out and not yet made into drops.
spout_flow :: proc(tank: ^chemistry.Mixture, flow_acc: ^f32, st: ^Stream, l: ^lab.Layout, dt: f32, nozzle, mouth: Vec3, speed: f32) -> bool {
	if ml_of(tank) <= 0 {
		return false
	}
	drop := DROP_ML * speed
	flow_acc^ = min(flow_acc^ + SPOUT_FLOW * speed * dt, 2 * drop)
	stream_mouth(st, nozzle)
	vel := arc_to(nozzle, mouth)
	for n in 0 ..< 2 {
		amount := min(drop, ml_of(tank))
		if amount <= 0 || flow_acc^ < amount - 1e-4 {
			break
		}
		age := dt * 0.5 * f32(1 - n)
		taken := chemistry.mix_draw(tank, amount)
		if taken.ml <= 0 {
			break
		}
		if !stream_spawn_ml(st, l, nozzle + vel * age, vel, u16(taken.compound), taken.ml, taken.purity, tank.heat_c) {
			chemistry.add_ingredient(tank, taken.compound, taken.ml, taken.purity, taken.made)
			break
		}
		flow_acc^ -= taken.ml
	}
	if ml_of(tank) <= 0.01 {
		tank^ = {}
		flow_acc^ = 0
	}
	return true
}
