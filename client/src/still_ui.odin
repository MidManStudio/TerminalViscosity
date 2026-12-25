// ============================================================================
// NOTICE: Full documentation, design decisions, and fix history for this file
// live in docs/client.md, section "still_ui.odin"
// ============================================================================

package main

import "carry"
import "core:fmt"
import "lab"
import rl "vendor:raylib"
import "vendor:raylib/rlgl"

// The screen of the water still, with its one big button, and the parts of the still in the lab that change.

still_action_button :: proc(w, h: f32) -> [4]f32 {
	p := book_panel(w, h)
	bw := max(f32(160), w * 0.3)
	bh := max(f32(64), h * 0.17)
	return {p.x + p.z * 0.5 - bw * 0.5, p.y + p.w - bh - 20, bw, bh}
}

// The bar that the needle of the heat, or of the thermometer, moves along.
still_gauge :: proc(w, h: f32) -> [4]f32 {
	p := book_panel(w, h)
	return {p.x + p.z * 0.1, p.y + p.w * 0.36, p.z * 0.8, max(f32(28), h * 0.1)}
}

still_progress_bar :: proc(w, h: f32) -> [4]f32 {
	g := still_gauge(w, h)
	return {g.x, g.y + g.w + h * 0.11, g.z, max(f32(12), h * 0.035)}
}

still_text :: proc(w, y: f32, font: i32, color: rl.Color, format: string, args: ..any) {
	buf: [128]u8
	line := fmt.bprintf(buf[:127], format, ..args)
	buf[len(line)] = 0
	draw_text_centered(cstring(raw_data(buf[:])), i32(w * 0.5), i32(y), font, color)
}

still_fill_bar :: proc(b: [4]f32, share: f32, color: rl.Color) {
	rl.DrawRectangleRec({b.x, b.y, b.z, b.w}, {40, 50, 64, 255})
	rl.DrawRectangleRec({b.x, b.y, b.z * clamp(share, 0, 1), b.w}, color)
}

still_needle :: proc(g: [4]f32, share: f32) {
	x := g.x + g.z * clamp(share, 0, 1)
	rl.DrawRectangleRec({x - 4, g.y - 10, 8, g.w + 20}, rl.RAYWHITE)
}

// The screen over the lab while the still is in use. `result` is what the run that just ended caught, and `down`
// whether the big button is held.
draw_still_panel :: proc(w, h: f32, s: ^carry.Still, result: carry.Still_Result, down: bool) {
	p := book_panel(w, h)
	rl.DrawRectangleRounded({p.x, p.y, p.z, p.w}, 0.02, 8, {14, 20, 28, 248})
	rl.DrawRectangleRoundedLinesEx({p.x, p.y, p.z, p.w}, 0.02, 8, 3, {230, 236, 242, 160})
	draw_button(book_close_button(w, h), "close", {120, 30, 30, 235}, {255, 200, 200, 255}, rl.RAYWHITE)
	font := i32(max(f32(18), h * 0.045))
	rl.DrawText("water still", i32(p.x) + 24, i32(p.y) + 24, font + font / 3, rl.RAYWHITE)
	g := still_gauge(w, h)
	bar := still_progress_bar(w, h)
	b := still_action_button(w, h)
	hint_y := p.y + p.w * 0.22
	status_y := g.y + g.w + 20
	label: cstring
	switch s.stage {
	case .Heating:
		still_text(w, hint_y, font, {200, 210, 222, 255}, "hold HEAT and keep the needle in the green")
		rl.DrawRectangleRec({g.x, g.y, g.z * carry.BAND_LOW, g.w}, {50, 80, 120, 255})
		rl.DrawRectangleRec({g.x + g.z * carry.BAND_LOW, g.y, g.z * (carry.BAND_HIGH - carry.BAND_LOW), g.w}, {50, 170, 90, 255})
		rl.DrawRectangleRec({g.x + g.z * carry.BAND_HIGH, g.y, g.z * (1 - carry.BAND_HIGH), g.w}, {150, 60, 50, 255})
		still_needle(g, s.heat)
		switch {
		case s.heat > carry.BAND_HIGH:
			still_text(w, status_y, font, {255, 130, 110, 255}, "boiling over")
		case carry.still_in_band(s):
			still_text(w, status_y, font, {120, 230, 150, 255}, "steady boil")
		case:
			still_text(w, status_y, font, {150, 190, 240, 255}, "not hot enough")
		}
		still_fill_bar(bar, s.held / carry.HEAT_NEED, {50, 170, 90, 255})
		label = "heat"
	case .Cutting:
		still_text(w, hint_y, font, {200, 210, 222, 255}, "collect only while the vapor stays at 100.0")
		low, high := carry.VAPOR_COLD, carry.VAPOR_HOT
		rl.DrawRectangleRec({g.x, g.y, g.z, g.w}, {60, 50, 44, 255})
		rl.DrawRectangleRec({g.x + g.z * (100 - low) / (high - low) - 2, g.y, 4, g.w}, {200, 210, 222, 140})
		vapor := carry.still_vapor(s)
		still_needle(g, (vapor - low) / (high - low))
		still_text(w, status_y, font + font / 2, rl.RAYWHITE, "vapor %.1f C", vapor)
		still_fill_bar(bar, s.ran, {255, 190, 60, 255})
		still_text(w, bar.y + bar.w + 12, font, s.collecting ? rl.Color{60, 230, 215, 255} : rl.Color{200, 210, 222, 255}, "%s   caught %d ml", s.collecting ? "into the receiver" : "into the waste", int(s.clean_ml + s.dirty_ml + 0.5))
		label = s.collecting ? "to waste" : "collect"
	case .Idle:
		if result.ml > 0 {
			still_text(w, g.y, font + font / 3, {120, 230, 150, 255}, "%d ml of %s water, %d%% pure", int(result.ml + 0.5), carry.water_grade(result.purity), int(result.purity * 100))
			still_text(w, g.y + g.w, font, {200, 210, 222, 255}, "fill a vessel at the spout on the right")
		} else {
			still_text(w, g.y, font + font / 3, {255, 130, 110, 255}, "nothing was caught")
		}
		label = "done"
	}
	fill := down ? rl.Color{40, 130, 120, 245} : rl.Color{14, 74, 74, 235}
	draw_button(b, label, fill, {60, 230, 215, 255}, rl.RAYWHITE)
}

// The gauges on the front of the boiler and the receiver, and the glow of the heater while it runs.
still_draw :: proc(s: ^carry.Still) {
	if !s.standing {
		return
	}
	rlgl.DrawRenderBatchActive()
	rlgl.DisableBackfaceCulling()
	rlgl.Begin(rlgl.TRIANGLES)
	gauge :: proc(s: ^carry.Still, foot: Vec3, share: f32, color: [4]u8) {
		if share <= 0 {
			return
		}
		height := lab.STILL_GAUGE_HEIGHT * clamp(share, 0, 1)
		draw_flat_box(lab.station_point(s.at, foot + Vec3{0, height * 0.5, 0}), lab.station_size(s.at, {0.05, height, 0.006}), color)
	}
	gauge(s, lab.STILL_BOILER_GAUGE, s.boiler_ml / carry.BOILER_CAPACITY, {111, 180, 232, 255})
	caught := carry.ml_of(&s.tank) + s.clean_ml + s.dirty_ml
	gauge(s, lab.STILL_RECEIVER_GAUGE, caught / carry.BOILER_CAPACITY, {200, 236, 255, 255})
	glow := s.stage == .Idle ? OVEN_OFF : [4]u8{255, 130, 40, 255}
	draw_flat_box(lab.station_point(s.at, lab.STILL_GLOW), lab.station_size(s.at, {0.18, 0.05, 0.006}), glow)
	rlgl.End()
	rlgl.DrawRenderBatchActive()
	rlgl.EnableBackfaceCulling()
}

// The line under the others when a vessel is held at a funnel that it would not reach.
draw_step_closer :: proc(w, h: f32, line: int) {
	font := i32(max(f32(16), h * 0.032))
	y := h * 0.5 + max(f32(30), h * 0.075) + 24 + f32(line) * f32(font + font / 3)
	still_text(w, y, font, {255, 190, 120, 255}, "step closer to pour in")
}

// What the crosshair says about the still.
draw_still_readout :: proc(w, h: f32, s: ^carry.Still, line: int) {
	font := i32(max(f32(16), h * 0.032))
	y := h * 0.5 + max(f32(30), h * 0.075) + 24 + f32(line) * f32(font + font / 3)
	color := rl.Color{60, 230, 215, 255}
	boiler := int(s.boiler_ml + 0.5)
	if carry.ml_of(&s.tank) > 0 {
		still_text(w, y, font, color, "water still  boiler %d ml  receiver %d ml %s, spout on the right", boiler, int(carry.ml_of(&s.tank) + 0.5), carry.water_grade(s.tank.items[0].purity))
	} else {
		still_text(w, y, font, color, "water still  boiler %d of %d ml", boiler, int(carry.BOILER_CAPACITY))
	}
}
