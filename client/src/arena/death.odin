// ============================================================================
// NOTICE: Full documentation, design decisions, and fix history for this file
// live in docs/client.md, section "death.odin"
// ============================================================================

package arena

import "../chemistry"

// What a knocked-out player looks like for the seconds after it, by how they were knocked out. The world says how, with the
// player, and this works out the pose from the time since. Nothing here draws.

DEATH_FALL_S :: f32(0.5) // a body takes this long to fall over
DEATH_LIE_S :: f32(2.5) // and is there this long, from the moment it was knocked out, before it is gone
DEATH_MELT_S :: f32(1.6) // a body that melts takes this long to be a puddle
DEATH_PUDDLE_S :: f32(4) // and the puddle it leaves stays this long, from the moment it was knocked out

// The look of a death at a time since it began.
Death_Pose :: struct {
	body:    bool, // the body is still there to draw
	fall:    f32, // how far over it has fallen, from 0 standing to 1 lying on its back
	melt:    f32, // how far it has melted, from 0 to 1
	burning: bool, // on fire
	puddle:  f32, // how big the puddle is, from 0 for none to 1 for all of it
}

// Starts slowly and ends slowly: 0 to 1.
ease01 :: proc(x: f32) -> f32 {
	c := clamp(x, 0, 1)
	return c * c * (3 - 2 * c)
}

// The pose of a player who was knocked out `age` seconds ago by `death`. A melted body melts where it stands and leaves a
// puddle, and every other falls over backward and lies there, on fire if it was burned.
death_pose :: proc(death: chemistry.Death, age: f32) -> (p: Death_Pose) {
	if death == .Melted {
		p.body = age < DEATH_MELT_S
		p.melt = ease01(age / DEATH_MELT_S)
		if age < DEATH_PUDDLE_S {
			p.puddle = ease01(age / DEATH_MELT_S)
		}
		return
	}
	p.body = age < DEATH_LIE_S
	p.fall = ease01(age / DEATH_FALL_S)
	p.burning = death == .Burned && age < DEATH_LIE_S
	return
}

// A death that is going on, kept by the client for each player.
Death_Fx :: struct {
	active: bool,
	death:  chemistry.Death,
	age:    f32, // seconds since the player was knocked out
	pos:    Vec3, // where they stood
	yaw:    f32, // which way they faced
}

// Starts the death of a player at the moment they are seen knocked out.
death_start :: proc(fx: ^Death_Fx, p: Player_View) {
	fx^ = {
		active = true,
		death  = chemistry.Death(min(p.death, u8(chemistry.Death.Suffocated))),
		pos    = p.pos,
		yaw    = p.yaw,
	}
}

// Runs a death on by `dt` seconds, and ends it when nothing of it is left to draw.
death_step :: proc(fx: ^Death_Fx, dt: f32) {
	if !fx.active {
		return
	}
	fx.age += dt
	last := fx.death == .Melted ? DEATH_PUDDLE_S : DEATH_LIE_S
	if fx.age >= last {
		fx.active = false
	}
}
