// ============================================================================
// NOTICE: Full documentation, design decisions, and fix history for this file
// live in docs/client.md, section "tv_ffi.odin"
// ============================================================================

package main

// Bindings for crates/tv_ffi/include/tv.h. Keep the two in step, and bump
// TV_ABI_VERSION on both sides together.

TV_ABI_VERSION :: 8

// The bits of the buttons byte of an input, tv_proto::BUTTON_JUMP and the others. A dash is one event: its bit is
// held for a single tick.
TV_BUTTON_JUMP :: u8(1)
TV_BUTTON_JET :: u8(2)
TV_BUTTON_DASH_FORWARD :: u8(4)
TV_BUTTON_DASH_BACK :: u8(8)
TV_BUTTON_DASH_LEFT :: u8(16)
TV_BUTTON_DASH_RIGHT :: u8(32)

// The bits of the moves byte of a player, tv_proto::MOVE_JETTING and MOVE_DASHING.
TV_MOVE_JETTING :: u8(1)
TV_MOVE_DASHING :: u8(2)

TV_OK :: 0
TV_ERR_NULL :: -1
TV_ERR_DECODE :: -2
TV_ERR_CAPACITY :: -3
TV_ERR_ARG :: -4
TV_ERR_PANIC :: -99

// Path to the Rust static library, relative to this file. Override with
// -define:TV_LIB=... for other targets such as the browser build.
TV_LIB :: #config(TV_LIB, "../../target/release/libtv_ffi.a")

// libs a Rust staticlib needs on Linux, from `rustc --print native-static-libs`.
// The Android build links through scripts/build_android.sh instead, so these are
// not used there.
when ODIN_OS == .Linux {
	foreign import tv {
		TV_LIB,
		"system:gcc_s",
		"system:util",
		"system:rt",
		"system:pthread",
		"system:m",
		"system:dl",
		"system:c",
	}
}

TvWorld :: struct {} // opaque, only ever used behind a pointer

TvChamber :: struct {
	compound:  u16,
	volume_ml: u16,
}

// `flags` is the loadout slot the balloon was thrown from.
TvBalloonView :: struct {
	id:       u16,
	owner:    u8,
	flags:    u8,
	compound: u16,
	reserved: u16,
	pos_mm:   [3]i32,
	vel_cms:  [3]i16,
	reserved2: i16,
}

// `yaw_mrad` is the heading in thousandths of a radian, from 0 up to a full turn. Zero
// faces -z and a quarter turn faces +x, which is how the lab's player turns too. `hp` is
// the hit points left, from tv_max_health() down to 0, which is knocked out.
TvStatusHit :: struct {
	kind:    u8, // 0 none, 1 burning, 2 corroding, 3 choking, 4 drowsy
	power_q: u8,
	tenths:  u8,
}
TvHarm :: struct {
	damage:       u8,
	volatility_q: u8,
	death:        u8, // how it kills a player whose last hit points it takes: 0 none, 1 soaked, 2 melted, 3 burned, 4 blown, 5 suffocated
	statuses:     [2]TvStatusHit,
}
TvPlayerView :: struct {
	id:       u8,
	hp:       u8,
	statuses: u8, // one bit for each status on the player, burning first
	moves:    u8, // what the jetpack and legs do: TV_MOVE_JETTING and TV_MOVE_DASHING
	fuel_q:   u8, // the jetpack's fuel, 0 empty to 255 full
	dash_q:   u8, // the wait for the next dash, 255 just dashed down to 0 ready
	death:    u8, // how a knocked-out player was knocked out, as in TvHarm, and 0 while standing
	reserved: u8,
	pos_mm:   [3]i32,
	yaw_mrad: i32,
}

TvDetonateView :: struct {
	balloon:      u16,
	compound:     u16,
	volatility_q: u8,
	state:        u8, // what the balloon became: 0 splash, 1 explode, 2 gas
	kind:         u8, // and its kind, counted across the states
	reserved:     u8,
	pos_mm:       [3]i32,
	radius_mm:    u32,
}

#assert(size_of(TvChamber) == 4)
#assert(size_of(TvBalloonView) == 28)
#assert(size_of(TvPlayerView) == 24)
#assert(size_of(TvDetonateView) == 24)

@(default_calling_convention = "c")
foreign tv {
	tv_abi_version :: proc() -> u32 ---
	tv_sizeof_chamber :: proc() -> u32 ---
	tv_sizeof_harm :: proc() -> u32 ---
	tv_sizeof_balloon_view :: proc() -> u32 ---
	tv_sizeof_detonate_view :: proc() -> u32 ---
	tv_sizeof_player_view :: proc() -> u32 ---
	tv_arena_radius_mm :: proc() -> u32 ---
	tv_max_health :: proc() -> u32 ---
	tv_cloud_ticks :: proc() -> u32 --- // how many ticks a cloud of gas stays where it burst
	tv_burst_state_count :: proc() -> u32 ---
	tv_burst_kind_count :: proc() -> u32 ---

	tv_world_new :: proc(seed: u64) -> ^TvWorld ---
	tv_world_free :: proc(w: ^TvWorld) ---

	tv_encode_throw :: proc(chambers: [^]TvChamber, n: u32, slot, state, kind: u8, harm: ^TvHarm, dx, dy, dz: i16, power: u8, out: [^]u8, cap: u32) -> i32 ---
	tv_encode_input :: proc(forward, strafe: i8, yaw_mrad: i32, buttons: u8, out: [^]u8, cap: u32) -> i32 ---
	tv_world_join :: proc(w: ^TvWorld, player: u8) -> i32 ---
	tv_world_submit :: proc(w: ^TvWorld, player: u8, bytes: [^]u8, len: u32) -> i32 ---
	tv_world_step :: proc(w: ^TvWorld) -> i32 ---
	tv_world_snapshot :: proc(w: ^TvWorld, out: [^]u8, cap: u32) -> i32 ---
	tv_world_take_events :: proc(w: ^TvWorld, out: [^]u8, cap: u32) -> i32 ---
	tv_world_state_hash :: proc(w: ^TvWorld) -> u64 ---

	tv_snapshot_decode :: proc(buf: [^]u8, len: u32, out: [^]TvBalloonView, out_cap: u32, out_tick: ^u32) -> i32 ---
	tv_snapshot_decode_players :: proc(buf: [^]u8, len: u32, out: [^]TvPlayerView, out_cap: u32) -> i32 ---
	tv_events_decode :: proc(buf: [^]u8, len: u32, out: [^]TvDetonateView, out_cap: u32) -> i32 ---
}
