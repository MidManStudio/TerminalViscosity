// ============================================================================
// NOTICE: Full documentation, design decisions, and fix history for this file
// live in docs/client.md, section "still_shape.odin"
// ============================================================================

package lab

// The water still, a station that stands on a counter: a boiler on a heater with a funnel on top, a condenser arm that
// comes down to a receiving flask, and a spout off the right end over a drip tray. Everything here is round the middle
// of the station, as it is made, with the front toward +z.

STILL_START :: Placement{.Still, 10.8, -7.63, 0}

STILL_BOILER_X :: f32(-0.42) // the middle of the boiler
STILL_RECEIVER_X :: f32(0.18) // and of the flask that takes what comes over
STILL_MOUTH :: Vec3{STILL_BOILER_X, COUNTER_HEIGHT + 0.50, 0} // the rim of the funnel
STILL_FUNNEL_RADIUS :: f32(0.075)
STILL_CAPTURE_ABOVE :: f32(0.30) // a drop up to this far over the rim, inside the funnel, goes in
STILL_SPOUT :: Vec3{0.52, COUNTER_HEIGHT + 0.35, 0}
STILL_TRAY_RADIUS :: f32(0.11)
STILL_AIM_LOW :: Vec3{-0.62, COUNTER_HEIGHT, -0.28} // the box the crosshair tests, short of the spout
STILL_AIM_HIGH :: Vec3{0.30, COUNTER_HEIGHT + 0.62, 0.28}

// What changes from frame to frame: the middle of the glow of the heater, and the gauges on the front of the boiler and
// the receiver, each at its foot.
STILL_GLOW :: Vec3{STILL_BOILER_X, COUNTER_HEIGHT + 0.07, 0.143}
STILL_BOILER_GAUGE :: Vec3{STILL_BOILER_X, COUNTER_HEIGHT + 0.16, 0.123}
STILL_RECEIVER_GAUGE :: Vec3{STILL_RECEIVER_X, COUNTER_HEIGHT + 0.03, 0.093}
STILL_GAUGE_HEIGHT :: f32(0.2)

still_spout_at :: proc(pl: Placement) -> Vec3 {
	return station_point(pl, STILL_SPOUT)
}

still_mouth_at :: proc(pl: Placement) -> Vec3 {
	return station_point(pl, STILL_MOUTH)
}

add_still :: proc(l: ^Layout) {
	top := COUNTER_HEIGHT
	copper := [4]u8{184, 115, 51, 255}
	glass := [4]u8{170, 214, 238, 255}
	add_box(l, {-0.09, top + 0.006, 0}, {1.04, 0.012, 0.44}, COLOR_METAL, 0, 0.5) // the base plate
	// The heater and the boiler on it, with its neck and the funnel over that.
	bx := STILL_BOILER_X
	add_box(l, {bx, top + 0.07, 0}, {0.28, 0.14, 0.28}, {50, 54, 62, 255}, 0, 0.4)
	add_box(l, {bx, top + 0.26, 0}, {0.24, 0.24, 0.24}, copper, 0, 0.8)
	add_box(l, {bx, top + 0.41, 0}, {0.08, 0.06, 0.08}, copper, 0, 0.8)
	r := STILL_FUNNEL_RADIUS
	fy := STILL_MOUTH.y - 0.035
	add_box(l, {bx - r, fy, 0}, {0.012, 0.07, 2 * r + 0.012}, COLOR_STEEL, 0, 0.8)
	add_box(l, {bx + r, fy, 0}, {0.012, 0.07, 2 * r + 0.012}, COLOR_STEEL, 0, 0.8)
	add_box(l, {bx, fy, -r}, {2 * r + 0.012, 0.07, 0.012}, COLOR_STEEL, 0, 0.8)
	add_box(l, {bx, fy, r}, {2 * r + 0.012, 0.07, 0.012}, COLOR_STEEL, 0, 0.8)
	// The condenser: out of the neck, then down in steps through its glass jacket into the receiver.
	add_box(l, {(bx - 0.0) * 0.5 - 0.02, top + 0.42, -0.06}, {0.0 - bx - 0.04, 0.035, 0.035}, copper, 0, 0.8)
	add_box(l, {0.02, top + 0.38, -0.06}, {0.11, 0.09, 0.09}, glass, 0, 0.9)
	add_box(l, {0.11, top + 0.34, -0.04}, {0.10, 0.09, 0.09}, glass, 0, 0.9)
	add_box(l, {STILL_RECEIVER_X, top + 0.28, -0.02}, {0.035, 0.07, 0.035}, COLOR_STEEL, 0, 0.9)
	// The receiver, the waste bottle behind it, and the pipe to the spout with its tray.
	add_box(l, {STILL_RECEIVER_X, top + 0.13, 0}, {0.18, 0.24, 0.18}, glass, 0, 0.9)
	add_box(l, {STILL_RECEIVER_X, top + 0.08, -0.19}, {0.11, 0.16, 0.11}, {110, 118, 128, 255}, 0, 0.5)
	sp := STILL_SPOUT
	add_box(l, {(STILL_RECEIVER_X + sp.x) * 0.5, sp.y + 0.065, sp.z}, {sp.x - STILL_RECEIVER_X + 0.04, 0.035, 0.035}, COLOR_METAL, 0, 0.5)
	add_box(l, {sp.x, sp.y + 0.03, sp.z}, {0.035, 0.06, 0.035}, COLOR_METAL, 0, 0.5)
	add_box(l, {sp.x, top + 0.006, sp.z}, {2 * STILL_TRAY_RADIUS, 0.014, 2 * STILL_TRAY_RADIUS}, COLOR_STEEL, 0, 0.9)
}
