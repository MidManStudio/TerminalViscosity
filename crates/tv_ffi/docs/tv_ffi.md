# tv_ffi

## Overview

C ABI over the simulation, built as a static library for the Odin client. The header is `include/tv.h`.

Every function checks pointers for null, checks buffer sizes before copying, and turns a Rust panic into `TV_ERR_PANIC` instead of unwinding into the caller. Data crosses the boundary as wire bytes from `tv_proto` plus a few small `repr(C)` view structs, so the layout surface stays tiny.

## Modules

### `Cargo.toml`
**What it does:** Builds both a `staticlib` for Odin and an `rlib` so the Rust tests can call the same functions.

### `lib.rs`
**What it does:** All exported functions, the view structs, and the error codes.

**Decisions:**
- The crate sets `#![allow(unsafe_code)]`, the one place the workspace lint is lifted, as the Rust guidelines describe. Raw-pointer handling lives in two small helpers, `bytes_in` and `bytes_out`, so most unsafe blocks are one line each, and every block has a `// SAFETY:` note.
- Commands go in as encoded bytes (`tv_encode_throw` or `tv_encode_input`, then `tv_world_submit`) so the Odin side never builds a Rust enum. A throw names its loadout slot. An input takes the heading in thousandths of a radian, as an integer, so no float crosses the boundary on a 32-bit ARM target, and Rust turns it into the wire value.
- Players come out of a snapshot with `tv_snapshot_decode_players`, separate from the balloons, so the older call keeps its shape. The heading comes back in thousandths of a radian too, and the client never sees the quantized wire value.
- `tv_world_join` puts a player in the match without a command, so a client can read where it starts. `tv_arena_radius_mm` says how big the arena is.
- The ABI version is 6. Version 6: `tv_encode_throw` takes a pointer to a `TvHarm` after the state and the kind, which is the damage, the volatility and two statuses, and refuses a null one and a status that does not exist, `TvPlayerView` has the statuses on the player as bits in a byte that was padding, so it keeps its 20 bytes, and `tv_sizeof_harm` says how big a `TvHarm` is. Version 5: `tv_encode_throw` takes the state and the kind of what the balloon becomes after the slot and refuses a pair that does not go together, `TvDetonateView` has them in the bytes that were padding, so it keeps its 24 bytes, and `tv_burst_state_count` and `tv_burst_kind_count` say how many there are, so that the client can check its own lists. Version 4: `TvPlayerView` carries `hp`, the hit points left, in the byte that was reserved, so the struct keeps its 20 bytes, and `tv_max_health` says what a full set is. Version 2: the throw encoder gained a slot and the snapshot gained players. Version 3: the input encoder gained the buttons byte, and the header says which bit is the jump, `TV_BUTTON_JUMP`, which a test checks against the protocol.
- Snapshots and events come out as bytes and are decoded into arrays of view structs in one call, which avoids per-item calls and repeated decoding.
- `tv_world_take_events` keeps the events if the output buffer is too small.
- The world uses `NullChem` for now. A chemistry-backed constructor arrives with the chemistry adapter.
- Struct sizes are exported (`tv_sizeof_*`) so the client can assert its own layouts at startup.

**ABI 7.** `TvPlayerView` is 24 bytes: after `statuses` come `moves` (`TV_MOVE_JETTING` 1, `TV_MOVE_DASHING` 2), `fuel_q` (0 empty to 255 full), `dash_q` (255 just dashed down to 0 ready), and two bytes of padding that are always zero, then the position and the heading as before. `TV_BUTTON_JET` and the four `TV_BUTTON_DASH_*` bits are for the buttons byte of an input; a dash is one event and its bit is held for a single tick.

**ABI 8.** `TvHarm` has `death`, after the volatility, and is 9 bytes. `TvPlayerView` has `death` in the place of the first of the two bytes of padding, and is still 24 bytes. `tv_cloud_ticks` says how many ticks a cloud of gas stays, so the client draws it for as long as the world keeps it.

### `tv.h`
**What it does:** C declarations, error codes, struct layouts, and size constants. It declares the two functions that count the states and the kinds, and the state and the kind in the burst view. It declares `TvStatusHit` and `TvHarm`, the statuses in the player view, and `tv_sizeof_harm`.

**Decisions:** Written by hand. `cbindgen` would add a build dependency for a header this small. `ffi_tests.rs` guards against drift.

The header has the new view, the sizes, `TV_ABI_VERSION` 7, and the button and move defines.

The header has the new fields, `tv_cloud_ticks` and `TV_ABI_VERSION` 8.

### `ffi_tests.rs`
**What it does:** A full cycle through the C ABI, including the slot coming back in the balloon and the player in the snapshot. Walking through the ABI moves the decoded player along its heading, holding jump lifts it about 46 cm and it lands, headings wrap and negative ones come back positive, joining spawns the player facing the middle, and the arena radius is 20 m. Also hash equality between identical worlds, null and bad-input handling (a full player buffer, a short snapshot, a stick of -128), and a header check: constants and struct sizes match, and every exported function is declared in `tv.h`. The encoder refuses every pair of state and kind that does not go together and accepts the first and the last of each state, a balloon thrown as a gas of kind 13 comes back out of the burst view as that, and the counts are 3 and 15 and are declared in the header. The harm of a balloon reaches the player it hits as hit points and a status, seen in the decoded view; the encoder refuses a status that does not exist and a missing harm; and the sizes of the structs of harm are the ones the header says.

Hit points through the ABI: `tv_max_health` is 100 and is declared in the header, a joined player starts with all of them, and a balloon walked into at 2.4 m takes exactly 20 off the decoded player and none off the thrower.

A test runs the jetpack and a dash through the C ABI: a held jet button lifts the decoded player, shows the burning bit and takes a third of the tank in a second, and a dash bit for one tick shows the dashing bit and a full wait and moves the player 2.4 m. The header test checks every button and move define against the Rust side, the size of the view, and its field order.

Two tests are new: a balloon that knocks a player out with a death shows it in the view of that player, and none in the thrower's, and `tv_cloud_ticks` is 240 and the header declares it. The tests of the sizes and the header look for the new fields.

## CI and Workflows

- `.github/workflows/ci.yml` job `rust` runs these tests. Job `odin` links the static library into the client and runs `tv_client --selftest`, which checks the ABI from the Odin side.

## Fixes and Problems

### `lib.rs`
- The test for headings that wrap sent a second heading and read nothing back, so it could not fail. It now checks that a full turn and a bit comes back as the bit.

- Nothing went wrong with the rename of the reserved byte. The new test hits a player through the ABI and reads the hit points back out of the decoded snapshot.
- `tv_encode_throw` gained two arguments after the slot, which breaks every caller: the host and the selftest of the client, and the tests. The header and the Odin binding were changed in the same step, and the test that compares the header with the library found nothing to complain of.
- `tv_encode_throw` has a pointer to the harm after the state and the kind, so a throw takes 12 arguments, which clippy would not have let through if the function did not already allow too many. Every caller changed again: the host and the selftest of the client, and the tests.
- ABI 7, with the bytes of the player view as above, and the constants of the new button and move bits.
- ABI 8, with the death in the harm and the view, and `tv_cloud_ticks`.

### `tv.h`
- None recorded yet.
- The comment on `TvPlayerView` says what the three new bytes mean.
- `TvHarm` and `TvPlayerView` have the death, and `tv_cloud_ticks` is declared.

### `ffi_tests.rs`
- The test of the sizes of harm and the player view now expects a view of 24 bytes and ABI 7, and the header test checks the new defines.
- The size of the harm is 9 and the header test looks for the fields in order.
