// ============================================================================
// NOTICE: Full documentation, design decisions, and fix history for this file
// live in docs/client.md, section "arena_ui.odin"
// ============================================================================

package main

import "arena"
import "carry"
import "chem"
import "chemistry"
import "core:fmt"
import "core:math"
import rl "vendor:raylib"

SLOT_GAP :: f32(14)

// Formats into a buffer the caller owns and returns it as C text, so a label costs no
// allocation. What does not fit is cut off.
text_in :: proc(buf: []u8, format: string, args: ..any) -> cstring {
	line := fmt.bprintf(buf[:len(buf) - 1], format, ..args)
	buf[len(line)] = 0
	return cstring(raw_data(buf))
}

// The button in the lab that goes to the arena, under the liquid speed button.
arena_button :: proc(w, h: f32) -> [4]f32 {
	b := speed_button(w, h)
	return {b.x, b.y + b.w + 12, b.z, b.w}
}

draw_arena_button :: proc(w, h: f32) {
	draw_button(arena_button(w, h), "arena", {10, 18, 28, 190}, {230, 236, 242, 200}, rl.RAYWHITE)
}

// Radius of the throw pad in pixels. It is a round pad a thumb can rest on, hold, and drag.
fire_radius :: proc(w, h: f32) -> f32 {
	return max(f32(60), min(w, h) * 0.12)
}

// The box of the throw pad, in the bottom right corner, that a finger can land on to press it. A
// finger that lands anywhere in the box holds the pad, even in a corner the circle leaves out,
// and the finger may then wander as far as it likes: it keeps charging, and it turns the view.
throw_button :: proc(w, h: f32) -> [4]f32 {
	r := fire_radius(w, h)
	return {w - r * 2 - 24, h - r * 2 - 24, r * 2, r * 2}
}

// The middle of the throw pad, and its radius.
fire_stick :: proc(w, h: f32) -> (center: [2]f32, radius: f32) {
	b := throw_button(w, h)
	return {b.x + b.z * 0.5, b.y + b.w * 0.5}, b.z * 0.5
}

// The jump button sits just above the throw pad, a little narrower than it.
arena_jump_button :: proc(w, h: f32) -> [4]f32 {
	g := throw_button(w, h)
	height := g.z * 0.55
	return {g.x + g.z * 0.1, g.y - height - 16, g.z * 0.8, height}
}

// The slot buttons are a row of squares just left of the throw pad, slot 0 farthest, level with
// the bottom of the pad.
slot_button :: proc(w, h: f32, i: int) -> [4]f32 {
	g := throw_button(w, h)
	side := g.z * 0.55
	return {g.x - f32(carry.LOADOUT_SLOTS - i) * (side + SLOT_GAP), g.y + g.w - side, side, side}
}

// The dash button sits just left of the jump button, level with it, the same size. It is only drawn, and only takes
// a finger, while `arena.dash_pad_shown`.
arena_dash_button :: proc(w, h: f32) -> [4]f32 {
	j := arena_jump_button(w, h)
	return {j.x - j.z - 16, j.y, j.z, j.w}
}

// What the jump button says: jump on the floor, and in the air what a second tap does. It is bright when a tap would
// do it and dim when not, which is known before it is touched.
draw_arena_jump_button :: proc(w, h: f32, face: arena.Jump_Face, usable: bool) {
	fill := rl.Color{10, 18, 28, 190}
	edge := rl.Color{230, 236, 242, 220}
	ink := rl.RAYWHITE
	if !usable {
		fill, edge, ink = {10, 18, 28, 120}, {200, 210, 222, 100}, {200, 210, 222, 150}
	}
	label: cstring = face == .Jump ? "jump" : "2x jet"
	draw_button(arena_jump_button(w, h), label, fill, edge, ink)
}

// The reload button sits above the jump button, the same size. It is bright when the basket is short and no reload
// is going, which is when a press does something, and dim otherwise, and it says "loading" while one goes.
arena_reload_button :: proc(w, h: f32) -> [4]f32 {
	j := arena_jump_button(w, h)
	return {j.x, j.y - j.w - 16, j.z, j.w}
}

draw_arena_reload_button :: proc(w, h: f32, reloading, short: bool) {
	fill := rl.Color{10, 28, 18, 200}
	edge := rl.Color{120, 230, 150, 240}
	ink := rl.RAYWHITE
	if reloading || !short {
		fill, edge, ink = {10, 18, 28, 120}, {200, 210, 222, 100}, {200, 210, 222, 150}
	}
	draw_button(arena_reload_button(w, h), reloading ? "loading" : "reload", fill, edge, ink)
}

// The words on the dash button: the way it dashes.
dash_label :: proc(dir: arena.Dash) -> cstring {
	switch dir {
	case .None:
		return "dash"
	case .Forward:
		return "dash ^"
	case .Back:
		return "dash v"
	case .Left:
		return "< dash"
	case .Right:
		return "dash >"
	}
	return "dash"
}

// The dash button, bright when a dash can start and dim while it waits or the player is down.
draw_arena_dash_button :: proc(w, h: f32, dir: arena.Dash, ready: bool) {
	fill := rl.Color{40, 24, 8, 210}
	edge := rl.Color{255, 190, 90, 240}
	ink := rl.RAYWHITE
	if !ready {
		fill, edge, ink = {10, 18, 28, 120}, {200, 210, 222, 100}, {200, 210, 222, 150}
	}
	draw_button(arena_dash_button(w, h), dash_label(dir), fill, edge, ink)
}

// A ring round the player that a throw would be bent toward: orange when the throw reaches them at the strength it is
// charged to, which is when it is bent, and dim when they are near the aim and out of reach. `nx` and `ny` are where
// their chest is on the screen, from -1 to 1, and `depth` how far they are, which sets the size of the ring.
draw_assist_ring :: proc(w, h, nx, ny, depth: f32, active: bool) {
	half := math.tan(ARENA_FOV * math.PI / 360)
	cx, cy := (nx * 0.5 + 0.5) * w, (0.5 - ny * 0.5) * h
	r := max(0.55 / (depth * half) * h * 0.5, 14)
	color := active ? rl.Color{255, 170, 60, 235} : rl.Color{220, 228, 236, 110}
	for grow in ([?]f32{-1, 0, 1}) {
		rl.DrawCircleLines(i32(cx), i32(cy), r + grow, color)
	}
}

// The box of the jetpack fuel bar: a thin bar just under the health bar.
fuel_bar :: proc(w, h: f32) -> [4]f32 {
	b := health_bar(w, h)
	return {b.x, b.y + b.w + 4, b.z, 10}
}

// The fuel left in the jetpack as a thin bar, orange when it runs low.
draw_fuel_bar :: proc(w, h: f32, fuel: f32) {
	b := fuel_bar(w, h)
	bar := rl.Rectangle{b.x, b.y, b.z, b.w}
	frac := clamp(fuel, 0, 1)
	color := rl.Color{90, 190, 245, 255}
	if frac <= 0.25 {
		color = {245, 150, 50, 255}
	}
	rl.DrawRectangleRec(bar, {10, 18, 28, 190})
	rl.DrawRectangleRec({bar.x, bar.y, bar.width * frac, bar.height}, color)
	rl.DrawRectangleLinesEx(bar, 2, {230, 236, 242, 220})
}

// What the throw pad says, and whether it would start a throw now. A pad that is bright can be
// used and one that is dim cannot, and it is so before it is touched.
throw_label :: proc(t: ^arena.Thrower, slots: ^[carry.LOADOUT_SLOTS]arena.Slot, down: bool) -> (label: cstring, ready: bool) {
	switch {
	case down:
		return "knocked out", false
	case t.charging:
		return "release", true
	case !arena.slot_usable(slots, t.selected):
		return "no balloon", false
	case t.cooldown > 0:
		return "wait", false
	}
	return "throw", true
}

// The throw pad: a round base with its label, and a ring that fills up as the throw charges.
draw_throw_button :: proc(w, h: f32, t: ^arena.Thrower, slots: ^[carry.LOADOUT_SLOTS]arena.Slot, down: bool) {
	label, ready := throw_label(t, slots, down)
	fill := rl.Color{10, 18, 28, 150}
	edge := rl.Color{200, 210, 222, 110}
	ink := rl.Color{200, 210, 222, 160}
	if ready {
		fill, edge, ink = {14, 74, 74, 230}, {60, 230, 215, 255}, rl.RAYWHITE
	}
	if t.charging {
		fill = {30, 130, 120, 245}
	}
	c, r := fire_stick(w, h)
	cx, cy := i32(c.x), i32(c.y)
	rl.DrawCircle(cx, cy, r, fill)
	rl.DrawRing(c, r * 0.9, r, 0, 360, 48, edge)
	if t.charging {
		// The power so far: a gold ring that fills clockwise from the top.
		rl.DrawRing(c, r * 0.9, r, -90, -90 + 360 * t.charge, 48, {255, 214, 120, 255})
	}
	font := i32(r * 0.26)
	rl.DrawText(label, cx - rl.MeasureText(label, font) / 2 + 1, cy - font / 2 + 2, font, {0, 0, 0, 220})
	rl.DrawText(label, cx - rl.MeasureText(label, font) / 2, cy - font / 2, font, ink)
}

// The box of the local player's hit point bar: top left, under the three lines of text.
health_bar :: proc(w, h: f32) -> [4]f32 {
	text := max(f32(18), h / 36)
	return {20, 20 + text * 3 + 24, max(f32(160), w * 0.22), 22}
}

// The local player's hit points as a bar, red as it runs low.
draw_health_bar :: proc(w, h: f32, hp: u8) {
	b := health_bar(w, h)
	bar := rl.Rectangle{b.x, b.y, b.z, b.w}
	frac := f32(hp) / f32(arena.MAX_HEALTH)
	color := rl.Color{80, 220, 120, 255}
	if frac <= 0.5 {
		color = {240, 190, 60, 255}
	}
	if frac <= 0.25 {
		color = {235, 70, 60, 255}
	}
	rl.DrawRectangleRec(bar, {10, 18, 28, 190})
	rl.DrawRectangleRec({bar.x, bar.y, bar.width * frac, bar.height}, color)
	rl.DrawRectangleLinesEx(bar, 2, {230, 236, 242, 220})
	buf: [16]u8
	text := text_in(buf[:], "%d", hp)
	size := i32(bar.height * 0.9)
	rl.DrawText(text, i32(bar.x + bar.width * 0.5) - rl.MeasureText(text, size) / 2, i32(bar.y) + 1, size, rl.RAYWHITE)
}

// The statuses on the local player under the health bar, in words, so that burning, choking and the others can be
// told apart from the bar alone going down.
draw_status_line :: proc(w, h: f32, statuses: u8) {
	if statuses == 0 {
		return
	}
	b := health_bar(w, h)
	buf: [64]u8 // the four names together are 35 bytes
	n := 0
	for status in ([4]chemistry.Status{.Burning, .Corroding, .Choking, .Drowsy}) {
		if statuses & chemistry.status_bit(status) == 0 {
			continue
		}
		if n > 0 {
			n += copy(buf[n:], ", ")
		}
		n += copy(buf[n:], chemistry.status_name(status))
	}
	text := cstring(raw_data(buf[:]))
	size := i32(b.w * 0.9)
	// Under the fuel bar, which is 14 pixels with its gap.
	rl.DrawText(text, i32(b.x + b.z * 0.5) - rl.MeasureText(text, size) / 2, i32(b.y + b.w) + 20, size, {240, 150, 60, 255})
}

// A small red cross around the crosshair for a moment, to say that a balloon of the player's hurt someone.
draw_hit_marker :: proc(w, h: f32, amount: f32) {
	if amount <= 0 {
		return
	}
	cx, cy := w * 0.5, h * 0.5
	near := max(f32(10), h * 0.02)
	far := near * 2
	color := rl.Color{235, 60, 50, u8(clamp(amount, 0, 1) * 255)}
	for sx in ([2]f32{-1, 1}) {
		for sy in ([2]f32{-1, 1}) {
			rl.DrawLineEx({cx + sx * near, cy + sy * near}, {cx + sx * far, cy + sy * far}, 4, color)
		}
	}
}

draw_slot_button :: proc(w, h: f32, i: int, slot: arena.Slot, selected: bool) {
	b := slot_button(w, h, i)
	rect := rl.Rectangle{b.x, b.y, b.z, b.w}
	edge := selected ? rl.Color{255, 255, 255, 255} : rl.Color{200, 210, 222, 110}
	rl.DrawRectangleRounded(rect, 0.2, 8, {10, 18, 28, slot.used ? 215 : 130})
	if slot.used {
		c := chem.compound_color(slot.compound)
		swatch := rl.Rectangle{b.x + b.z * 0.18, b.y + b.w * 0.2, b.z * 0.64, b.w * 0.5}
		rl.DrawRectangleRounded(swatch, 0.4, 8, {u8(c.x * 255), u8(c.y * 255), u8(c.z * 255), 255})
	}
	rl.DrawRectangleRoundedLinesEx(rect, 0.2, 8, selected ? 5 : 3, edge)
	font := i32(b.w * 0.2)
	number_buf: [8]u8
	number := text_in(number_buf[:], "%d", i + 1)
	rl.DrawText(number, i32(b.x) + 8, i32(b.y) + 6, font, slot.used ? rl.RAYWHITE : rl.Color{200, 210, 222, 140})
	if slot.used {
		text_buf: [16]u8
		text := text_in(text_buf[:], "%d ml", slot.ml)
		small := i32(b.w * 0.16)
		rl.DrawText(text, i32(b.x + b.z * 0.5) - rl.MeasureText(text, small) / 2, i32(b.y + b.w * 0.76), small, rl.RAYWHITE)
	} else {
		draw_text_centered("empty", i32(b.x + b.z * 0.5), i32(b.y + b.w * 0.42), i32(b.w * 0.17), {200, 210, 222, 150})
	}
}

// A small cross in the middle of the screen: where a thrown balloon starts out heading.
draw_arena_crosshair :: proc(w, h: f32) {
	cx, cy := i32(w * 0.5), i32(h * 0.5)
	arm := i32(max(f32(8), h * 0.014))
	ink := rl.Color{20, 28, 40, 230}
	rl.DrawLine(cx - arm, cy, cx + arm, cy, ink)
	rl.DrawLine(cx, cy - arm, cx, cy + arm, ink)
	rl.DrawCircle(cx, cy, 2, {255, 255, 255, 240})
}
