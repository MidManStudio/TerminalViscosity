// ============================================================================
// NOTICE: Full documentation, design decisions, and fix history for this file
// live in docs/client.md, section "scene_place.odin"
// ============================================================================

package main

import "carry"
import "core:fmt"
import "economy"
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
	props:    carry.Props, // the vessel that the player carries through the building, at most one, and the same one as `game.carried`
	hands:    carry.Hands,
	meshes:   Prop_Meshes, // what a vessel and the hands are drawn from, made only while a vessel is carried
	carrying: bool, // whether a vessel is in the hands
	spot:     carry.Broker_Spot, // in the broker's room, what the crosshair is on
	plan:     carry.Broker_Plan, // and what the grab button would do there
	at_counter: bool, // in the shop, the crosshair is on the counter
	shop_open:  bool, // the screen of the shop is showing, and the player stands still
	toast:    [64]u8,
	toast_timer: f32,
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
	carry.props_init(&ps.props)
	if game.has_carried && carry.give_held(&ps.props, game.carried) {
		prop_meshes_init(&ps.meshes)
		ps.carrying = true
	}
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
	ps.toast_timer = max(ps.toast_timer - dt, 0)
	if game_door_busy(game) {
		// On the way through a door: the player walks on through it while the screen goes black, and does nothing else.
		if ps.through >= 0 {
			shape := lab.place_shape(ps.place)
			ps.player.x, ps.player.z = lab.door_walk_through(shape, shape.doors[ps.through], ps.player.x, ps.player.z, lab.DOOR_WALK_MS * dt)
		}
		place_hold(ps, dt)
		return
	}
	w, h := f32(rl.GetScreenWidth()), f32(rl.GetScreenHeight())
	pointers: Pointers
	platform_pointers(&pointers)
	if ps.shop_open {
		place_shop_panel(game, ps, &pointers, w, h)
		return
	}
	buttons: [1][4]f32
	button_count := 0
	if ps.place == .Broker || ps.place == .Shop {
		buttons[0], button_count = grab_button(w, h), 1 // the one button of the room
	}
	controls_update(&ps.controls, &pointers, w, h, buttons[:button_count])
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
	place_hold(ps, dt)
	if ps.place == .Broker {
		ps.spot = carry.broker_aim(carry.view_of(&ps.player))
		ps.plan = carry.broker_plan(&game.econ, &ps.props, ps.spot)
		grab := button_pressed(&ps.controls, 0)
		when ODIN_PLATFORM_SUBTARGET != .Android {
			grab = grab || rl.IsKeyPressed(.E)
		}
		if grab {
			place_broker_done(game, ps, carry.broker_use(&game.econ, &ps.props, ps.spot))
		}
	}
	if ps.place == .Shop {
		ps.at_counter = carry.shop_aim(carry.view_of(&ps.player))
		grab := button_pressed(&ps.controls, 0)
		when ODIN_PLATFORM_SUBTARGET != .Android {
			grab = grab || rl.IsKeyPressed(.E)
		}
		if grab && ps.at_counter {
			ps.shop_open = true
		}
	}
	shape := lab.place_shape(ps.place)
	if i, hit := lab.door_hit(shape, ps.player.x, ps.player.z); hit {
		d := shape.doors[i]
		ps.through = i
		game_go_door(game, d.to, d.arrives)
	}
}

// Keeps the vessel that is carried in the hands, in front of the eyes, and the hands round it.
place_hold :: proc(ps: ^Place_State, dt: f32) {
	if !ps.carrying {
		return
	}
	carry.hold_free(&ps.props.items[0], carry.view_of(&ps.player), ps.player.yaw)
	carry.hands_update(&ps.hands, .Holding, dt)
}

place_toast :: proc(ps: ^Place_State, format: string, args: ..any) {
	line := fmt.bprintf(ps.toast[:len(ps.toast) - 1], format, ..args)
	ps.toast[len(line)] = 0
	ps.toast_timer = 3.5
}

// After the grab button did something in the broker's room: the money and the clock are written, the vessel that is
// carried is the one that was emptied, and a line says what was done.
place_broker_done :: proc(game: ^Game, ps: ^Place_State, done: carry.Broker_Plan) {
	switch done.action {
	case .Accept:
		place_toast(ps, "contract taken, %d minutes", int(economy.CONTRACT_SECONDS / 60))
	case .Sell:
		place_toast(ps, "sold for $%d", done.value)
	case .Deliver:
		place_toast(ps, "contract delivered, $%d", done.value)
	case .Nothing, .Taken, .Empty, .Worthless:
		return
	}
	money_save(game)
	if ps.carrying {
		game.carried = ps.props.items[0]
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
	if ps.carrying {
		view := carry.view_of(p)
		grip, radius := carry.grip_of(&ps.props, view)
		placed: [carry.MAX_HAND_PARTS]carry.Placed
		count := carry.hands_place(&ps.hands, view, grip, radius, &placed)
		hands_draw(&ps.meshes, ps.mesh.material, placed[:count])
		props_draw_caps(&ps.meshes, ps.mesh.material, &ps.props)
		props_draw_liquids(&ps.meshes, &ps.props, camera.position)
		props_draw_glass(&ps.meshes, ps.mesh.material, &ps.props, camera.position)
	}
	rl.EndMode3D()
}

place_draw_ui :: proc(game: ^Game, state: rawptr) {
	ps := cast(^Place_State)state
	w, h := f32(game.screen_w), f32(game.screen_h)
	size := max(i32(18), game.screen_h / 36)
	text: cstring = ps.place == .Hallway ? "hallway" : "nothing here yet"
	if ps.place == .Broker {
		text = "broker"
	} else if ps.place == .Shop {
		text = "shop"
	} else if ps.place != .Hallway {
		line: [64]u8
		text = text_in(line[:], "%s: nothing here yet", lab.place_name(ps.place))
	}
	rl.DrawText(text, 20, 20, size, {40, 52, 66, 255})
	draw_money(game, 20 + size + 8, size)
	draw_door_hint(w, h, ps.place, ps.player.x, ps.player.z)
	if ps.place == .Broker {
		crosshair := carry.State.Idle
		if ps.spot != .None {
			crosshair = .Reaching
		} else if ps.carrying {
			crosshair = .Holding
		}
		draw_crosshair(w, h, crosshair)
		label_buf: [32]u8
		label, ready := broker_label(ps.plan, label_buf[:])
		draw_station_button(w, h, label, ready)
		if ps.spot == .Board {
			draw_board_readout(w, h, &game.econ)
		}
	}
	if ps.place == .Shop {
		draw_crosshair(w, h, ps.at_counter ? .Reaching : (ps.carrying ? .Holding : .Idle))
		draw_station_button(w, h, "shop", ps.at_counter)
	}
	controls_draw(&ps.controls, w, h)
	if ps.shop_open {
		draw_shop_panel(w, h, &game.econ)
	}
	draw_toast(w, h, cstring(raw_data(ps.toast[:])), ps.toast_timer) // over the shop's screen too
}

place_unload :: proc(game: ^Game, state: rawptr) {
	ps := cast(^Place_State)state
	rlgl.SetClipPlanes(0.05, 4000)
	if ps.carrying {
		game.carried = ps.props.items[0] // what was emptied or not, it goes on with the player
		prop_meshes_unload(&ps.meshes)
	}
	lab_mesh_unload(&ps.mesh)
	free(ps)
}

// The screen of the shop: a tap on a thing buys it, and close goes back to the room.
place_shop_panel :: proc(game: ^Game, ps: ^Place_State, pointers: ^Pointers, w, h: f32) {
	picked, closed := panel_press(w, h, len(economy.Shop_Item))
	if picked >= 0 {
		item := economy.Shop_Item(picked)
		switch economy.shop_buy(&game.econ, item) {
		case .None:
			money_save(game)
			place_toast(ps, "bought a %s for $%d", shop_name(item), economy.shop_price(item))
		case .No_Money:
			place_toast(ps, "not enough money")
		case .Full:
			place_toast(ps, "there is no room for another")
		}
	}
	if closed {
		ps.shop_open = false
		controls_init(&ps.controls, pointers) // the finger that closed it must not start walking
	}
}
