# tv_proto

## Overview

Wire protocol and balloon art codec for Terminal Viscosity. The crate has no dependencies and no unsafe code. Every decoder returns an error on bad input and never panics, so the same functions can be pointed at untrusted network bytes.

All numbers are little-endian. Positions travel as fixed-point millimetres and velocities as centimetres per second, which makes one balloon exactly 24 bytes inside a snapshot.

## Modules

### `Cargo.toml`
**What it does:** Package manifest. No dependencies, opts into the workspace lint table.

**Decisions:**
- `rust-version = "1.75"` matches the floor the rest of the workspace keeps.
- Version stays at `0.0.1` while in development, per the Rust guidelines.

### `lib.rs`
**What it does:** Declares the modules and the protocol constants: `PROTOCOL_VERSION` (6), `MAX_PAYLOAD_BYTES` (1200), `MAX_BALLOONS_PER_SNAPSHOT` (40), `MAX_PLAYERS` (8), `MAX_CHAMBERS` (4), and `MAX_HEALTH` (100), the hit points a player starts with. It also re-exports `BurstClass`, `BURST_STATES` (3), `BURST_KINDS` (15) and `BURST_KIND_FIRST`. It re-exports `Harm`, `StatusHit`, `status_bit`, the `STATUS_` kinds, `STATUS_KINDS` (5, counting none) and `MAX_STATUSES` (2) as well.

**Decisions:**
- 1200 bytes is the datagram budget. It stays under the usual path MTU after IP and UDP or QUIC headers, so a snapshot never fragments.
- 40 balloons and 8 players follow from the budget: 7 header bytes plus 8 times 16 plus 40 times 24 is 1095 bytes, which leaves 105 bytes spare. Version 1 had no players and held 48 balloons.
- The protocol version is 6. Version 2 added players to the snapshot, the input command, and the slot in a throw. Version 3 added the buttons byte to the input command, which a version 2 peer cannot read. Version 4 gave the byte of a player that version 2 reserved a meaning, hit points. The layout and the size of a snapshot did not change, but a version 3 peer would read the zero it sends as a player who is knocked out. Version 5 added the state and the kind of what a balloon becomes to a throw and to the burst event, which a version 4 peer cannot read. Version 6 added what a balloon does to a player (`Harm`) to a throw, and the statuses on a player to the snapshot, one byte more for each of the eight players, so the most that a snapshot holds is 1103 bytes. A version 5 peer cannot read either.
- `MAX_CHAMBERS = 4` is a proposal. The design notes mention two-chamber and three-cell balloons, and four leaves room above that. Change it in this one place.

`PROTOCOL_VERSION` is 7, for the three bytes a player has in a snapshot and the new button bits. The full snapshot of 8 players and 40 balloons is 1127 bytes, under the 1200 of `MAX_PAYLOAD_BYTES`.

`PROTOCOL_VERSION` is 8, for the death in the harm and the player. A full snapshot of 8 players and 40 balloons is 1135 bytes, under the 1200 of `MAX_PAYLOAD_BYTES`.

### `codec.rs`
**What it does:** `Writer` appends little-endian values, including one signed byte. `Reader` reads them with bounds checks. `DecodeError` and `EncodeError` describe failures.

**Decisions:**
- Hand-written instead of serde or bincode, to keep the crate dependency free and the byte layout explicit.
- `Reader::finish` rejects trailing bytes so two different byte strings can never decode to the same message.

### `wire.rs`
**What it does:** `Command`, `Event`, `Snapshot`, `Recipe`, `Chamber`, `BalloonState`, `PlayerState`, and their encode and decode functions, and the heading helpers `yaw_to_q` and `q_to_yaw`. A snapshot holds the players, 16 bytes each, the last of which is the player's hit points, then the balloons. A command is a throw, which names the loadout slot the balloon comes from, or an input, which is the stick, the heading, and the buttons held. `BUTTON_JUMP` is the first bit of the buttons. A throw also carries what the balloon becomes when it lands, and the burst event says it again: a `BurstClass`, which is a state (splash, explode or gas) and a kind of that state, two bytes after the slot of a throw and after the volatility of a burst. `BurstClass::is_valid` says whether a state and a kind go together, and both the decoder and the world refuse a pair that does not. A throw also carries what the balloon does to a player it bursts on: a `Harm`, which is the hit points it takes off at a point blank, its volatility, and up to two `StatusHit`s, each a kind (burning, corroding, choking, drowsy), a power from 0 to 255 and a time in tenths of a second. It comes after what the balloon becomes, 8 bytes in all. `Harm::is_valid` says whether every status is one of the kinds there are, and the decoder and the world refuse a throw with one that is not. A player in a snapshot carries the statuses on them as one byte of bits, `status_bit` of each kind, and a byte with a bit that is no status is refused.

**Decisions:**
- A throw carries its whole recipe until an inventory design exists. Once the server owns crafted balloons, the command can shrink to a slot number.
- Soft-body nodes are never sent. Clients run the jiggle locally from the high-level state.
- Events travel in a count-prefixed list with a tag per event, so new event kinds can be added without changing the framing.
- Detonation volatility is quantized to one byte.
- The simulation moves the players, so the client sends a stick and a heading and not a position. The heading is a `u16` in which a full turn is 65536, so it wraps by itself and resolves to about 0.005 degrees. Zero faces -z and a quarter turn faces +x, the way the lab's player turns.
- The input carries no pitch. A throw already carries its own direction, so the simulation has no use for where the head tilts, and other players' pitch can be added when they are drawn.
- The slot of a throw comes back in the `flags` byte of the balloon, so every client can find the drawing that goes with a balloon in flight from its owner and slot.
- A jump is a button held and sent with every input, and not a command of its own, because the client already sends its input every tick, so a button held is not lost with one packet and the simulation does not need to remember presses. The buttons are one byte, so there are seven more bits for other buttons. Bits nobody has given a meaning are ignored.
- The stick is `i8` from -127 to 127. -128 is not a stick value, and the FFI refuses it.
- Hit points are one byte in the player state, from `MAX_HEALTH` down to 0, and 0 means knocked out. The simulation owns them and the client only shows them. How long a knocked-out player has still to wait is not sent: the client shows a knocked-out player until their hit points come back, which is the whole of what it needs.

**Tests:** `tests/wire_tests.rs`.
- What a balloon becomes is worked out by the thrower's client from its whole mixture, which has up to eight ingredients and a temperature, where a recipe holds four chambers. The simulation has no table of the compounds, so it trusts what the thrower says and carries it to the burst. A server that does not trust its clients needs that table and the same rules, and neither is built. The wire still checks that the kind belongs to the state: five splash kinds, four exploder kinds and six gas kinds, `BURST_KIND_FIRST`, so a byte that is none of them is a refused message and not a panic.
- The harm is worked out by the thrower's client from the whole mixture, for the same reason as what the balloon becomes: the world has no table of the compounds. A client that lies about its harm would have a balloon that does what it likes, and a server that does not trust its clients needs the table. The volatility of the thrower's word is added to the world's own, which is none yet, and so adds to the damage and the reach as the design says it should.
- The statuses of a player are only their bits in the snapshot, and not how strong or how long: a client has no use for more than saying which are on, and the world has the rest. A player is one byte longer, and a snapshot of eight players and forty balloons is 1103 bytes, still inside the 1200 of a datagram.

**The jetpack and the dash.** The `buttons` byte of an input has more bits: `BUTTON_JET` (2, the jetpack is held) and four dash bits, `BUTTON_DASH_FORWARD`, `BUTTON_DASH_BACK`, `BUTTON_DASH_LEFT` and `BUTTON_DASH_RIGHT` (4, 8, 16 and 32). A dash is one event and the client holds its bit for a single tick. A player in a snapshot has three more bytes: `moves` (`MOVE_JETTING` 1 and `MOVE_DASHING` 2, anything else is refused), `fuel_q` (0 empty to 255 full) and `dash_q` (the wait for the next dash, 255 just dashed down to 0 ready). `PLAYER_STATE_BYTES` is 20, and a full snapshot is 1127 bytes.

**How a player is knocked out.** `DEATH_NONE` to `DEATH_SUFFOCATED` are the six ways, `DEATH_KINDS` is 6. A `Harm` has `death`, how a balloon kills the player whose last hit points it takes, written after the volatility, and a player in a snapshot has `death`, how they were knocked out, the last byte of the player and `DEATH_NONE` while standing. A death that is not one of the six is refused in both. `PLAYER_STATE_BYTES` is 21 and a full snapshot is 1135 bytes.

### `art.rs`
**What it does:** `ArtCanvas`, a 256 by 256 canvas with a 16-colour palette, and its codec.

**Decisions:**
- Raw form is a format byte, 48 palette bytes, and 32768 bytes of packed 4-bit pixels, 32817 bytes at most. A run-length form (palette index plus a 16-bit run length) is chosen automatically when it is smaller, so a blank canvas costs 55 bytes.
- The canvas was expanded from 64 by 64 on the owner's instruction, and nothing filters what players draw. That is deliberate. Player art is far larger than one datagram, so it must travel on a reliable stream, once per player, and never inside snapshots.
- Size and palette are constants at the top of the file. A 256-colour palette would need one byte per pixel and is not done.

**Benchmarks:** see `benches/benches/proto_bench.rs` (group `art_256x256`).

**Tests:** `tests/art_tests.rs`.

### `wire_tests.rs`
**What it does:** Round trips for every message, including input with both signs, with no button, and with every bit of the buttons, and the heading helpers (wrapping, negative turns, and a round trip of the wire value), the 1200-byte snapshot budget with 8 players and 40 balloons, rejection of every truncated prefix of a throw, an input, and a snapshot, bad tags, bad player and balloon counts, trailing bytes, and 20,000 pseudo-random inputs that must never panic. A throw and a burst carry what the balloon becomes and it comes back, in the bytes it should be in. Every pair of state and kind, 65,536 of them, is valid only if the kind is one of the state's (5, 4 and 6 kinds), and a throw or a burst with a pair that does not go together is refused by the decoder. The harm of a throw comes back in the bytes it should be in, a status that does not exist is refused in either of its two places, every kind of status has a bit and none has none, and a snapshot carries the statuses of a player and refuses a byte with a bit that is no status, for every byte there is.

The hit points of every player in a snapshot round trip, along with the rest of the player state.

The jetpack and dash tests check that a snapshot carries the moves, the fuel and the wait for the dash in that order after the statuses and refuses move bits that mean nothing, that the six button bits and two move bits are one bit each with none shared, and that an input command carries every button bit it is given.

The death tests check that each of the six ways is carried in a harm and any other is refused, that the ways are numbered 0 to 5, and that a snapshot carries how a player was knocked out as its last byte and refuses a way that does not exist. The test of the bytes of a throw has the death in it, and the places of the bytes after it moved by one.

### `art_tests.rs`
**What it does:** Round trips for blank, noisy, and hand-drawn canvases, the raw-size upper bound, malformed RLE input, and pseudo-random input that must never panic.

## CI and Workflows

- `.github/workflows/ci.yml` job `rust` builds, tests, lints, and formats this crate on Rust 1.75 and stable.
- `.github/workflows/bench.yml` runs `benches/benches/proto_bench.rs`.

## Fixes and Problems

### `wire.rs`
- Version 2 was written to give the arena players. The first sketch kept hit points, a selected slot, and pitch in the player state, 18 bytes each. None of them has a use before the combat rules exist, and the owner has not specified the rules, so the state was cut to id, position, heading, and a reserved byte.
- Version 3 was written to give the arena a jump. The input grew from five bytes to six.
- The test that fed a short snapshot header to the decoder had to change when the header grew by a byte: the old bytes now read as a player count of 200, so it checks the player limit and the balloon limit separately.

- Version 4 was written to give the arena hit points. A new field of its own was the first idea, and the byte that version 2 reserved turned out to be enough, so the snapshot is still 1095 bytes full. The reserved byte was renamed `hp` in the same step, so no code could go on treating it as spare.
- Version 5 was written for the balloon states. The first idea was to send the whole mixture, and a recipe holds only four chambers while a mixture in the lab holds eight ingredients and a heat, so the client works out the state and the kind and sends those two bytes. The old test of a throw with five chambers, `bad_tags_and_counts_are_rejected`, built its bytes by hand and stopped being a throw with five chambers when the two bytes went in after the slot, and was changed to put them in.
- A test helper in `wire_tests.rs`, `player`, multiplied the index of a player by 8191 in 16 bits and overflowed for the 99th player, which a debug build panics on. `oversized_snapshot_is_refused` failed because of it on the unchanged HEAD, before anything of version 5. It wraps now, as a release build always did, and the test is not changed otherwise.
- Checked with 25 deliberate changes to the burst class in `wire.rs`, `world.rs` and `lib.rs` of `tv_ffi`, one at a time, running every test of the workspace each time: all were caught. A first run of 27 left two alive, because the conditions they changed were redundant: the kind being under 15 when it is in the range of its state, and hashing the state when the kind says it. Both conditions were taken out and the run was done again from the start.
- Version 6 was written for the damage and statuses of balloons. The test of a throw with five chambers, `bad_tags_and_counts_are_rejected`, builds its bytes by hand and had to change a second time: it takes a valid throw now and sets the count, so that it does not have to be rewritten for the next field.
- Protocol 7: a player in a snapshot has `moves`, `fuel_q` and `dash_q`, and the button bits of the jetpack and the dash are new. The test helper that builds a player computed `255 - i * 7` and overflowed for the 40 players of the oversized-snapshot test, which a first run caught. It now wraps.
- Protocol 8: `Harm.death` and `PlayerState.death`. The tests that pin byte places, the count of chambers and the kinds of the two statuses, moved one place on.

### `art.rs`
- None recorded yet.

### `lib.rs`
- `PROTOCOL_VERSION` 8 and the snapshot size in the comment: 7 + 8 * 21 + 40 * 24 = 1135.

### `wire_tests.rs`
- Three tests are new, see above, and the helper that builds a player has a death.

### `lib.rs`
- `PROTOCOL_VERSION` 7 and the new snapshot size in the comment of `MAX_BALLOONS_PER_SNAPSHOT`: 7 + 8 * 20 + 40 * 24 = 1127.

### `wire_tests.rs`
- Three tests are new, see above, and the snapshot tests build a player with the new fields.
