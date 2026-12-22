// ============================================================================
// NOTICE: Full documentation, design decisions, and fix history for this file
// live in docs/client.md, section "main.odin"
// ============================================================================

package main

import "core:os"
import "core:strconv"
import "core:strings"
import rl "vendor:raylib"
import "store"

// Desktop window size. Android ignores it and uses the full screen.
WINDOW_W :: 1280
WINDOW_H :: 720

Options :: struct {
	max_frames: int, // 0 means run until the window closes
	screenshot: string,
	width:      i32,
	height:     i32,
	fixed_step: bool, // every frame advances the game by exactly 1/60 s
	demo:       Demo_Mode,
	scene:      Scene_Id,
}

main :: proc() {
	opts := Options {
		width  = WINDOW_W,
		height = WINDOW_H,
		scene  = .Lab_Room,
	}
	args: []string
	if len(os.args) > 1 {
		args = os.args[1:]
	}
	for i := 0; i < len(args); i += 1 {
		switch args[i] {
		case "--selftest":
			os.exit(selftest())
		case "--frames":
			if i + 1 < len(args) {
				i += 1
				opts.max_frames, _ = strconv.parse_int(args[i])
			}
		case "--screenshot":
			if i + 1 < len(args) {
				i += 1
				opts.screenshot = args[i]
			}
		case "--size":
			// Window size as WIDTHxHEIGHT, handy for trying a phone's wide screen on a desktop.
			if i + 1 < len(args) {
				i += 1
				parts := strings.split(args[i], "x", context.temp_allocator)
				if len(parts) == 2 {
					w, _ := strconv.parse_int(parts[0])
					h, _ := strconv.parse_int(parts[1])
					if w > 0 && h > 0 {
						opts.width, opts.height = i32(w), i32(h)
					}
				}
			}
		case "--fixed-step":
			opts.fixed_step = true
		case "--scene":
			if i + 1 < len(args) {
				i += 1
				switch args[i] {
				case "room":
					opts.scene = .Lab_Room
				case "balloon":
					opts.scene = .Balloon_Lab
				case "bench":
					opts.scene = .Sim_Bench
				case "arena":
					opts.scene = .Arena
				case "hall":
					opts.scene = .Hallway
				case "shop":
					opts.scene = .Shop
				case "range":
					opts.scene = .Range
				case "broker":
					opts.scene = .Broker
				}
			}
		case "--demo":
			if i + 1 < len(args) {
				i += 1
				switch args[i] {
				case "hang":
					opts.demo = .Hang
				case "swing":
					opts.demo = .Swing
				}
			}
		}
	}
	run(opts)
}

// Opens the window and runs the scenes. With max_frames > 0 it exits after
// that many frames, saving a screenshot first when a path is given. CI uses
// this to prove rendering works.
run :: proc(opts: Options) {
	when ODIN_PLATFORM_SUBTARGET != .Android {
		rl.SetConfigFlags({.MSAA_4X_HINT})
	}
	rl.InitWindow(opts.width, opts.height, "Terminal Viscosity")
	defer rl.CloseWindow()
	rl.SetTargetFPS(60)

	// Lay everything out from the real screen size, so the same code fits a
	// desktop window and a phone screen.
	game := Game {
		screen_w = rl.GetScreenWidth(),
		screen_h = rl.GetScreenHeight(),
		demo     = opts.demo,
		// The wobble belongs to blasts. It is off until something calls for it.
		heat_strength = 0,
	}
	game.fx = load_heat_shader()
	defer unload_heat_shader(&game.fx)
	game.target = rl.LoadRenderTexture(game.screen_w, game.screen_h)
	defer rl.UnloadRenderTexture(game.target)

	// Prove the local database works before any scene starts. It cannot stop
	// the game: a failure becomes a line of text on the overlay.
	store.run_check(&game.store, raylib_files(), mdix_library_path())
	saves_library = &game.store.mdix

	// The balloons the player made last time.
	loadout_load(&game)
	money_load(&game)
	defer money_save(&game)

	game_enter(&game, opts.scene)
	defer game_leave(&game)
	defer free(game.lab_memory)

	for !rl.WindowShouldClose() {
		dt := PHYSICS_DT if opts.fixed_step else min(rl.GetFrameTime(), 0.1)
		game_money_step(&game, dt)
		scene := scene_procs(game.scene)
		scene.update(&game, game.state, dt)

		rl.BeginTextureMode(game.target)
		scene.draw(&game, game.state)
		rl.EndTextureMode()

		rl.BeginDrawing()
		rl.ClearBackground(rl.BLACK)
		draw_scene(&game.fx, game.target, game.heat_strength)
		scene.draw_ui(&game, game.state)
		if game.fade > 0 {
			rl.DrawRectangle(0, 0, game.screen_w, game.screen_h, {0, 0, 0, fade_alpha(game.fade)})
		}
		rl.EndDrawing()

		game.frame += 1
		game_fade_step(&game, dt)
		game_finish_switch(&game)
		if opts.max_frames > 0 && game.frame >= opts.max_frames {
			if opts.screenshot != "" {
				path := strings.clone_to_cstring(opts.screenshot)
				defer delete(path)
				rl.TakeScreenshot(path)
			}
			break
		}
	}
}
