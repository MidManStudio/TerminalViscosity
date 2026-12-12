// ============================================================================
// NOTICE: Full documentation, design decisions, and fix history for this file
// live in docs/client.md, section "assist.odin"
// ============================================================================

package arena

import "core:math"

// Aim assist for the player's throw: when somebody stands close to where the player aims, the throw is bent toward where
// they will be, with the arc and the lead worked out for the strength of the throw. It is the bots' solver, with the
// speed given and not chosen. Nothing here draws or throws.

ASSIST_CONE :: f32(0.15) // radians either side of the aim in which a player pulls the throw toward them, about 8.6 degrees
ASSIST_STRENGTH :: f32(0.9) // how far toward the solved throw the aimed one is bent, from 0 (not at all) to 1 (all the way)
ASSIST_LEAD :: f32(0.9) // how much of a target's motion the throw leads by
ASSIST_MIN_M :: f32(2) // nearer than this a player is not helped toward
ASSIST_MAX_M :: f32(40) // and farther than this
ASSIST_VEL_SMOOTH :: f32(8) // how quickly the idea of a player's speed follows what is seen, per second

// How fast each player is going, worked out from how far they moved, as the bots do, by player id.
Tracker :: struct {
	pos:  [MAX_PLAYERS]Vec3,
	vel:  [MAX_PLAYERS]Vec3, // metres a second on the floor, the height is not used
	have: [MAX_PLAYERS]bool,
}

// Takes in a new view `dt` seconds after the last. A player seen for the first time has no speed yet, and a player who
// is not in the view is forgotten.
tracker_update :: proc(tr: ^Tracker, view: ^Match_View, dt: f32) {
	seen: [MAX_PLAYERS]bool
	for i in 0 ..< view.player_count {
		p := view.players[i]
		id := int(p.id)
		if id >= MAX_PLAYERS {
			continue
		}
		seen[id] = true
		if tr.have[id] && dt > 0 {
			moved := (p.pos - tr.pos[id]) / dt
			tr.vel[id] += (moved - tr.vel[id]) * min(dt * ASSIST_VEL_SMOOTH, 1)
		}
		tr.pos[id] = p.pos
		tr.have[id] = true
	}
	for id in 0 ..< MAX_PLAYERS {
		if !seen[id] {
			tr.have[id] = false
			tr.vel[id] = {}
		}
	}
}

// The direction of the throw, thrown at `speed` metres a second by a player standing at `from`, that meets a player
// standing at `target` who is going at `vel`, leading them by ASSIST_LEAD of the way. Not ok when the speed does not
// reach.
assist_solve :: proc(from, target, vel: Vec3, speed: f32) -> (dir: Vec3, ok: bool) {
	pred := target
	pitch := f32(0.3) // a first guess, which the passes correct
	for _ in 0 ..< BOT_LEAD_PASSES {
		dx, dz := pred.x - from.x, pred.z - from.z
		x := max(math.sqrt(dx * dx + dz * dz) - BOT_HAND_REACH, 0.1)
		y := target.y + BOT_CHEST - (from.y + BOT_HAND_HEIGHT + BOT_HAND_REACH * math.sin(pitch))
		solved: bool
		pitch, solved = ballistic_pitch(speed, x, y)
		if !solved {
			return {}, false
		}
		flight := x / (speed * math.cos(pitch))
		pred = {target.x + vel.x * flight * ASSIST_LEAD, target.y, target.z + vel.z * flight * ASSIST_LEAD}
	}
	return look_dir({yaw = math.atan2(pred.x - from.x, -(pred.z - from.z)), pitch = pitch}), true
}

// What the assist makes of an aim.
Assist :: struct {
	candidate: bool, // somebody is in the cone
	active:    bool, // and a throw of this power reaches them, so the throw is bent toward them
	target:    u8, // who, when there is a candidate
	dir:       Vec3, // the direction to throw: bent toward the target when active, as aimed otherwise
}

// The assist for a throw of `power` aimed along the unit vector `aim` by player `me`. The player in the cone nearest
// to the aim is the one helped toward, chosen by the middle of their chest, and never a player who is knocked out. The
// thrower is never the one, being nearer than ASSIST_MIN_M to their own hand.
assist_aim :: proc(view: ^Match_View, tr: ^Tracker, me: u8, aim: Vec3, power: u8) -> (a: Assist) {
	a.dir = aim
	self, found := view_player(view, me)
	if !found || knocked_out(self) {
		return
	}
	hand := self.pos + {0, BOT_HAND_HEIGHT, 0}
	cos_cone := math.cos(ASSIST_CONE)
	best := f32(-2)
	best_i := -1
	for i in 0 ..< view.player_count {
		p := view.players[i]
		if knocked_out(p) {
			continue
		}
		to := p.pos + {0, BOT_CHEST, 0} - hand
		d := math.sqrt(to.x * to.x + to.y * to.y + to.z * to.z)
		if d < ASSIST_MIN_M || d > ASSIST_MAX_M {
			continue
		}
		c := (to.x * aim.x + to.y * aim.y + to.z * aim.z) / d
		if c >= cos_cone && c > best {
			best, best_i = c, i
		}
	}
	if best_i < 0 {
		return
	}
	target := view.players[best_i]
	a.candidate = true
	a.target = target.id
	vel: Vec3
	if int(target.id) < MAX_PLAYERS {
		vel = tr.vel[target.id]
	}
	solved, ok := assist_solve(self.pos, target.pos, vel, f32(power) * 0.1)
	if !ok {
		return
	}
	a.active = true
	bent := aim * (1 - ASSIST_STRENGTH) + solved * ASSIST_STRENGTH
	a.dir = bent / math.sqrt(bent.x * bent.x + bent.y * bent.y + bent.z * bent.z)
	return
}

// Where a point is on the screen of a camera at `eye` that looks along `forward`, with `right` and `up` the other two
// directions of its view, as unit vectors: `nx` from -1 at the left to 1 at the right, `ny` from -1 at the bottom to 1
// at the top, and `depth`, how far in front of the camera it is. Not ok for a point behind it or too near. `fovy_deg`
// is the whole field of view up and down, and `aspect` the width over the height.
project_point :: proc(eye, forward, right, up, p: Vec3, fovy_deg, aspect: f32) -> (nx, ny, depth: f32, ok: bool) {
	d := p - eye
	depth = d.x * forward.x + d.y * forward.y + d.z * forward.z
	if depth < 0.1 {
		return 0, 0, depth, false
	}
	half := math.tan(fovy_deg * math.PI / 360)
	nx = (d.x * right.x + d.y * right.y + d.z * right.z) / (depth * half * aspect)
	ny = (d.x * up.x + d.y * up.y + d.z * up.z) / (depth * half)
	return nx, ny, depth, true
}
