// ============================================================================
// NOTICE: Full documentation, design decisions, and fix history for this file
// live in docs/client.md, section "health.odin"
// ============================================================================

package carry

import "core:math"

HEALTH_MAX :: f32(100)
POISON_RATE :: f32(2) // hit points a second that a full poison takes off, so a full one kills in 50 s. A first guess.
FLASH_FADE :: f32(3) // how fast the red flash dies away, per second

// The player's health, for what the lab can do to them. Nothing in the lab heals by itself: health
// comes back only at the first aid cabinet. `poison` is how strong a poison is in them, from 0 to 1, which
// drains health until the cabinet takes it out. `flash` is how red the screen is, from 0 to 1, and is only
// for drawing.
Health :: struct {
	hp:     f32,
	poison: f32,
	flash:  f32,
}

health_init :: proc(h: ^Health) {
	h^ = {
		hp = HEALTH_MAX,
	}
}

health_hurt :: proc(h: ^Health, damage: f32) {
	if damage <= 0 {
		return
	}
	h.hp = max(h.hp - damage, 0)
	h.flash = clamp(damage / 40, 0.35, 1)
}

// A poison of strength `power`, from 0 to 1, gets into the player. A second one adds to the first, to at most 1,
// and nothing wears it off.
health_poison :: proc(h: ^Health, power: f32) {
	h.poison = min(h.poison + max(power, 0), 1)
}

health_update :: proc(h: ^Health, dt: f32) {
	h.flash *= math.exp(-FLASH_FADE * dt)
	h.hp = max(h.hp - POISON_RATE * h.poison * dt, 0)
}

health_dead :: proc(h: ^Health) -> bool {
	return h.hp <= 0
}
