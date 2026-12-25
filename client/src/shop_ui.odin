// ============================================================================
// NOTICE: Full documentation, design decisions, and fix history for this file
// live in docs/client.md, section "shop_ui.odin"
// ============================================================================

package main

import "core:fmt"
import "economy"
import rl "vendor:raylib"

// The screen of the shop: what it sells, a tile for each, bright when it can be bought and dim when not.

shop_name :: proc(item: economy.Shop_Item) -> string {
	switch item {
	case .Medikit:
		return "medikit"
	}
	return ""
}

shop_line :: proc(x, y: f32, font: i32, color: rl.Color, format: string, args: ..any) {
	buf: [128]u8
	line := fmt.bprintf(buf[:127], format, ..args)
	buf[len(line)] = 0
	rl.DrawText(cstring(raw_data(buf[:])), i32(x), i32(y), font, color)
}

draw_shop_panel :: proc(w, h: f32, e: ^economy.Economy) {
	p := book_panel(w, h)
	rl.DrawRectangleRounded({p.x, p.y, p.z, p.w}, 0.02, 8, {14, 20, 28, 248})
	rl.DrawRectangleRoundedLinesEx({p.x, p.y, p.z, p.w}, 0.02, 8, 3, {240, 190, 70, 160})
	draw_button(book_close_button(w, h), "close", {120, 30, 30, 235}, {255, 200, 200, 255}, rl.RAYWHITE)
	font := i32(max(f32(20), h * 0.05))
	shop_line(p.x + 24, p.y + 24, font + font / 3, rl.RAYWHITE, "shop")
	close := book_close_button(w, h)
	shop_line(p.x + p.z * 0.3, p.y + 24 + f32(font) * 0.2, font, e.balance < 0 ? rl.Color{255, 130, 110, 255} : rl.Color{120, 230, 150, 255}, "you have $%d", e.balance)
	below := close.y + close.w + 16
	for item in economy.Shop_Item {
		tile := panel_tile(w, h, int(item))
		ready := economy.shop_problem(e, item) == .None
		label_buf: [48]u8
		label := fmt.bprintf(label_buf[:47], "%s  $%d", shop_name(item), economy.shop_price(item))
		label_buf[len(label)] = 0
		fill := ready ? rl.Color{96, 64, 10, 240} : rl.Color{30, 34, 40, 240}
		draw_button(tile, cstring(raw_data(label_buf[:])), fill, ready ? rl.Color{255, 210, 90, 255} : rl.Color{120, 128, 138, 200}, ready ? rl.RAYWHITE : rl.Color{150, 156, 164, 255})
		below = max(below, tile.y + tile.w + 16)
	}
	shop_line(p.x + 24, below, font, {200, 210, 222, 255}, "medikits in your first aid cabinet: %d of %d", e.medikits, economy.MEDIKIT_MAX)
}
