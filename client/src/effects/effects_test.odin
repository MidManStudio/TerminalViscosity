// ============================================================================
// NOTICE: Full documentation, design decisions, and fix history for this file
// live in docs/client.md, section "effects_test.odin"
// ============================================================================

package effects

import "core:testing"

RED :: [3]f32{0.9, 0.1, 0.1}
BLUE :: [3]f32{0.1, 0.2, 0.9}

fresh :: proc() -> ^Effects {
	e := new(Effects)
	init(e)
	return e
}

count_of :: proc(e: ^Effects, k: Kind) -> int {
	n := 0
	for i in 0 ..< e.count {
		if e.particles[i].kind == k {
			n += 1
		}
	}
	return n
}

@(test)
blast_makes_every_part :: proc(t: ^testing.T) {
	e := fresh()
	defer free(e)
	blast(e, {0, 1.2, 0}, 1, 1, RED, BLUE, 1.1)
	testing.expect(t, count_of(e, .Fire) > 0, "fire")
	testing.expect(t, count_of(e, .Spark) > 0, "sparks")
	testing.expect(t, count_of(e, .Smoke) > 0, "smoke")
	testing.expect(t, count_of(e, .Liquid) > 0, "liquid")
	testing.expect_value(t, e.ring_count, 1)
	testing.expect(t, light_intensity(e) > 1, "a blast lights the room")
	testing.expect(t, e.shake > 0.03, "and shakes the view")
	testing.expect(t, e.heat > 3, "and wobbles the picture")
}

@(test)
stronger_blast_is_bigger :: proc(t: ^testing.T) {
	weak, strong := fresh(), fresh()
	defer free(weak)
	defer free(strong)
	blast(weak, {0, 1.2, 0}, 0, 1, RED, BLUE, 1.1)
	blast(strong, {0, 1.2, 0}, 1, 1, RED, BLUE, 1.1)
	testing.expect(t, strong.count > weak.count, "more particles")
	testing.expect(t, strong.rings[0].radius > weak.rings[0].radius, "a wider ring")
	testing.expect(t, strong.shake > weak.shake, "a harder shake")
	testing.expect(t, strong.light.radius > weak.light.radius, "a wider light")
}

@(test)
contained_blast_is_smaller_but_still_seen :: proc(t: ^testing.T) {
	open, hood := fresh(), fresh()
	defer free(open)
	defer free(hood)
	blast(open, {0, 1.2, 0}, 1, 1, RED, BLUE, 1.1)
	blast(hood, {0, 1.2, 0}, 1, 0, RED, BLUE, 1.1)
	testing.expect(t, hood.count < open.count, "fewer particles")
	testing.expect(t, hood.shake < open.shake, "a softer shake")
	testing.expect(t, light_intensity(hood) < light_intensity(open), "a dimmer flash")
	testing.expect(t, hood.count > 0 && hood.shake > 0, "but it is not nothing")
}

@(test)
everything_ends :: proc(t: ^testing.T) {
	e := fresh()
	defer free(e)
	blast(e, {0, 1.2, 0}, 1, 1, RED, BLUE, 1.1)
	for _ in 0 ..< 400 {
		step(e, 1.0 / 60)
	}
	testing.expect_value(t, e.count, 0)
	testing.expect_value(t, e.ring_count, 0)
	testing.expect_value(t, light_intensity(e), 0)
	testing.expect_value(t, e.shake, 0)
	testing.expect_value(t, e.heat, 0)
}

@(test)
pool_never_overflows :: proc(t: ^testing.T) {
	e := fresh()
	defer free(e)
	for _ in 0 ..< 40 {
		blast(e, {0, 1.2, 0}, 1, 1, RED, BLUE, 1.1)
	}
	testing.expect(t, e.count <= MAX_PARTICLES, "particles")
	testing.expect(t, e.ring_count <= MAX_RINGS, "rings")
	testing.expect_value(t, e.count, MAX_PARTICLES)
}

@(test)
full_pool_replaces_the_oldest :: proc(t: ^testing.T) {
	e := fresh()
	defer free(e)
	for _ in 0 ..< MAX_PARTICLES {
		spawn(e, {kind = .Liquid, life = 1, age = 0.5})
	}
	e.particles[5].age = 0.99 // the one nearest its end
	e.particles[7].age = 0.1 // a young one
	spawn(e, {kind = .Spark, life = 1})
	testing.expect_value(t, e.particles[5].kind, Kind.Spark)
	testing.expect_value(t, e.particles[7].kind, Kind.Liquid)
	testing.expect_value(t, e.particles[0].kind, Kind.Liquid)
	testing.expect_value(t, e.count, MAX_PARTICLES)
}

@(test)
liquid_falls_and_is_gone_at_the_floor :: proc(t: ^testing.T) {
	e := fresh()
	defer free(e)
	spawn(e, {kind = .Liquid, pos = {0, 1.2, 0}, life = 10, gravity = 9.8, floor = 1.1})
	step(e, 0.1)
	testing.expect(t, e.particles[0].pos.y < 1.2, "it falls")
	for _ in 0 ..< 30 {
		step(e, 0.05)
	}
	testing.expect_value(t, e.count, 0)
}

@(test)
same_seed_same_blast :: proc(t: ^testing.T) {
	a, b := fresh(), fresh()
	defer free(a)
	defer free(b)
	blast(a, {1, 1.2, 2}, 0.5, 1, RED, BLUE, 1.1)
	blast(b, {1, 1.2, 2}, 0.5, 1, RED, BLUE, 1.1)
	testing.expect_value(t, a.count, b.count)
	same := true
	for i in 0 ..< a.count {
		if a.particles[i].pos != b.particles[i].pos || a.particles[i].vel != b.particles[i].vel {
			same = false
		}
	}
	testing.expect(t, same, "the same blast looks the same")
}

@(test)
pop_is_in_the_color_of_the_liquid :: proc(t: ^testing.T) {
	e := fresh()
	defer free(e)
	pop(e, {0, 1.5, 0}, BLUE, 1, 1.1)
	testing.expect(t, count_of(e, .Liquid) > 15, "drops")
	for i in 0 ..< e.count {
		if e.particles[i].kind == .Liquid {
			testing.expect_value(t, e.particles[i].color, BLUE)
		}
	}
	testing.expect_value(t, count_of(e, .Fire), 0)
	testing.expect_value(t, e.ring_count, 1)
}

@(test)
spatter_is_small :: proc(t: ^testing.T) {
	spat, boom := fresh(), fresh()
	defer free(spat)
	defer free(boom)
	spatter(spat, {0, 1.2, 0}, RED, 1.1)
	blast(boom, {0, 1.2, 0}, 0, 1, RED, BLUE, 1.1)
	testing.expect_value(t, spat.ring_count, 0)
	testing.expect_value(t, count_of(spat, .Fire), 0)
	testing.expect(t, light_intensity(spat) < light_intensity(boom), "fainter than the weakest blast")
	testing.expect(t, spat.shake < boom.shake, "and a lighter knock")
}

@(test)
a_bigger_light_is_not_replaced_by_a_smaller :: proc(t: ^testing.T) {
	e := fresh()
	defer free(e)
	blast(e, {0, 1.2, 0}, 1, 1, RED, BLUE, 1.1)
	peak := e.light.peak
	pop(e, {5, 1.5, 5}, BLUE, 1, 1.1)
	testing.expect_value(t, e.light.peak, peak)
	for _ in 0 ..< 60 { // a second on, the blast's light is mostly gone
		step(e, 1.0 / 60)
	}
	pop(e, {5, 1.5, 5}, BLUE, 1, 1.1)
	testing.expect(t, e.light.peak < peak, "the next one is let in when the old light has faded")
}

@(test)
fire_cools_as_it_ages :: proc(t: ^testing.T) {
	young := Particle{kind = .Fire, life = 1, age = 0.05}
	old := Particle{kind = .Fire, life = 1, age = 0.9}
	a, b := tint(&young), tint(&old)
	testing.expect(t, a.b > b.b, "less blue as it cools")
	testing.expect(t, a.g > b.g, "and less green")
	testing.expect(t, opacity(&young) > opacity(&old), "and it fades")
}

@(test)
shake_is_zero_when_idle :: proc(t: ^testing.T) {
	e := fresh()
	defer free(e)
	step(e, 0.5)
	testing.expect_value(t, look_shake(e), [2]f32{0, 0})
}

@(test)
ring_spreads_and_fades :: proc(t: ^testing.T) {
	r := Ring {
		life   = 1,
		radius = 3,
	}
	r0, a0 := ring_state(&r)
	r.age = 0.5
	r1, a1 := ring_state(&r)
	r.age = 1
	r2, a2 := ring_state(&r)
	testing.expect_value(t, r0, 0)
	testing.expect(t, r1 > r0 && r2 > r1, "wider")
	testing.expect_value(t, r2, 3)
	testing.expect(t, a0 > a1 && a1 > a2, "fainter")
}

@(test)
blast_knocks_the_view :: proc(t: ^testing.T) {
	e := fresh()
	defer free(e)
	blast(e, {0, 1.2, 0}, 1, 1, RED, BLUE, 1.1)
	step(e, 1.0 / 60)
	k := look_shake(e)
	testing.expect(t, k.x != 0 && k.y != 0, "both turns move")
	testing.expect(t, abs(k.x) <= e.shake && abs(k.y) <= e.shake, "and never more than the shake")
}

@(test)
vent_makes_rising_steam :: proc(t: ^testing.T) {
	e := fresh()
	defer free(e)
	for _ in 0 ..< 20 {
		vent(e, {3, 1.7, -7.6}, RED)
	}
	testing.expect(t, count_of(e, .Mist) >= 40, "steam")
	testing.expect_value(t, count_of(e, .Fire), 0)
	testing.expect_value(t, e.ring_count, 0)
	rising := true
	for i in 0 ..< e.count {
		if e.particles[i].kind == .Mist && e.particles[i].vel.y <= 0 {
			rising = false
		}
	}
	testing.expect(t, rising, "it goes up")
	testing.expect_value(t, light_intensity(e), 0) // a vent throws no light
}

@(test)
steam_is_thin_and_has_no_sparks :: proc(t: ^testing.T) {
	e := fresh()
	defer free(e)
	for _ in 0 ..< 30 {
		steam(e, {0, 1.3, 0}, RED)
	}
	testing.expect_value(t, e.count, 30)
	testing.expect_value(t, count_of(e, .Mist), 30)
	testing.expect_value(t, count_of(e, .Spark), 0)
	for i in 0 ..< e.count {
		testing.expect(t, e.particles[i].vel.y > 0, "it rises")
		testing.expect(t, e.particles[i].size < 0.05, "a wisp, not a cloud")
	}
	testing.expect_value(t, light_intensity(e), 0)
}

@(test)
exhaust_throws_a_short_flame_down_and_now_and_then_a_spark :: proc(t: ^testing.T) {
	e := fresh()
	defer free(e)
	for _ in 0 ..< 100 {
		exhaust(e, {0, 1.5, 0})
	}
	testing.expect_value(t, count_of(e, .Fire), 100)
	sparks := count_of(e, .Spark)
	testing.expect(t, sparks > 10 && sparks < 55, "a spark for about one flame in three")
	testing.expect_value(t, count_of(e, .Mist), 0)
	for i in 0 ..< e.count {
		p := e.particles[i]
		testing.expect(t, p.vel.y < -1, "it is thrown down")
		if p.kind == .Fire {
			testing.expect(t, p.life < 0.31 && p.size - p.grow * p.life > 0, "short, and never shrunk to nothing")
		}
	}
	testing.expect_value(t, e.ring_count, 0)
	testing.expect_value(t, light_intensity(e), 0) // a jetpack throws no light
}

@(test)
flame_rises_from_a_burning_body_and_is_short_and_never_shrinks_to_nothing :: proc(t: ^testing.T) {
	e := fresh()
	defer free(e)
	for _ in 0 ..< 100 {
		flame(e, {2, 0.25, 3})
	}
	testing.expect_value(t, count_of(e, .Fire), 100)
	testing.expect_value(t, count_of(e, .Spark), 0)
	for i in 0 ..< e.count {
		p := e.particles[i]
		testing.expect(t, p.vel.y > 0.7 && p.vel.y < 1.7, "it rises")
		testing.expect(t, p.life >= 0.35 && p.life <= 0.7, "for half a second or so")
		testing.expect(t, p.size - p.grow * p.life > 0, "and does not shrink to nothing")
		testing.expect(t, abs(p.pos.x - 2) <= 0.15 && abs(p.pos.z - 3) <= 0.15, "from where the body is")
	}
}

@(test)
rumble_only_raises_the_shake :: proc(t: ^testing.T) {
	e := fresh()
	defer free(e)
	rumble(e, 0.004)
	testing.expect_value(t, e.shake, 0.004)
	rumble(e, 0.001)
	testing.expect_value(t, e.shake, 0.004)
	blast(e, {0, 1.2, 0}, 1, 1, RED, BLUE, 1.1)
	big := e.shake
	rumble(e, 0.004)
	testing.expect_value(t, e.shake, big)
}

@(test)
a_pop_of_scale_one_is_a_plain_pop :: proc(t: ^testing.T) {
	a, b := fresh(), fresh()
	defer free(a)
	defer free(b)
	pop(a, {1, 1.5, 2}, BLUE, 0.7, 0.2)
	pop_scaled(b, {1, 1.5, 2}, BLUE, 0.7, 0.2, 1)
	testing.expect_value(t, a.count, b.count)
	for i in 0 ..< a.count {
		testing.expectf(t, a.particles[i] == b.particles[i], "particle %d differs", i)
	}
	testing.expect_value(t, a.rings[0], b.rings[0])
	testing.expect_value(t, a.shake, b.shake)
	testing.expect(t, a.shake > 0, "a plain pop shakes the view a little")
}

@(test)
a_larger_pop_has_larger_drops_mist_ring_and_light_and_flies_further :: proc(t: ^testing.T) {
	small, big := fresh(), fresh()
	defer free(small)
	defer free(big)
	pop_scaled(small, {0, 1.5, 0}, BLUE, 1, 0, 1)
	pop_scaled(big, {0, 1.5, 0}, BLUE, 1, 0, 4)
	testing.expect_value(t, big.count, small.count)
	for i in 0 ..< small.count {
		s, b := small.particles[i], big.particles[i]
		testing.expectf(t, b.size > s.size * 3.9 && b.size < s.size * 4.1, "particle %d is not 4 times as large: %v against %v", i, b.size, s.size)
		testing.expectf(t, abs(b.vel.x) >= abs(s.vel.x) * 1.9 || abs(s.vel.x) < 0.01, "particle %d is not faster", i)
		testing.expectf(t, abs(b.grow - s.grow * 4) < 0.0001, "particle %d does not grow 4 times as fast", i)
		// Each one starts 4 times as far from the burst, in the same direction.
		so := [3]f32{s.pos.x, s.pos.y - 1.5, s.pos.z}
		bo := [3]f32{b.pos.x, b.pos.y - 1.5, b.pos.z}
		testing.expectf(t, abs(bo.x - so.x * 4) < 0.0001 && abs(bo.y - so.y * 4) < 0.0001 && abs(bo.z - so.z * 4) < 0.0001, "particle %d starts at %v, not 4 times %v", i, bo, so)
	}
	testing.expect(t, count_of(big, .Mist) > 0 && count_of(big, .Liquid) > 0, "there are drops and mist to compare")
	testing.expect(t, big.rings[0].radius > small.rings[0].radius * 3.9, "the ring is wider")
	testing.expect(t, big.light.radius > small.light.radius * 3.9, "the light reaches further")
}

@(test)
a_scale_of_nothing_is_a_tenth_and_never_negative :: proc(t: ^testing.T) {
	one, zero, negative := fresh(), fresh(), fresh()
	defer free(one)
	defer free(zero)
	defer free(negative)
	pop_scaled(one, {0, 1.5, 0}, BLUE, 1, 0, 1)
	pop_scaled(zero, {0, 1.5, 0}, BLUE, 1, 0, 0)
	pop_scaled(negative, {0, 1.5, 0}, BLUE, 1, 0, -3)
	for i in 0 ..< one.count {
		testing.expectf(t, zero.particles[i].size > 0 && abs(zero.particles[i].size - one.particles[i].size * 0.1) < 0.00001, "scale 0 gives size %v", zero.particles[i].size)
		testing.expectf(t, negative.particles[i].size == zero.particles[i].size, "a negative scale is the same as zero")
	}
	testing.expect(t, zero.rings[0].radius > 0 && negative.rings[0].radius == zero.rings[0].radius, "the ring is not turned inside out")
}

@(test)
a_pop_seen_from_afar_does_not_shake_the_view :: proc(t: ^testing.T) {
	e := fresh()
	defer free(e)
	pop_scaled(e, {0, 1.5, 0}, BLUE, 1, 0, 4)
	testing.expect_value(t, e.shake, f32(0))
	pop_scaled(e, {0, 1.5, 0}, BLUE, 1, 0, 1)
	testing.expect(t, e.shake > 0, "one at scale 1 does")
}
