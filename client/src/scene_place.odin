// ============================================================================
// NOTICE: Full documentation, design decisions, and fix history for this file
// live in docs/client.md, section "scene_place.odin"
// ============================================================================

package main

import "lab"
import rl "vendor:raylib"
import "vendor:raylib/rlgl"

// The scene of a place of the building that is not the lab: the hallway and the rooms off it. A place is made when the
// player comes into it and let go when they go out, and while they are in it there is nothing else in the world:
// not the lab, and not the rooms they have left. The player walks about it with the same controls as in the lab,
// and walking into the floor of a door takes them through it (`game_go_door`).

Place_State :: struct {
	place:    lab.Place,
	layout:   lab.Layout,
	player:   lab.Player,
	mesh:     Lab_Mesh,
	controls: Controls,
	doors:    Door_Anims, // how far open each door is
	through:  int, // the door the player has walked into and is going through, or -1
}

hallway_load :: proc(game: ^Game) -> rawptr {
	return place_load(game, .Hallway)
}

shop_load :: proc(game: ^Game) -> rawptr {
	return place_load(game, .Shop)
}

range_load :: proc(game: ^Game) -> rawptr {
	return place_load(game, .Range)
}

broker_load :: proc(game: ^Game) -> rawptr {
	return place_load(game, .Broker)
}

// Makes the place: its walls and doors and lights as one mesh, the player at the door that they came through or at the
// first door of the place if they were not sent, and the controls.
place_load :: proc(game: ^Game, p: lab.Place) -> rawptr {
	ps := new(Place_State)
	ps.place = p
	ps.through = -1
	lab.build_place(&ps.layout, p)
	lab.player_init(&ps.player, &ps.layout)
	if door, ok := game_take_arrival(game, p); ok {
		x, z, yaw := lab.door_arrival(p, door)
		ps.player.x, ps.player.z, ps.player.yaw = x, z, yaw
	}
	ps.doors = doors_anim_start(p, ps.player.x, ps.player.z)
	shader, ok := load_lab_shader()
	lab_mesh_init(&ps.mesh, &ps.layout, shader, ok)
	pointers: Pointers
	platform_pointers(&pointers)
	controls_init(&ps.controls, &pointers)
	rlgl.SetClipPlanes(0.08, 70) // as in the lab, which is as small as this
	return ps
}

place_update :: proc(game: ^Game, state: rawptr, dt: f32) {
	ps := cast(^Place_State)state
	doors_anim_step(&ps.doors, ps.place, ps.player.x, ps.player.z, dt)
	if game_door_busy(game) {
		// On the way through a door: the player walks on through it while the screen goes black, and does nothing else.
		if ps.through >= 0 {
			shape := lab.place_shape(ps.place)
			ps.player.x, ps.player.z = lab.door_walk_through(shape, shape.doors[ps.through], ps.player.x, ps.player.z, lab.DOOR_WALK_MS * dt)
		}
		return
	}
	w, h := f32(rl.GetScreenWidth()), f32(rl.GetScreenHeight())
	pointers: Pointers
	platform_pointers(&pointers)
	controls_update(&ps.controls, &pointers, w, h, [][4]f32{})
	delta := ps.controls.look_delta
	lab.player_look(&ps.player, delta.x * LOOK_SPEED, -delta.y * LOOK_SPEED)
	push := [2]f32{ps.controls.stick.x, -ps.controls.stick.y}
	when ODIN_PLATFORM_SUBTARGET != .Android {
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
	}
	forward := lab.player_flat_forward(&ps.player)
	right := lab.player_flat_right(&ps.player)
	lab.player_move(&ps.player, &ps.layout, right * push.x + forward * push.y, dt)
	lab.player_update_air(&ps.player, dt)
	shape := lab.place_shape(ps.place)
	if i, hit := lab.door_hit(shape, ps.player.x, ps.player.z); hit {
		d := shape.doors[i]
		ps.through = i
		game_go_door(game, d.to, d.arrives)
	}
}

place_draw :: proc(game: ^Game, state: rawptr) {
	ps := cast(^Place_State)state
	rl.ClearBackground(FOG_COLOR)
	p := &ps.player
	eye := Vec3{p.x, lab.player_eye_y(p), p.z}
	camera := rl.Camera3D {
		position   = eye,
		target     = eye + lab.player_forward(p),
		up         = {0, 1, 0},
		fovy       = ROOM_FOV,
		projection = .PERSPECTIVE,
	}
	rl.BeginMode3D(camera)
	lab_mesh_draw(&ps.mesh, camera.position)
	doors_draw(ps.place, &ps.doors)
	rl.EndMode3D()
}

place_draw_ui :: proc(game: ^Game, state: rawptr) {
	ps := cast(^Place_State)state
	w, h := f32(game.screen_w), f32(game.screen_h)
	size := max(i32(18), game.screen_h / 36)
	text: cstring = ps.place == .Hallway ? "hallway" : "nothing here yet"
	if ps.place != .Hallway {
		line: [64]u8
		text = text_in(line[:], "%s: nothing here yet", lab.place_name(ps.place))
	}
	rl.DrawText(text, 20, 20, size, {40, 52, 66, 255})
	draw_door_hint(w, h, ps.place, ps.player.x, ps.player.z)
	controls_draw(&ps.controls, w, h)
}

place_unload :: proc(game: ^Game, state: rawptr) {
	ps := cast(^Place_State)state
	rlgl.SetClipPlanes(0.05, 4000)
	lab_mesh_unload(&ps.mesh)
	free(ps)
}
