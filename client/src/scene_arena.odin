// ============================================================================
// NOTICE: Full documentation, design decisions, and fix history for this file
// live in docs/client.md, section "scene_arena.odin"
// ============================================================================

package main

import "arena"
import "carry"
import "chem"
import "chemistry"
import "core:fmt"
import "core:math"
import "effects"
import rl "vendor:raylib"
import rlgl "vendor:raylib/rlgl"

ARENA_FOV :: f32(70)
ARENA_SKY :: rl.Color{153, 194, 235, 255} // the colour the arena shader fades to, as 8-bit values
ARENA_SEED :: u64(1)
ARENA_BOTS :: 3 // stand-in players in the match; with the local player that makes four

// The numbers of the buttons in the list `arena_update` gives the controls.
SWITCH_BUTTON :: 0
THROW_BUTTON :: 1
SLOT_BUTTON :: 2 // slot 0; the next slots follow it
JUMP_BUTTON :: SLOT_BUTTON + carry.LOADOUT_SLOTS
DASH_BUTTON :: JUMP_BUTTON + 1 // only on the screen while the stick has been out at the rim
RELOAD_BUTTON :: DASH_BUTTON + 1 // fills the basket again
ARENA_CHEAT_BUTTON :: RELOAD_BUTTON + 1 // opens the cheat panel
ARENA_SPLASH_SCALE :: f32(4) // bursts are drawn this many times the lab's size, or they are specks across the sand
ARENA_BLAST_SHOWN_VOLATILITY :: f32(0.8) // an explosion is drawn as a blast of this volatility: the world does not work one out yet
ARENA_CLOUD_RADIUS_MIN :: f32(0.6) // a cloud is drawn at least this wide, whatever its reach
ARENA_PUDDLE_RADIUS :: f32(0.9) // how wide the puddle a melted body leaves is at its widest
ARENA_PUDDLE_COLOR :: [4]u8{74, 156, 84, 255}
ARENA_MAX_CLOUDS :: 6 // clouds at once, and past that the oldest goes

// How long a cloud of gas stays, in seconds, which is as long as the world keeps it and puts its statuses on whoever is in it.
arena_cloud_seconds :: proc() -> f32 {
	return f32(tv_cloud_ticks()) * TICK_DT
}

// A cloud of gas that a balloon left, drawn for as long as the world keeps it, as mist that keeps coming from where it burst
// and as wide as it reaches.
Gas_Cloud :: struct {
	at:     Vec3,
	color:  [3]f32,
	age:    f32,
	kind:   chemistry.Burst_Kind,
	radius: f32, // how far from where it burst a player is reached by it, which is as wide as it is drawn
}

// The coliseum, walked in first person, with balloons to throw. It is a thin client: the
// simulation (here the Rust world, in time a server) places the player and flies the
// balloons, and this scene sends what the player asks for and draws what comes back. The
// player's own look is the one thing it keeps, so that the view turns the moment a
// finger moves. The balloons are the loadout from the lab: hook 0, 1, and 2 are slot 0, 1,
// and 2, and with none made there is a plain water balloon to try it with.
Arena :: struct {
	coliseum:    ^arena.Coliseum,
	mesh:        Lab_Mesh,
	host:        ^Local_Host,
	table:       arena.Host,
	look:        arena.Look,
	controls:    Controls,
	jump_tap:    arena.Jump_Tap, // tells a second tap of the jump button, held, which is the jetpack
	dash_pad:    arena.Dash_Pad, // whether the dash button shows, and the way it dashes
	slots:       [carry.LOADOUT_SLOTS]arena.Slot, // the balloons in the basket, which are used up when they are thrown
	full:        [carry.LOADOUT_SLOTS]arena.Slot, // the balloons the match started with, which a reload gives back
	reload:      arena.Reload,
	tracker:     arena.Tracker, // how fast the other players go, for leading them
	assist:      arena.Assist, // who the throw would be bent toward right now, for the ring on the screen
	thrower:     arena.Thrower,
	view:        Arena_View,
	pool:        Character_Pool, // the other players, drawn as the temporary character
	fx:          effects.Effects,
	fx_view:     Effects_View,
	blast_flash: f32,
	clouds:      [ARENA_MAX_CLOUDS]Gas_Cloud,
	deaths:      [arena.MAX_PLAYERS]arena.Death_Fx, // how each player who was knocked out looks, for the seconds after
	cloud_count: int,
	hurt_flash:  f32, // red over the screen for a moment when the local player is hit
	hit_marker:  f32, // a red cross round the crosshair for a moment when somebody else is hit
	last_hp:     [arena.MAX_PLAYERS]u8, // each player's hit points a frame ago
	hp_known:    [arena.MAX_PLAYERS]bool,
	toast:       [96]u8,
	toast_timer: f32,
	bursts:      int, // balloons that have burst since the arena opened
	cheat_open:  bool, // the cheat panel is showing, and the match is paused
	endless:     bool, // a cheat: a thrown balloon is not used up
}

arena_toast :: proc(a: ^Arena, format: string, args: ..any) {
	line := fmt.bprintf(a.toast[:len(a.toast) - 1], format, ..args)
	a.toast[len(line)] = 0
	a.toast_timer = 3.5
}

arena_load :: proc(game: ^Game) -> rawptr {
	a := new(Arena)
	a.coliseum = new(arena.Coliseum)
	arena.coliseum_build(a.coliseum)
	shader, ok := load_arena_shader()
	arena_mesh_init(&a.mesh, a.coliseum, shader, ok)

	a.host = local_host_new(ARENA_SEED, arena.LOCAL_PLAYER, ARENA_BOTS) // with bots to look at
	if a.host != nil {
		a.table = local_host_table(a.host)
		// The player starts facing the middle of the arena, wherever the match put them.
		if p, found := arena.view_player(arena.host_view(&a.table), arena.LOCAL_PLAYER); found {
			a.look.yaw = p.yaw
		}
	}
	a.slots = arena.slots_from_loadout(&game.loadout)
	a.full = a.slots
	arena.thrower_init(&a.thrower, &a.slots)

	balloon_shader, balloon_ok := load_balloon_shader()
	arena_view_init(&a.view, balloon_shader, balloon_ok)
	effects.init(&a.fx)
	effects_view_init(&a.fx_view)
	character_pool_init(&a.pool)
	if game.art == nil {
		game.art = new(carry.Art_Store)
	}
	pointers: Pointers
	platform_pointers(&pointers)
	controls_init(&a.controls, &pointers)
	// The same clip planes as the lab: close enough to see a balloon in the hand, and far
	// enough for the outer wall from the other side of the arena.
	rlgl.SetClipPlanes(0.08, 70)
	switch {
	case a.host == nil:
		arena_toast(a, "the match could not start")
	case a.slots[0].practice:
		arena_toast(a, "practice balloon: hang your own on a hook in the lab")
	}
	return a
}

arena_unload :: proc(game: ^Game, state: rawptr) {
	a := cast(^Arena)state
	rlgl.SetClipPlanes(0.05, 4000)
	arena_view_unload(&a.view)
	character_pool_unload(&a.pool)
	effects_view_unload(&a.fx_view)
	lab_mesh_unload(&a.mesh)
	local_host_free(a.host)
	free(a.coliseum)
	free(a)
}

// What a balloon bursting looks like, by what it became: a splash is drops, an explosion a blast, and a gas a cloud that
// stays for a few seconds. Which it became is what the thrower said, worked out from the mixture in the balloon. How
// bad each one is for a player is not decided: the world does the same to a player for all of them for now.
arena_burst :: proc(a: ^Arena, b: arena.Burst) {
	color := chem.compound_color(b.compound)
	at := b.pos + {0, 0.03, 0}
	a.bursts += 1
	switch b.burst.state {
	case .Splash:
		effects.pop_scaled(&a.fx, at, color, 1, 0, ARENA_SPLASH_SCALE * (1 + b.volatility))
	case .Explode:
		effects.blast(&a.fx, at, chem.blast_power(ARENA_BLAST_SHOWN_VOLATILITY), 1, color, color, 0)
		a.blast_flash = 0.4
	case .Gas:
		puff := b.burst.kind == .Gas_Smoke ? [3]f32{0.72, 0.72, 0.74} : color
		at_cloud := 0
		if a.cloud_count < ARENA_MAX_CLOUDS {
			at_cloud = a.cloud_count
			a.cloud_count += 1
		} else {
			for i in 1 ..< ARENA_MAX_CLOUDS {
				if a.clouds[i].age > a.clouds[at_cloud].age {
					at_cloud = i
				}
			}
		}
		a.clouds[at_cloud] = {at, puff, 0, b.burst.kind, max(b.radius, ARENA_CLOUD_RADIUS_MIN)}
		effects.vent(&a.fx, at, puff)
	}
}

// Fire under the feet of every player whose jetpack burns, and a puff of dust where a dash is going.
arena_flames :: proc(a: ^Arena, view: ^arena.Match_View) {
	for i in 0 ..< view.player_count {
		p := view.players[i]
		if arena.has_move(p, arena.MOVE_JETTING) {
			effects.exhaust(&a.fx, p.pos + {0, 0.9, 0})
		}
		if arena.has_move(p, arena.MOVE_DASHING) {
			effects.steam(&a.fx, p.pos + {0, 0.3, 0}, {1, 1, 1})
		}
	}
}

// The puddles that melted bodies left: a flat green slab on the floor, as wide as the body has melted.
arena_puddles_draw :: proc(a: ^Arena) {
	for fx in a.deaths {
		if !fx.active || fx.death != .Melted {
			continue
		}
		if r := ARENA_PUDDLE_RADIUS * arena.death_pose(.Melted, fx.age).puddle; r > 0.02 {
			draw_flat_box({fx.pos.x, 0.02, fx.pos.z}, {r * 2, 0.03, r * 2}, ARENA_PUDDLE_COLOR)
		}
	}
}

// What each death that is going on does each frame: the age, and the things that come off a body by how it died, which
// are fire on a burning one, green bubbles from a melting one, sickly fumes from a suffocated one, and a splash or a puff
// of dust at the start of a soaked or a blown one.
arena_deaths_update :: proc(a: ^Arena, dt: f32) {
	for i in 0 ..< arena.MAX_PLAYERS {
		fx := &a.deaths[i]
		if !fx.active {
			continue
		}
		pose := arena.death_pose(fx.death, fx.age)
		lying := fx.pos + {0, 0.25, 0}
		switch fx.death {
		case .Burned:
			if pose.burning {
				effects.flame(&a.fx, lying)
				effects.flame(&a.fx, lying + {0, 0.3 * pose.fall, 0.5 * pose.fall})
			}
		case .Melted:
			if pose.body {
				effects.steam(&a.fx, fx.pos + {0, 1.2 * (1 - pose.melt) + 0.1, 0}, {0.55, 0.9, 0.35})
			}
		case .Suffocated:
			if pose.body {
				effects.steam(&a.fx, lying, {0.72, 0.78, 0.5})
			}
		case .Soaked, .Blown:
			if fx.age < 0.2 {
				effects.steam(&a.fx, fx.pos + {0, 0.5, 0}, fx.death == .Soaked ? [3]f32{0.8, 0.9, 1} : [3]f32{0.65, 0.6, 0.5})
			}
		case .None:
		}
		arena.death_step(fx, dt)
	}
}

// Keeps each cloud of gas coming for its few seconds, and takes it away when they are up.
arena_clouds_update :: proc(a: ^Arena, dt: f32) {
	for i := 0; i < a.cloud_count; {
		c := &a.clouds[i]
		c.age += dt
		if c.age >= arena_cloud_seconds() {
			a.cloud_count -= 1
			a.clouds[i] = a.clouds[a.cloud_count]
			continue
		}
		for _ in 0 ..< 2 {
			spot := c.at + Vec3{effects.range(&a.fx, -1, 1) * c.radius, effects.range(&a.fx, 0, 0.4), effects.range(&a.fx, -1, 1) * c.radius}
			effects.steam(&a.fx, spot, c.color)
		}
		i += 1
	}
}

// Chooses a slot, and says so when there is nothing in it.
arena_select :: proc(a: ^Arena, i: int) {
	if !arena.thrower_select(&a.thrower, &a.slots, i) {
		arena_toast(a, "slot %d has no balloon", i + 1)
	}
}

arena_update :: proc(game: ^Game, state: rawptr, dt: f32) {
	a := cast(^Arena)state
	w, h := f32(game.screen_w), f32(game.screen_h)

	pointers: Pointers
	platform_pointers(&pointers)
	if a.cheat_open {
		arena_cheat_panel(a, &pointers, w, h)
		return
	}
	// The dash button takes no finger while it is not on the screen: its box is then a point off the corner.
	dash_box := arena.dash_pad_shown(a.dash_pad) ? arena_dash_button(w, h) : [4]f32{-1, -1, 0, 0}
	buttons := [ARENA_CHEAT_BUTTON + 1][4]f32{switch_button(w, h), throw_button(w, h), slot_button(w, h, 0), slot_button(w, h, 1), slot_button(w, h, 2), arena_jump_button(w, h), dash_box, arena_reload_button(w, h), cheat_button(w, h)}
	controls_update(&a.controls, &pointers, w, h, buttons[:], 1 << THROW_BUTTON)
	if button_pressed(&a.controls, SWITCH_BUTTON) {
		game_switch(game, .Lab_Room)
		return
	}
	if a.host == nil {
		return
	}
	if button_pressed(&a.controls, ARENA_CHEAT_BUTTON) {
		a.cheat_open = true
		return
	}
	for i in 0 ..< carry.LOADOUT_SLOTS {
		if button_pressed(&a.controls, SLOT_BUTTON + i) {
			arena_select(a, i)
		}
	}

	// Looking: dragging up looks up, and dragging right turns right. The finger on the throw pad
	// turns the view too, by how far it moves, so one thumb charges, aims and throws.
	delta := a.controls.look_delta
	arena.look_turn(&a.look, delta.x * LOOK_SPEED, -delta.y * LOOK_SPEED)

	// Walking: the joystick, or the keyboard on a desktop. Pushing the stick up is forward,
	// because screen y points down.
	push := [2]f32{a.controls.stick.x, -a.controls.stick.y}
	throw_down := button_held(&a.controls, THROW_BUTTON)
	jump_down := button_held(&a.controls, JUMP_BUTTON)
	dash_pressed := button_pressed(&a.controls, DASH_BUTTON)
	reload_pressed := button_pressed(&a.controls, RELOAD_BUTTON)
	when ODIN_PLATFORM_SUBTARGET != .Android {
		if rl.IsKeyDown(.E) {
			throw_down = true
		}
		if rl.IsKeyDown(.SPACE) {
			jump_down = true
		}
		if rl.IsKeyPressed(.ONE) {
			arena_select(a, 0)
		}
		if rl.IsKeyPressed(.TWO) {
			arena_select(a, 1)
		}
		if rl.IsKeyPressed(.THREE) {
			arena_select(a, 2)
		}
		if rl.IsKeyDown(.W) || rl.IsKeyDown(.UP) {
			push.y += 1
		}
		if rl.IsKeyDown(.S) || rl.IsKeyDown(.DOWN) {
			push.y -= 1
		}
		if rl.IsKeyDown(.D) || rl.IsKeyDown(.RIGHT) {
			push.x += 1
		}
		if rl.IsKeyDown(.A) || rl.IsKeyDown(.LEFT) {
			push.x -= 1
		}
		reload_pressed ||= rl.IsKeyPressed(.R)
		// Shift dashes the way the keys push, which is at the rim whenever one is down.
		if rl.IsKeyPressed(.LEFT_SHIFT) {
			if dir, rim := arena.dash_of_stick(push / max(1, math.sqrt(push.x * push.x + push.y * push.y))); rim {
				a.dash_pad.dir = dir
				dash_pressed = true
			}
		}
	}
	if length := math.sqrt(push.x * push.x + push.y * push.y); length > 1 {
		push /= length
	}
	// Jumping and the jetpack: the second tap of the jump button, held, is the jetpack. The dash button asks for one
	// dash, and only when the dash is ready, so a press on a dim button does nothing and nothing waits for later.
	jump, jet := arena.jump_tap_update(&a.jump_tap, jump_down, dt)
	dash := arena.Dash.None
	if local, found := arena.view_player(arena.host_view(&a.table), arena.LOCAL_PLAYER); found && dash_pressed && arena.dash_ready(local) {
		dash = a.dash_pad.dir
	}
	arena.dash_pad_update(&a.dash_pad, push, dt)
	arena.host_input(&a.table, {forward = push.y, strafe = push.x, yaw = a.look.yaw, jump = jump, jet = jet, dash = dash})

	// Throwing: holding charges the throw, and letting go throws it where the player looks. A player
	// who is knocked out cannot, and a throw that was charging is let go of without throwing.
	down := arena_down(a)
	choking := arena_statuses(a) & chemistry.status_bit(.Choking) != 0
	if down || choking {
		arena.thrower_cancel(&a.thrower)
		throw_down = false
	}
	// A balloon that is thrown is used up. A reload fills the basket again after a wait, and nothing is thrown during it.
	// A press reloads a short basket, and an empty one reloads by itself.
	if reload_pressed && arena.reload_start(&a.reload, &a.thrower, &a.slots, &a.full) {
		arena_toast(a, "reloading")
		throw_down = false
	}
	if arena.reload_step(&a.reload, &a.thrower, &a.slots, &a.full, dt) {
		arena_toast(a, "the basket is full again")
	}
	if fire, power := arena.thrower_update(&a.thrower, &a.slots, throw_down && !arena.reloading(a.reload), dt); fire && !down && !choking {
		s := a.slots[a.thrower.selected]
		// The throw is bent toward a player near where it is aimed, by the assist, for the strength it was charged to.
		aimed := arena.assist_aim(arena.host_view(&a.table), &a.tracker, arena.LOCAL_PLAYER, arena.look_dir(a.look), power)
		thrown := arena.host_throw(&a.table, {slot = u8(a.thrower.selected), burst = s.burst, harm = s.harm, compound = s.compound, ml = s.ml, dir = aimed.dir, power = power})
		if !thrown {
			arena_toast(a, "the throw was refused")
		} else if !a.endless {
			arena.throw_spent(&a.thrower, &a.slots)
			if arena.reload_if_empty(&a.reload, &a.thrower, &a.slots, &a.full) {
				arena_toast(a, "out of balloons: reloading")
			}
		}
	}

	arena.host_step(&a.table, dt)
	view := arena.host_view(&a.table)
	for i in 0 ..< view.burst_count {
		arena_burst(a, view.bursts[i])
	}
	arena_watch_health(a, view)
	arena_flames(a, view)

	// Who a throw would be bent toward, for the ring: with the strength it is charged to now, a tap when it is not.
	arena.tracker_update(&a.tracker, view, dt)
	a.assist = {}
	if !down && !choking && arena.can_throw(a.reload, &a.thrower, &a.slots) {
		power := a.thrower.charging ? arena.charge_power(a.thrower.charge) : arena.POWER_MIN
		a.assist = arena.assist_aim(view, &a.tracker, arena.LOCAL_PLAYER, arena.look_dir(a.look), power)
	}

	eye := Vec3{0, arena.EYE_HEIGHT, 0}
	if p, found := arena.view_player(view, arena.LOCAL_PLAYER); found {
		eye = arena.eye_of(p)
	}
	arena_view_update(&a.view, &a.slots, a.thrower.selected, game.art, view_basis(eye, a.look), dt)
	character_pool_update(&a.pool, view, arena.LOCAL_PLAYER, dt)

	arena_clouds_update(a, dt)
	arena_deaths_update(a, dt)
	effects.step(&a.fx, dt)
	a.blast_flash *= 1 - min(dt * 4, 1)
	a.hurt_flash *= 1 - min(dt * 3, 1)
	a.hit_marker = max(a.hit_marker - dt * 3, 0)
	a.toast_timer = max(a.toast_timer - dt, 0)
}

// The statuses on the local player, one bit each, burning first.
arena_statuses :: proc(a: ^Arena) -> u8 {
	if a.host == nil {
		return 0
	}
	p, found := arena.view_player(arena.host_view(&a.table), arena.LOCAL_PLAYER)
	return found ? p.statuses : 0
}

// Whether the local player is knocked out.
arena_down :: proc(a: ^Arena) -> bool {
	if a.host == nil {
		return false
	}
	p, found := arena.view_player(arena.host_view(&a.table), arena.LOCAL_PLAYER)
	return found && arena.knocked_out(p)
}

// Notices whose hit points went down or who was knocked out or came back, since the frame before:
// a red flash when the local player is hit, a cross at the crosshair when somebody else is, and
// a line of text for a knock-out. Who threw is not known to the view, and with one other player in
// the match it is the local player's balloon that hurt them.
arena_watch_health :: proc(a: ^Arena, view: ^arena.Match_View) {
	for i in 0 ..< view.player_count {
		p := view.players[i]
		id := int(p.id) % arena.MAX_PLAYERS
		if a.hp_known[id] {
			before := a.last_hp[id]
			if p.hp < before {
				lost := f32(before - p.hp) / f32(arena.MAX_HEALTH)
				if p.id == arena.LOCAL_PLAYER && lost < 0.03 {
					// A status taking a hit point at a time is a small flash and not a hit.
					a.hurt_flash = max(a.hurt_flash, 0.12)
				} else if p.id == arena.LOCAL_PLAYER {
					a.hurt_flash = clamp(0.35 + lost * 2, 0, 0.9)
				} else {
					a.hit_marker = 1
				}
				if p.hp == 0 {
					arena.death_start(&a.deaths[id], p)
					if p.id == arena.LOCAL_PLAYER {
						arena_toast(a, "you were knocked out")
					} else {
						arena_toast(a, "player %d knocked out", p.id + 1)
					}
				}
			} else if before == 0 && p.hp > 0 && p.id == arena.LOCAL_PLAYER {
				arena_toast(a, "back on your feet")
			}
		}
		a.last_hp[id] = p.hp
		a.hp_known[id] = true
	}
}

arena_camera :: proc(a: ^Arena) -> rl.Camera3D {
	eye := Vec3{0, arena.EYE_HEIGHT, 0}
	if a.host != nil {
		if p, found := arena.view_player(arena.host_view(&a.table), arena.LOCAL_PLAYER); found {
			eye = arena.eye_of(p)
		}
	}
	// A blast knocks the view a little to the side and up, and it settles again.
	v := view_basis(eye, a.look)
	knock := effects.look_shake(&a.fx)
	forward := arena.look_dir(a.look) + v.right * knock.x + v.up * knock.y
	return rl.Camera3D{position = eye, target = eye + forward, up = {0, 1, 0}, fovy = ARENA_FOV, projection = .PERSPECTIVE}
}

arena_draw :: proc(game: ^Game, state: rawptr) {
	a := cast(^Arena)state
	rl.ClearBackground(ARENA_SKY)
	camera := arena_camera(a)
	if a.mesh.lit {
		blast_light_set(a.mesh.material.shader, a.mesh.blast, &a.fx)
	}
	rl.BeginMode3D(camera)
	lab_mesh_draw(&a.mesh, camera.position)
	if a.host != nil {
		view := arena.host_view(&a.table)
		arena_view_draw(&a.view, view, &a.slots, a.thrower.selected, arena.LOCAL_PLAYER, camera.position, a.thrower.cooldown <= 0, view_basis(camera.position, a.look), !arena_down(a))
		character_pool_draw(&a.pool, view, arena.LOCAL_PLAYER, a.mesh.material, &a.deaths)
		arena_puddles_draw(a)
	}
	forward := linalg_normalize(camera.target - camera.position)
	cam_right := linalg_normalize(linalg_cross(forward, {0, 1, 0}))
	cam_up := linalg_cross(cam_right, forward)
	if a.host != nil {
		character_bars_draw(arena.host_view(&a.table), arena.LOCAL_PLAYER, forward, cam_right, cam_up)
	}
	effects_draw(&a.fx_view, &a.fx, cam_right, cam_up)
	rl.EndMode3D()
}

arena_draw_ui :: proc(game: ^Game, state: rawptr) {
	a := cast(^Arena)state
	w, h := f32(game.screen_w), f32(game.screen_h)
	size := max(i32(18), game.screen_h / 36)
	draw_switch_button(w, h, "lab")
	when ODIN_PLATFORM_SUBTARGET == .Android {
		rl.DrawText("left thumb walks (all the way out shows dash), right thumb looks, round pad throws, tap jump twice to fly, empty reloads itself", 20, 20, size, {40, 52, 66, 255})
	} else {
		rl.DrawText("WASD walk, shift dashes, mouse looks, space jumps (twice and hold to fly), E or the round pad throws, R reloads, 1 2 3 choose", 20, 20, size, {40, 52, 66, 255})
	}
	rl.DrawFPS(20, 20 + size + 8)
	if a.host != nil {
		air_buf: [32]u8
		in_air := arena.host_view(&a.table).balloon_count
		rl.DrawText(text_in(air_buf[:], "in the air: %d, burst: %d", in_air, a.bursts), 20, 20 + size * 2 + 16, size, {40, 52, 66, 255})
	}
	draw_arena_crosshair(w, h)
	draw_flash(w, h, {255, 240, 200, 200}, a.blast_flash)
	draw_flash(w, h, {220, 40, 30, 200}, a.hurt_flash)
	draw_hit_marker(w, h, a.hit_marker)

	for i in 0 ..< carry.LOADOUT_SLOTS {
		draw_slot_button(w, h, i, a.slots[i], i == a.thrower.selected)
	}
	down := arena_down(a)
	choking := arena_statuses(a) & chemistry.status_bit(.Choking) != 0
	draw_throw_button(w, h, &a.thrower, &a.slots, down || choking)
	local_hp := arena.MAX_HEALTH
	face, jump_usable, fuel, dash_ready := arena.Jump_Face.Jump, true, f32(1), true
	if a.host != nil {
		if p, found := arena.view_player(arena.host_view(&a.table), arena.LOCAL_PLAYER); found {
			local_hp = p.hp
			face, jump_usable = arena.jump_face(p)
			fuel = p.fuel
			dash_ready = arena.dash_ready(p)
		}
	}
	draw_health_bar(w, h, local_hp)
	draw_fuel_bar(w, h, fuel)
	if a.host != nil && a.assist.candidate {
		if target, found := arena.view_player(arena.host_view(&a.table), a.assist.target); found {
			camera := arena_camera(a)
			forward := linalg_normalize(camera.target - camera.position)
			right := linalg_normalize(linalg_cross(forward, {0, 1, 0}))
			up := linalg_cross(right, forward)
			if nx, ny, depth, ok := arena.project_point(camera.position, forward, right, up, target.pos + {0, arena.BOT_CHEST, 0}, ARENA_FOV, w / h); ok {
				draw_assist_ring(w, h, nx, ny, depth, a.assist.active)
			}
		}
	}
	draw_status_line(w, h, arena_statuses(a))
	if down {
		draw_text_centered("knocked out", i32(w * 0.5), i32(h * 0.38), size * 3, {235, 70, 60, 255})
		draw_text_centered("back in a moment", i32(w * 0.5), i32(h * 0.38) + size * 3 + 8, size, {40, 52, 66, 255})
	}
	draw_arena_jump_button(w, h, face, jump_usable)
	draw_arena_reload_button(w, h, arena.reloading(a.reload), arena.basket_short(&a.slots, &a.full))
	if arena.dash_pad_shown(a.dash_pad) {
		draw_arena_dash_button(w, h, a.dash_pad.dir, dash_ready)
	}
	if arena.slot_usable(&a.slots, a.thrower.selected) {
		s := a.slots[a.thrower.selected]
		line_buf: [96]u8
		text := text_in(line_buf[:], "slot %d: %v, %d ml, %s (%s)%v", a.thrower.selected + 1, chem.compound_name(s.compound), s.ml, chemistry.balloon_state_name(s.burst.state), chemistry.burst_kind_name(s.burst.kind), s.practice ? " (practice)" : "")
		g := throw_button(w, h)
		draw_text_centered(text, i32(w * 0.5), i32(g.y) - i32(size) * 3, size, {20, 28, 40, 255})
	}
	draw_toast(w, h, cstring(raw_data(a.toast[:])), a.toast_timer)
	controls_draw(&a.controls, w, h)
	if a.host != nil {
		draw_cheat_button(w, h)
	}
	if a.cheat_open {
		labels: [ARENA_CHEATS]cstring
		lit: [ARENA_CHEATS]bool
		for b, i in arena.TEST_BALLOONS {
			labels[i] = b.name
		}
		labels[ARENA_CHEATS - 2], lit[ARENA_CHEATS - 2] = "bots stand still", a.host.bots_still
		labels[ARENA_CHEATS - 1], lit[ARENA_CHEATS - 1] = "endless balloons", a.endless
		draw_cheat_panel(w, h, "arena cheats: pick a balloon", labels[:], lit[:])
	}
}

ARENA_CHEATS :: len(arena.TEST_BALLOONS) + 2 // the test balloons, then the two switches

// The cheats of the arena. A test balloon fills the basket with one effect. The two switches stay until tapped again.
// The match waits while the panel is open.
arena_cheat_panel :: proc(a: ^Arena, pointers: ^Pointers, w, h: f32) {
	picked, closed := cheat_press(w, h, ARENA_CHEATS)
	switch {
	case picked < 0:
	case picked == ARENA_CHEATS - 2:
		a.host.bots_still = !a.host.bots_still
	case picked == ARENA_CHEATS - 1:
		a.endless = !a.endless
	case arena.fill_with_test_balloon(&a.thrower, &a.slots, &a.full, picked):
		a.reload = {}
		list := arena.TEST_BALLOONS
		arena_toast(a, "cheat: the basket holds %v", list[picked].name)
		closed = true
	}
	if closed {
		a.cheat_open = false
		controls_init(&a.controls, pointers)
	}
}
