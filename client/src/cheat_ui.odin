// ============================================================================
// NOTICE: Full documentation, design decisions, and fix history for this file
// live in docs/client.md, section "cheat_ui.odin"
// ============================================================================

package main

import rl "vendor:raylib"

// The cheat panel, for testing: a button near the scene switch, and a panel of buttons over the scene. A build with
// `-define:TV_CHEATS=false` has neither.

CHEATS :: #config(TV_CHEATS, true)
CHEAT_COLUMNS :: 3
CHEAT_ROWS :: 4

cheat_button :: proc(w, h: f32) -> [4]f32 {
	if !CHEATS {
		return {-1, -1, 0, 0}
	}
	s := switch_button(w, h)
	width := s.w * 1.5
	return {s.x - width - 12, s.y + s.w + 12, width, s.w} // in the second row, clear of the hint along the top
}

draw_cheat_button :: proc(w, h: f32) {
	if CHEATS {
		draw_button(cheat_button(w, h), "cheat", {60, 36, 8, 215}, {255, 190, 60, 255}, rl.RAYWHITE)
	}
}

// Where button `i` of a panel is, a row at a time. The cheat panel and the shop lay their buttons out with this.
panel_tile :: proc(w, h: f32, i: int) -> [4]f32 {
	p := book_panel(w, h)
	close := book_close_button(w, h)
	top := close.y + close.w + 16
	gap := f32(12)
	bw := (p.z - 48 - gap * (CHEAT_COLUMNS - 1)) / CHEAT_COLUMNS
	bh := min(h * 0.14, (p.y + p.w - 16 - top - gap * (CHEAT_ROWS - 1)) / CHEAT_ROWS)
	return {p.x + 24 + f32(i % CHEAT_COLUMNS) * (bw + gap), top + f32(i / CHEAT_COLUMNS) * (bh + gap), bw, bh}
}

// What a press on the panel did this frame: the button that was tapped or -1, and whether it was the close button.
panel_press :: proc(w, h: f32, count: int) -> (picked: int, closed: bool) {
	picked = -1
	if !rl.IsMouseButtonPressed(.LEFT) {
		return
	}
	pointer := platform_mouse_position()
	if inside(pointer, book_close_button(w, h)) {
		return -1, true
	}
	for i in 0 ..< count {
		if inside(pointer, panel_tile(w, h, i)) {
			return i, false
		}
	}
	return
}

// The panel. A button is bright when `lit` says so, which is for the switches that are on.
draw_cheat_panel :: proc(w, h: f32, title: cstring, labels: []cstring, lit: []bool) {
	p := book_panel(w, h)
	rl.DrawRectangleRounded({p.x, p.y, p.z, p.w}, 0.02, 8, {14, 20, 28, 248})
	rl.DrawRectangleRoundedLinesEx({p.x, p.y, p.z, p.w}, 0.02, 8, 3, {255, 190, 60, 160})
	draw_button(book_close_button(w, h), "close", {120, 30, 30, 235}, {255, 200, 200, 255}, rl.RAYWHITE)
	font := i32(max(f32(22), h * 0.06))
	rl.DrawText(title, i32(p.x) + 24, i32(p.y) + 24, font, rl.RAYWHITE)
	for label, i in labels {
		on := i < len(lit) && lit[i]
		fill := on ? rl.Color{120, 80, 10, 240} : rl.Color{24, 36, 50, 240}
		draw_button(panel_tile(w, h, i), label, fill, on ? rl.Color{255, 210, 90, 255} : rl.Color{200, 210, 222, 200}, rl.RAYWHITE)
	}
}
