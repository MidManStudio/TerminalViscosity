// ============================================================================
// NOTICE: Full documentation, design decisions, and fix history for this file
// live in docs/client.md, section "scene.odin"
// ============================================================================

package main

import "carry"
import "core:fmt"
import "economy"
import "lab"
import rl "vendor:raylib"
import "store"

// Every screen of the game is a scene, as in Unity: it loads its own
// resources, updates and draws each frame, and unloads when the game moves on.
Scene_Id :: enum {
	Lab_Room, // the chemistry lab, walked around in first person
	Balloon_Lab, // the balloon on its own, for grabbing and dropping
	Sim_Bench, // times the liquid simulation on the device
	Arena, // the coliseum, with balloons to throw
	Hallway, // the hallway of the lab building, that its rooms open on
	Shop, // the rooms off the hallway, empty so far
	Range,
	Broker,
}

// Scripted pointer input for headless runs, so CI and screenshots can show the
// balloon held by its tip without anyone dragging it.
Demo_Mode :: enum {
	None,
	Hang, // lift the balloon by its tip and hold it
	Swing, // lift it, then sway it side to side
}

// State shared by every scene.
Game :: struct {
	screen_w:   i32,
	screen_h:   i32,
	fx:         HeatShader,
	target:     rl.RenderTexture2D, // scenes draw their 3D view here
	scene:      Scene_Id,
	state:      rawptr, // owned by the current scene
	next:       Scene_Id,
	switching:  bool,
	frame:      int,
	demo:       Demo_Mode,
	store:      store.Store, // the local database and the result of its start-up check
	heat_strength: f32, // how strongly the heat-distortion pass wobbles the picture
	loadout: carry.Loadout, // the balloons the player has made, which outlive a visit to the lab
	art: ^carry.Art_Store, // the drawings on them, which go with them
	arrival: Arrival, // where the player comes out when a door has taken them to another place
	fade: f32, // how black the screen is, from 0 to 1, while a door takes the player to another place
	fade_phase: Fade_Phase,
	fade_to: lab.Place,
	lab_memory: ^Lab_Memory, // the lab as the player left it, while they are in the rest of the building
	econ: economy.Economy, // the player's money and the contract on the board, which outlive every scene
	carried: carry.Prop, // the vessel in the player's hands while they are out of the lab, when `has_carried`
	has_carried: bool,
	notice: [64]u8, // a line for the top left corner, such as that a contract ran out
	notice_timer: f32,
}

// Puts a line in the top left corner for a few seconds.
game_notice :: proc(game: ^Game, format: string, args: ..any) {
	line := fmt.bprintf(game.notice[:len(game.notice) - 1], format, ..args)
	game.notice[len(line)] = 0
	game.notice_timer = 4
}

// The door that a player comes out of in the place they are going to. It is read by the scene of that place when it
// loads, which takes it.
Arrival :: struct {
	valid: bool,
	place: lab.Place,
	door:  int,
}

// A door takes a second to take the player through: the screen goes black, the place they leave is let go and the one
// they go to is made, and the screen comes back.
Fade_Phase :: enum {
	None,
	Out, // going black, with the player waiting
	In, // coming back
}

FADE_SECONDS :: f32(0.4) // each way

// How black the screen is for a `fade` from 0 to 1, from 0 to 255 for the black that is drawn over it: eased, so that it
// goes black and comes back gently.
fade_alpha :: proc(fade: f32) -> u8 {
	return u8(lab.door_ease(fade) * 255)
}

// What the lab keeps while the player is out of it, which is what is on the counters and in the stations. The rest of
// the lab is the stock and the loadout, which are saved in files, and the world, which is made again.
Lab_Memory :: struct {
	props:     carry.Props,
	filler:    carry.Filler,
	oven:      carry.Oven,
	still:     carry.Still,
	health:    carry.Health,
	first_aid: carry.First_Aid,
}

// The five calls a scene answers. `draw` renders into game.target, which the
// heat-distortion pass then puts on screen, and `draw_ui` draws straight onto
// the screen after that, so text is never distorted.
Scene :: struct {
	load:    proc(game: ^Game) -> rawptr,
	update:  proc(game: ^Game, state: rawptr, dt: f32),
	draw:    proc(game: ^Game, state: rawptr),
	draw_ui: proc(game: ^Game, state: rawptr),
	unload:  proc(game: ^Game, state: rawptr),
}

scene_procs :: proc(id: Scene_Id) -> Scene {
	switch id {
	case .Lab_Room:
		return {load = room_load, update = room_update, draw = room_draw, draw_ui = room_draw_ui, unload = room_unload}
	case .Balloon_Lab:
		return {load = lab_load, update = lab_update, draw = lab_draw, draw_ui = lab_draw_ui, unload = lab_unload}
	case .Sim_Bench:
		return {load = bench_load, update = bench_update, draw = bench_draw, draw_ui = bench_draw_ui, unload = bench_unload}
	case .Arena:
		return {load = arena_load, update = arena_update, draw = arena_draw, draw_ui = arena_draw_ui, unload = arena_unload}
	case .Hallway:
		return {load = hallway_load, update = place_update, draw = place_draw, draw_ui = place_draw_ui, unload = place_unload}
	case .Shop:
		return {load = shop_load, update = place_update, draw = place_draw, draw_ui = place_draw_ui, unload = place_unload}
	case .Range:
		return {load = range_load, update = place_update, draw = place_draw, draw_ui = place_draw_ui, unload = place_unload}
	case .Broker:
		return {load = broker_load, update = place_update, draw = place_draw, draw_ui = place_draw_ui, unload = place_unload}
	}
	return {}
}

// The scene of a place of the building, which is the only one of them that exists while the player is in it.
place_scene :: proc(p: lab.Place) -> Scene_Id {
	switch p {
	case .Lab:
		return .Lab_Room
	case .Hallway:
		return .Hallway
	case .Shop:
		return .Shop
	case .Range:
		return .Range
	case .Broker:
		return .Broker
	}
	return .Lab_Room
}

// The place that a scene is, and whether it is one of the building's.
scene_place :: proc(id: Scene_Id) -> (place: lab.Place, ok: bool) {
	for p in lab.Place {
		if place_scene(p) == id {
			return p, true
		}
	}
	return .Lab, false
}

// The player has walked into the floor of a door. The screen goes black over the next quarter of a second, and then the
// place they leave is let go and place `to` is made, with the player coming out of its door number `door`. A door
// does nothing while one is already taking the player.
game_go_door :: proc(game: ^Game, to: lab.Place, door: int) {
	if game.fade_phase != .None {
		return
	}
	game.arrival = {true, to, door}
	game.fade_to = to
	game.fade_phase = .Out
}

// Whether the player is on the way through a door and the scene they are in should stand still.
game_door_busy :: proc(game: ^Game) -> bool {
	return game.fade_phase == .Out
}

// The door that the player comes out of, if they were taken through one to this place, and the arrival is used up.
game_take_arrival :: proc(game: ^Game, place: lab.Place) -> (door: int, ok: bool) {
	if !game.arrival.valid || game.arrival.place != place {
		return 0, false
	}
	game.arrival.valid = false
	return game.arrival.door, true
}

// Takes the screen black and back for a door. When it is black it asks for the other place, and the switch is made at
// the end of the frame, as all of them are.
game_fade_step :: proc(game: ^Game, dt: f32) {
	switch game.fade_phase {
	case .None:
	case .Out:
		game.fade = min(game.fade + dt / FADE_SECONDS, 1)
		if game.fade >= 1 {
			game_switch(game, place_scene(game.fade_to))
			game.fade_phase = .In
		}
	case .In:
		game.fade = max(game.fade - dt / FADE_SECONDS, 0)
		if game.fade <= 0 {
			game.fade_phase = .None
		}
	}
}

// Starts a scene right away. Used for the first one.
game_enter :: proc(game: ^Game, id: Scene_Id) {
	game.scene = id
	game.state = scene_procs(id).load(game)
	game.switching = false
}

// Asks to move to another scene. It happens at the end of the frame, so a
// scene never unloads itself in the middle of its own update.
game_switch :: proc(game: ^Game, id: Scene_Id) {
	game.next = id
	game.switching = true
}

game_finish_switch :: proc(game: ^Game) {
	if !game.switching {
		return
	}
	scene_procs(game.scene).unload(game, game.state)
	game_enter(game, game.next)
}

game_leave :: proc(game: ^Game) {
	scene_procs(game.scene).unload(game, game.state)
	game.state = nil
}
