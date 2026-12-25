# Decisions

## Decided

- **License.** Proprietary. Copyright (c) 2026 MidManStudio, all rights reserved. The full text is in `LICENSE`.
- **Scope for now.** The balloon-editing side only: crafting, compartments, the jiggle, and painting. The arena and the match flow wait.
- **Compounds.** They are defined in this game. The compound list from the grand-theft-grimoire project is a different game's and is not needed.
- **Chemistry.** Treated as finished and well optimised. This repo does not redo it. It only needs an adapter behind `ChemBackend` in `tv_sim`.
- **Networking.** Finish `mid-net` instead of adopting ENet. It is reusable in other projects. What exists today is described under Open, below.
- **Balloon art.** The canvas is 256 by 256 with a 16-colour palette, and nothing filters what players draw. That is intentional.
- **Android.** Required, not optional. The details and requirements are in `docs/ANDROID.md`.

## Open

### The shop (see `shop.odin` in `client/docs/client.md`)

- **Decided by the owner.** The shop sells chemicals by the litre, empty dispensers, glassware, stations and equipment. A bought chemical comes as a drum that goes on a dispenser. The medikit is bought.
- **First guesses.** A medikit is $20, the cabinet holds 5, and a new player has 1. Nothing is sold on credit.
- **Open.** The size of a drum, whether the starting money covers a dispenser as well as a drum, and when the lab starts empty.

### The water still (see `still.odin` in `client/docs/client.md`)

- **Decided by the owner.** Two stages, holding the heat and then switching flasks, and distilled or ultra pure water by skill.
- **First guesses.** 1000 ml boiler, at least 50 ml for a run. The band is 0.55 to 0.75 of the gauge and is held for 6 s. The run comes over in 12 s. The middle starts between 0.18 and 0.30 of the run and ends between 0.70 and 0.82. What is missed is lost down the waste. Water only.
- **Open.** Whether it should distil other liquids, and whether a run should cost anything.

### The cheat panel

- **On by default** in every build, until the owner wants a release without it (`-define:TV_CHEATS=false`).

### Chemistry integration

- The compound pages are turned into constant tables by `scripts/gen_chem.py` and read by the `chemistry` package, and the lab does not use them yet. The game does not read the pages while it runs, because the client's DixScript binding cannot follow imports or read decimals. Whoever changes a page runs the script again, and CI checks that they did. Whether the owner can run it from a phone is not known.
- The engine's own readings of the rules are listed in `docs/REACTIONS.md` under "What the engine does with them": the tie rule (most inputs, then a station of its own, then the one listed first), that a made compound never counts as poured in the wrong order, that a reaction stays done while its conditions hold and can act again after they have stopped holding, that a failure with nothing to make leaves the vessel as it is, eight compounds to a vessel at most.
- Ethylene, sulfur dioxide and hydrogen are drafts written by Claude, as their pages were missing.
- Wiring it in means a vessel holds a mixture instead of one compound, which touches the vessels, the filler, the oven, the stream, the balloon recipe (one compound id for each of four chambers on the Rust side), the loadout file and the lab menus.

- **Which level a balloon uses.** `chemistry_core` in unity-chem-sim is an atom-level simulation behind a handle-based C API. `nuclear_core` works on macroscopic samples. A balloon needs a compound-level answer, which `ChemBackend` expects. A table of compounds written for this game, plus adapters over the two crates where they help, would fit.
- **The Rust floor of `chemistry_core`.** It is declared as 1.83, and it has no heavy dependencies. The cause is twenty `const` uses of `f32::from_bits` (18) and `to_bits` (2) in its vendored mid-math: `f32::from_bits` only became a const fn in Rust 1.83. In a scratch copy, replacing those twenty sites with `transmute` (const-stable since 1.56) let mid-math, `chemistry_core`, `nuclear_core`, and `mid-collections` all compile on Rust 1.75, and the library tests (873 across the four crates) passed identically on Rust 1.91 before and after. The remaining external crates are `lazy_static` on non-wasm targets and `criterion` for benches. Until mid-math is patched upstream, an adapter would live outside the root workspace, the way `benches/` does. The patch is delivered separately as `mid-math-const-bits.patch`.
- **mid-math in this repo.** Not used. `tv_sim` does its vector arithmetic on plain `[f32; 3]` arrays and has no dependencies. Adopting mid-math would be reasonable once the sim needs more than a few vector operations.

### Networking with mid-net

- **What exists.** Per its own doc: QUIC with unreliable datagrams for state and reliable streams for events, a hand-written wire format, a `Transport` trait with a loopback implementation, and a generic `Connection<T>`. The native backend over `quinn` compiled once on CI. The browser backend was written but has never compiled.
- **What is missing for this game.** Its C interface exposes only the packet codec, not `Connection`. The Odin client needs a concrete connection type behind C functions, because Rust generics cannot cross the boundary.
- **Fit.** Snapshots map to datagrams, and balloon art and one-time events map to reliable streams. That matches how the art canvas is now sized.
- **Untested.** `quinn` on 32-bit ARM Android has not been tried.

### Game rules that are still placeholders

- Total balloon volume (1000 ml), chamber count (4), the burst combining rule, the blast radius formula, launch speed per unit of power, and spawn positions are scaffold values in `tv_sim`.
- Players walking a round arena of 20 m radius exist in the simulation, and balloons burst on the ground and on the wall. Hit detection, damage, hit points, respawn, and the kill cam do not, because the combat rules are not specified.
- The arena numbers are first guesses to tune by feel: walking speed 3.2 m/s, jump speed 3 m/s (the lab's, about 46 cm), throw power 6 to 18 m/s over 1.2 s of holding, 0.5 s between throws, a throw height of 1.5 m, eight spawn points on a ring of 14 m, and a coliseum with five tiers and an outer wall 12 m high.
- The incinerator takes only the balloon in the hand, and what it burns is gone for good with no undo. It starts at the east end of the south counter, past the loadout rack, and can be picked up and put down like the hot plate. A file from before that is given it back at that place.
- **Open: the building.** What was built is the lab, a hallway and three rooms, each a scene that exists only while the player is in it, joined by doors that are walked into, with a fade of 0.4 s each way. The sizes (the hallway 36 by 6 m and 4.2 m high, the rooms 10 by 8 m), the places of the doors (the lab at the west end, the shop and the broker on the north wall, the range on the south wall) and the 0.4 s are first guesses. The hallway was 36 by 3 m and 3 m high until the owner said it was way too small and gave no size, so it was doubled in width and made 1.2 m higher, and the rooms were left as they were. The shop and the range are empty, with the names of the design's list, and the broker has a counter and a board. The lab keeps what is on its counters while the player is out through a door, and the rest of the building keeps nothing, since it has nothing. Whether a door should be a vestibule that closes and opens with the load behind it, and what a room keeps when it is left, are open. None of it has been seen on a phone.
- The lab is to grow into a full building with a shop area and a firing range, where flasks are bought when they have been destroyed, along with equipment. The owner will work out the game loop and the chemicals himself, and nothing of it is built.
- The player character is a temporary low-poly stand-in, 668 triangles in six stiff parts moved by a pose. The owner wants a soft, ragdollable one that has weird physics when blown up or melted, which is a different thing: the likely way is the balloon's soft body, limbs as chains of particles, and a stiffness that falls as it melts.
- The arena has a stand-in bot as a second player so there is somebody to look at. It wanders, jumps, and throws water, and it has no purpose until the combat rules exist.
- The drawing screen has the tools on the right and the balloon on the left, as the owner asked. A way to put an image from the phone straight onto a balloon was asked about and looked into, and is not built. What was found: the app is a pure native activity with no Java (`hasCode="false"`), and Android gives the result of a picker to the activity's `onActivityResult`, which a native activity does not pass on, so a system picker needs a small Java class, `hasCode="true"`, and `javac` and `d8` steps in `android.yml`, which cannot be tried outside CI. Without Java, the app can ask for All files access (`MANAGE_EXTERNAL_STORAGE`, a switch in Settings that a sideloaded app may use) and read a folder such as `/sdcard/TerminalViscosity` itself, with JNI calls to framework classes only to open that Settings page and to ask whether it is granted. Putting a file in the app's own `Android/data` folder is not dependable from Android 13, where most file managers cannot open it. As built, raylib reads PNG and not JPEG, and Odin's own `core:image/jpeg` decoded all four of the owner's JPEGs, so decoding is not the obstacle. The art is 256 by 256 in 16 colours and the wire format already carries 16 colours with each drawing, so an image can bring its own palette. On four of the owner's images the error against the original was, in mean squared error per channel, about 460 to 1730 for the nearest colour in the game's palette, 24 to 68 with dithering, and 5 to 183 with the image's own 15 colours. Which way to get the file in is the owner's choice.
- A thrown balloon is used up and a reload, after 2 s, gives back the balloons the match started with. An empty basket reloads by itself, as the owner asked. The owner asked for it ("empty basket need reload"), and what it should cost is open. With no balloon on any hook the arena offers three plain water balloons of 500 ml, which was not asked for.
- Drawn between ticks, the arena shows the world one tick, 17 ms, late.
- Other players' balloons are drawn plain at 500 ml, because the snapshot carries neither their fill nor their drawing. Drawings are meant to be sent once, when a player joins, and that is not built.
- Tick rate is 60 Hz. The snapshot rate is not chosen.

### Combat in the arena (assumed so that a player can be hurt)

None of this was specified. It was written so that the stand-in bot could be hurt, and the numbers are first guesses to change by playing.

- **Hit points.** 100 each. A direct hit by a plain balloon takes 20, so five knock a player out. Volatility adds up to 80 more, which is nothing until the compound database is shared.
- **Splash.** A burst hurts everyone but the thrower within its radius, by less the farther it is, down to nothing at the radius, measured to the body. The radius is the radius of the burst, 1 m for a plain 500 ml balloon.
- **The thrower.** Never hurt by their own balloons. Whether they should be is open.
- **Knock-out.** At 0 hit points a player is down for three seconds: no walking, jumping or throwing, and balloons pass through. They come back at their own spawn point with full hit points. Nothing counts knock-outs, and nothing is shown for them yet, such as a kill cam.
- **Who threw.** The snapshot does not say whose balloon hurt whom. The client shows a red cross whenever any other player is hurt, which is right while there are two players and no more.
- **The bot.** Its distances, its timing, its aim error and its lead (see `bot.odin` in `client/docs/client.md`) are guesses. At the range it likes it hits a standing player about two times in three. It sees about 40 percent of the balloons that come at it, reacts after 0.25 to 0.45 s and rests 1.2 s after a sidestep. Before that it dodged every balloon and could not be hit, and now a thrower who aims as well as the bot does hits it about half the time. All of these are guesses to tune on the phone.
- **The throw pad and the controls.** The throw pad turns the view by how far its finger moves, as the look finger does, instead of a rate stick. The first fire stick (fixed middle, squared response) was too sensitive to aim with, and the second (floating, straight-line response at 1.8 and 1.2 rad/s) was reported on the phone as still needing work on aiming and movement. The owner pointed at Tower-Of-Babylon, whose controls `touch.odin` follows: the walking stick floats in the left half with a ring 19 percent of the screen height and a dead zone of 0.08, the look finger is any finger on the right half, and the view cannot turn more than a fifth of the screen height in a frame. All these numbers are Tower-Of-Babylon's and none has been tried in this game on a phone. The view turns at the lab's `LOOK_SPEED` for every finger, which is also untried for aiming a throw.

### The jetpack and the dash (see `moves.odin` and `scene_arena.odin` in `client/docs/client.md`, and `world.rs` in the simulation's notes)

The owner said how they are controlled: the jetpack is a second tap of the jump button that is held, and the dash is its own button that shows up when the stick is dragged all the way out in a direction. Every number is a first guess to change by playing.

- **The jetpack.** A full tank is 3 s of flight and an empty one fills in 2.5 s, only while the player stands on the floor. It pushes up at 18 m/s squared on top of gravity, so a climb tops out at 4 m/s, and does not push above 8 m of height, where the player coasts about 0.8 m further. The jump speed, 3 m/s, is the lab's.
- **The dash.** 12 m/s for 12 ticks, which is 2.4 m, forward, back, left or right of where the player faces, with 72 ticks, 1.2 s, from one start to the next. It costs no fuel, can be made in the air and does not change the height. A drowsy player dashes at half the length. A dash that has started is finished even if the player is knocked out in it.
- **The controls.** A second tap counts if it begins within 0.35 s of the first beginning. The stick is at the rim at 0.9 of its travel. The dash button stays up 0.3 s after the stick comes back, so that the other thumb can reach it. It sits just left of the jump button, and says the way it dashes.
- **Open.** Whether the dash should cost fuel or share the wait with the jetpack. Whether the jetpack should steer or hover. Whether the dash should be eight ways. Whether the dash should be longer on the ground than in the air. How the bots use them: they do not yet. Where the dash button lies for a thumb: not tried on a phone.

### The doors (see `building.odin`, `door_view.odin` and `scene_place.odin` in `client/docs/client.md`)

The owner said the doors looked janky and gave no more. What was found and changed, as guesses at what he saw:

- **The leaves twitched.** How open a door was came from how far the player was from it, so walking to and fro near it moved it to and fro. It is a thing of its own now: it takes half a second to go from shut to open when the player comes within 3 m, and shuts when they go past 4 m, and between the two it goes on as it was. The leaves ease. The door the player comes through is open when they arrive, and shuts behind them when they walk off.
- **The player froze at the door.** Going through, the player stood still while the screen went black in a quarter of a second. They now walk on through the doorway at 2.4 m/s for the 0.4 s that the screen goes black, drawn toward the line down the middle of it, and the fade eases in and out.
- **The leaves were plain slabs, and the open door was a black hole.** A leaf has a plate let into it, a handle by the middle, and a line in the color of the place beyond along the edge where the two meet. The back of the vestibule is lit dimly in that color.
- **Open.** Whether the sign over a door should say where it goes (it is a glowing bar, and the name is on the screen when a door is near). Whether a door should open for a player coming fast, or only one walking at it. Whether the leaves should swing. Sound.

### Deaths and clouds of gas (see `death.odin`, `fall.odin` and `scene_arena.odin` in `client/docs/client.md`, and `world.rs` in the simulation's notes)

The owner chose death effects and gas clouds as the next piece. His notes describe two ways of dying: an acid melts the player, and an exothermic balloon catches them on fire. The rest are guesses.

- **How a player is knocked out.** The world says how: the death of the balloon that took the last hit points, from the compound that does the most of the damage, or burned or melted when the burning or the corroding did it, whichever was stronger and fire for a tie. It is in the snapshot while the player is down.
- **What it looks like.** Melted: the body squashes down and spreads over 1.6 s, green bubbles come off it, and a green puddle is left on the floor for 4 s from the start. Burned: it falls over backward in 0.5 s and lies there on fire until 2.5 s. Suffocated: the same with sickly fumes. Soaked and blown: the same, with a splash or a puff of dust at the start. None in particular: the same fall. After 2.5 s the body is gone. A player who is up again at 3 s does not have the puddle taken away.
- **The player's own death** is not shown, since the camera is the player's eyes. Whether it should be is open.
- **Clouds of gas.** A gas stays where it burst, as wide as it reached, for 4 s, and every half second puts its statuses on every player inside it who is not knocked out. The thrower is reached too, which was assumed. A cloud does not move, thin or block the view, and at most 6 stay. Smoke that hides things, a flood and confusion need statuses that do not exist yet.
- **Open.** What the ways of dying not described should look like, and whether the thrower should be spared. How long a cloud should stay and how often it acts. Whether a cloud should thin at its edge. Whether a body should get up again after a melt, or leave something to be cleaned up. A death for the local player.

### The basket (see `basket.odin` and `arena_view.odin` in `client/docs/client.md`)

The design says the player carries a basket of balloons in the left hand. Nothing else was said, so the first one is the smallest that shows it.

- **What it is.** A drawing and a place for the balloons of the loadout. It holds the balloons of the loadout, three slots, and a balloon that is thrown is used up: the next slot that has one is chosen, and the last throw leaves the basket empty. The balloon in the right hand leaves its place in the basket empty. With nothing in the loadout the basket has three plain water balloons. A first version had one, which was the chosen one in the right hand, and so the basket looked empty.
- **The reload.** It starts by itself when the last balloon is thrown. A short basket can be topped up early with a button above the jump button, bright when the basket is short and no reload is going, dim otherwise, and the R key on a desktop. It takes 2 s, during which nothing can be thrown and a throw being charged is let go, and then the basket is as the match started, with the first balloon chosen. It gives back the balloons the player came in with, for nothing: nothing is used up in the lab yet. A player who comes back after a knock-out does not get the basket filled.
- **Where.** 0.55 m ahead, 0.28 m to the left and 0.28 m below the eyes, 0.28 m by 0.10 m by 0.17 m, and the balloons at 0.7 of their size, 0.07 m apart. It does not sway with walking, the dash or the jetpack, and it is hidden while the player is knocked out.
- **Open.** What a reload should cost, and where the balloons should come from, which is where the lab and the way back for a player with no ammo come in. Whether a knock-out should fill the basket. How many balloons it should hold. Whether a balloon is picked by touching it in the basket. Whether it should sway. Whether the left hand should do anything while the jetpack burns.

### Aim assist (see `assist.odin` in `client/docs/client.md`)

The design says throwing needs aim assist, and the owner chose it as the next piece. Nothing was said about how, so the first one is the kind that bends the shot when it is let go, which other games call bullet magnetism and which is the least noticed.

- **What it does.** A player in a cone of 8.6 degrees round the aim, between 2 and 40 m, is helped toward: the throw is bent 0.9 of the way to the throw that meets them, with the arc for the strength it was charged to and a lead of 0.9 of their walk. A throw too weak to reach is left as aimed. A ring on the screen shows who, orange when the charge reaches and dim when not.
- **What it does not do.** It does not move the view, slow the turn over a target, or snap to one. It does not beat a bot that sees the balloon coming and sidesteps or dashes.
- **Open.** The cone, the strength and the lead, which are all first guesses, and whether it should be weaker against players than bots, or off for a bet fight between labs. Whether the view should be slowed over a target, which suits a touch screen. Whether it should lead a player who is flying. Whether a player should be able to turn it off.

### Reactions by compound (the owner's idea)

The owner will rework the chemicals and the recipes himself, and proposed that instead of one general reaction matrix each compound gets its own page of reactions, that more than two compounds can be combined to make something else, and that the player buys or unlocks certain mixtures. Questions that the owner will have to settle when he does:

- Where a reaction of three compounds lives. On the page of each of them, written once and listed on each, is the likelier way, so that a page is a complete answer to what can be made with its compound.
- Which wins when a mix is covered by several: the whole set, if one is defined, and the pairs inside it only if not, seems the plain rule.
- That the order of pouring does not matter, or does, and whether a mix is a set of compounds or a set with amounts.
- What an unlock is: a flag per reaction that the player holds, and what a mix the player has not unlocked does when it is made, whether it still happens, or is refused.
- The server has an empty table, so volatility, and with it the damage a balloon does beyond its base, depend on how that is shared.

The pages and the engine are built, and the book in the lab has a page for each compound. `carry.compound_density` is the one place a density would go, for the scale.

The owner's plan for it is locked in `docs/DESIGN.md`, and a format for the pages that answers the questions above is proposed in `docs/REACTIONS.md`. The owner has seen it and asked for two things that are in it: a reaction level of at most two, and a base colour and shader seed for each liquid. What is still open: whether electrolysis counts as a level, whether a catalyst does, the shader itself, and the product pages beyond the first thirteen. The book is a first version that has not been seen on a phone, and open in it are whether it should show the real name and formula of a compound, whether a page should show only what the player has unlocked, and the eight lines to a spread.

### Lab equipment added (see `equipment.odin` and `gear.odin` in `client/docs/client.md`)

- **Vial racks.** Four, with twelve holes each, and 24 empty vials start in them. A vial is a small vessel that holds about 33 ml. It is drawn into a free hole within 3 cm when it is let go of. Whether vials should be able to hold more than one compound, and whether they are for carrying samples or for storing, is open.
- **First aid cabinet.** Back to full health at once and any poison out, then it rests for 30 seconds. It is the only thing that heals in the lab. The numbers are guesses, and whether the cabinet is to give less, or cost something, is open.
- **Open: lab danger.** The owner said nothing heals by itself in the lab and that toxic stuff slowly kills the player until they heal up by hand. He gave no numbers, and these are guesses: a full poison takes 2 hit points a second; poisons add up to a full one; none wears off; burning, corroding and choking count and drowsy does not; only a spatter or a blast poisons, by the share that reaches the player and with the hood holding back four fifths; the cabinet is the cure. A player who is poisoned while the cabinet rests can die before it is ready, which may be right or may not. A spill on the floor and the fumes of the oven poison nobody yet, and nothing ticks while the player is out through a door.
- **Scale.** Reads the glass and the contents in grams, with a tare. Every compound weighs a gram a millilitre until the compound table has a density.
- **Shelves.** Two shelves of forty bottles in the colours of the compounds in turn, with pale labels without writing. Whether a shelf bottle is ever to be taken, or to say what it holds, is open.
- **Not built:** the graduated cylinder and the dropper, the fridge, the waste bucket and the whiteboard that were suggested.

### The lab room

- **Decided: first person with a floating joystick and a look drag.** A pointer-tap walk was the alternative.
- **Decided: the room is in metres.** The balloon's physics runs at a scale where it is 2 units across, so in the lab it will be drawn scaled down. The ratio is not chosen.
- **Open: the look.** It is a clean light room with dark counters and teal glow, a mix of the dark teal and white clinical references. Palette and glow are constants at the top of `layout.odin`.
- **Open: where the other stations go.** A sink with a drain is on the west counter, a fume hood on the north counter, and the balloon fill station on the south counter. A reaction oven is on the north counter. The chamber machine, the hot plate and ice bath, the scale, the storage racks and the recipe terminal have no place yet. The loadout rack and the first aid cabinet hang on a wall: see the walls below.
- **Open: ceiling.** The ceiling is flat with straight light panels. The hexagon panels in one reference are not done.
- **Decided: a violent mix hurts.** A blast damages the player and breaks the container, and a spatter stings and spills some liquid. Mixing is a button pressed with one vessel held over another.
- **Decided: the liquid simulation is for the lab only.** The gameplay balloon does not use it. On the first phone runs the simulation cost 4.3 microseconds a particle each step, so a 125 ml splash fits the frame budget at 3 cm cells and not at 2 cm.
- **Decided: pouring is aimed with the crosshair.** The held vessel tips over while a button is held, and the stream goes into the vessel under the crosshair if it is within 1.5 m. Under a tap on the bottle wall the same button fills the vessel.
- **Open: the lab's gameplay loop.** The lab is to have its own enjoyable loop. Not everything is open from the start, and there will be a store and things earned by playing, but that comes later, once the lab feels right. The taps already have an `unlocked` flag as the place for it, and the reaction matrix menu shows every pair for now, where later it could show only what has been found.
- **Open: the numbers of the workstations.** The fume hood stops four fifths of a blast's damage, a balloon holds 1000 ml at its natural size and bursts at 1.35 times that, a fresh one is clamped two seconds after one is lost, and an overfill hurts nobody. All are first guesses to tune by playing. A reaction in the balloon hurts as in a vessel.
- **Open: heat.** A fully hot liquid adds 0.6 to the volatility of a meeting and a fully cold one takes 0.6 of it away, the plate warms in about five seconds and the liquid cools back in about half a minute, and the plate is always on. All are first guesses. The matrix menu shows the volatility in the room. Solids that can be dropped into a mixture come later.
- **Open: the loadout.** Three hooks, set in one place. The drawing is one per balloon, which is assumed. The loadout is saved to a file when it changes and read back at the start, with its drawings. It is not sent to the server yet. A balloon is let down to 1000 ml when tied. A balloon in the hand swings from its neck and has no knot yet.
- **Open: the bag, the bottle wall and the soap.** Dispensers are items that the bag and the bar hold, that a tap carries as a copy to a free mount of the wall, and that the pick up button takes off the wall, and the wall decides which taps work. Nothing buys, fills or gauges a dispenser yet, and a dispenser's liquid is endless. The loadout rack and the first aid cabinet can be moved, and the lab has only the ten mounts to put dispensers on, which a rack or a cabinet on the bottle wall can cover. The bag has 12 slots and the wall 10, which are guesses, and nothing locks either. The soap washes hands in 2.5 s and does nothing else, as the owner said.
- **Open: the walls for the loadout rack and the first aid cabinet.** The owner chose the north, the south and the bottle wall. What was built is a free place along the wall on the 5 cm grid, like the counters, and not a fixed set of mounts, because the rack is 1.5 m wide and the cabinet 0.6 m: whether he meant fixed mounts is not asked. They are not turned by the player, the wall decides which way they face. The rack takes the floor of the counter in front of it, as it always did, so no station may stand there, and a cabinet only takes what is over the counter from 1.5 m. On the bottle wall a rack or a cabinet covers the mounts it is over, and a dispenser and a wall thing may not share a mount. The west wall takes none. None of it has been seen on a phone.
- **Open: the balloon states.** What was built is the choosing and the showing: `burst.odin` gives a gas when the mixture is at or over its boiling point (the boiling points of its compounds by their share of the volume, against its temperature), an explosion when its volatility is at least 0.5, and a splash otherwise. A compound can be lit when its flash point is at or under the temperature, and then it is as volatile as it is unsafe. The kind comes from the strongest status of the mixture's harm and then from how it kills: corroding and burning make an acidic or an exothermic splash, choking a toxic blast, choking or corroding a toxic gas, burning a burning gas, and drowsy a confusing gas. Every number and every mapping there is a first guess. The unsafe meter that reactions raise is not used. Six kinds cannot happen until the harm has a cold, a flood and a loss of oxygen. The thrower's client says what the balloon becomes and the world trusts it, because the world has no table of the compounds, and a server that does not trust its clients needs that table. What a balloon does to a player is built as the owner chose, damage and statuses: burning and corroding drain hit points, choking stops throwing and drowsy slows the walk. The numbers are first guesses: 10 hit points a second at full power, half the speed at full power, and the volatility that the thrower says adds up to 80 hit points to the damage, as the design had it. With the pages' numbers a balloon of sulfuric acid or of ether takes a full set of hit points at a point blank. A gas does its harm once, at the burst, to whoever is in reach, at full strength, and is not a cloud that stays, which is open. An explosion is drawn as a blast of volatility 0.8 and a gas as four seconds of mist, which is only how it looks. None of it has been seen on a phone.
- **Open: the blending pen.** It smudges and dithers, which is one reading of a pen that blends, and might not be what is wanted. Its reach, which is a five by nine window of pixels, and its strength, which is one pass for each dab, are first guesses.
- **Open: the oven spout.** It is off the right end of the oven over a tray, and a vessel is filled held near it or standing on the tray. The product comes out at the temperature of the room.
- **Open: the drawing.** The picture is made on a tablet beside the paint station and goes once round the balloon and from the tip to the bottom, so it is pinched under the clamps. Color 0 is no paint and the eraser, so there are 15 paints, which is an assumption. There are three brushes and eight undos. Drawings are saved with the loadout in the byte layout of the Rust codec, which the Odin code matches byte for byte, and are not sent yet. The second clamp is only for show, so how it pins the soft body is not done. The palette and the sizes of everything on the screen are first guesses.
- **Open: the oven.** Its four ports are mixed first to last, a run takes 6 seconds at normal speed, nothing is lost in a run, a port holds one liquid at a time, and a run cannot start until the tank is emptied. All are first guesses. Whether the oven should also feed the balloon, so a product goes into a balloon without a vessel, is not decided.
- **Open: the speed of liquid.** Pours, taps, the spout of the oven, and its run go 1, 2, 4, or 8 times faster by a button, and a faster speed makes each drop stand for more liquid. The setting is not saved. It belongs in the settings screen that is still to be built.
- **Open: what a filled balloon becomes.** It cannot be taken off the clamp yet. That needs the loadout rack, and the tie that gives it its knot.
- **Open: the look of a blast.** Particles, a ring, a flash of light on the room, a knock to the view, and a wobble of the picture, scaled by the power of the blast and smaller in the hood. Sizes, counts, and timings are first guesses, and none of it has been seen on a phone. Scorch marks, per-liquid looks, and sound are not done.
- **Open: the numbers of a bad mix.** The reaction matrix, how much a blast and a spatter hurt, how fast a poison drains, and the reset of the lab when the player is knocked out are first guesses to tune by playing.

### Local data

- **Decided: the DixScript library is loaded at run time and not linked.** A missing library then becomes a message on screen. Its Android build comes prebuilt from DixScript's own repository, pinned by commit and checksum.
- **Decided: the game crates stay dependency-free.** DixScript lives in the client only. The server can read the same `.mdix` files with the `dixscript` crate.
- **Open: where shipped content lives.** The plan is compound, reaction, and membrane tables as `.mdix` files in the APK's assets, read with raylib and parsed with `mdix_load_str`, with a content hash at the handshake. Nothing is built yet.
- **Open: what a save protects.** DixScript can compress and encrypt files. The server stays the authority, so a save cannot grant power, and encryption would only deter casual editing.
- **Open: other platforms.** Only the Linux and Android libraries are wired up. DixScript's repository also ships Windows, macOS, and other Android builds.
- **Open: the Rust version.** The core DixScript crate declares 1.75, its C library crate declares 1.85, and the game crates keep a 1.75 floor. The prebuilt library avoids the question for the client.

### Balloon body

- **Mesh detail.** The balloon is a geodesic sphere of frequency 6 (362 vertices). Frequency 8 (642) is smoother and costs about 1.7 times as much. The right value depends on how the physics runs on the phone, which is not measured yet.
- **The knot.** It is a separate small mesh placed on the tip vertex, because the balloon's own mesh is too coarse to show one. A finer neck would let the balloon's own mesh carry it.
- **Compartments and membranes.** The editing menu will need inner walls that only break on impact. The balloon is currently one closed shell with one volume constraint. Inner chambers would add more volume constraints and shared membranes.
- **Painting.** The art canvas needs a way to map flat pixels onto the balloon. The mesh has no texture coordinates yet, apart from the knot weight in the first one.
- **Optimization level on Android.** `-o:minimal` is the safe level, `-o:size` is much faster and compiles, and neither `-o:speed` nor `-o:aggressive` compiles for 32-bit ARM with this Odin release. Whether `-o:size` runs correctly on the phone is untested.

### Art

- Whether 16 colours is enough, or a 256-colour palette should replace it.
- Hosting the game on Google Play would bring a user-generated-content policy, which expects reporting and blocking tools. Sideloading does not.

### Placing stations (see `placed.odin` and `blueprint.odin` in `client/docs/client.md`)

- The owner said that stations stand only on the counters, wherever there is space, and are carried as a see-through copy that shows red where it cannot be put down. Whether "specified places" meant the counters with free positions (built, on a 5 cm grid) or fixed spots is not confirmed.
- Whether the island and the west counter should take stations, as they do now, and whether the bottle wall counter should not.
- Quarter turns only. Whether the display of the scale should face the player wherever it is put, which it does not.
- Every station can be carried now: the hot plate, the ice bath, the scale, the incinerator, the hood, the balloon filler, the reaction oven, the sink, the paint station, the loadout rack and the first aid cabinet, and dispensers as copies to a mount of the wall. The order for the rest is the owner's to give.
- A knock-out puts the vessels back at their starting places even where a station now stands.
- The bar along the bottom of the lab: six slots (a guess), stations only for now. Dragging a station out of a slot makes a copy that follows the finger and is put down where the finger lifts, or back in the slot if it cannot stand there or the finger lifted over the bar. A tap on a slot carries the station on the crosshair, and a press on a free slot while carrying puts the station away in the bar. Picking up from a counter still carries the copy and does not put it in the bar. All of this was chosen by Claude from the owner's description of a bar that things are dragged out of, and he has not tried it.
- Whether the bar should hold dispensers, vessels or other things as well, and how things get into it besides being dragged from the bag or put away while carried.
- Whether aiming a station with a thumb is easy enough. The copy is moved in until it is wholly on the counter so that a 0.7 m counter can be aimed at, and a nudge button has not been tried.

### Browser build

- `vendor:raylib` in the pinned Odin release ships a prebuilt web library, so Odin has raylib support for WebAssembly. The Emscripten link step, the browser main loop, the Rust library for `wasm32-unknown-emscripten`, and hosting are not built or tested. Shaders for it already exist in `client/shaders/glsl100/`.

### Housekeeping

- The Odin foreign import lists Linux desktop libraries only. The Android build does not use them, because it links with the NDK in `scripts/build_android.sh`.
- No devcontainer.
- **Open: the money loop.** The owner said to start it, and answered that a vessel is carried to the broker through the doors, that a contract's deadline is real minutes stopped while the game is closed, and that debt lets the player take loans for supplies or bets and, deeper, sell off lab equipment, without the game ever becoming unplayable. He gave no numbers, and these are guesses: a balance of 200 to begin with, 50 for a knock-out in the lab and none for one in the arena, a sale at 5 times the price per litre of the compound page by its purity band, 1.5 times more for a contract, 600 s to fill one, two requests that take turns (400 ml of dilute sulfuric acid at 0.4, 250 ml of ethyl acetate at 0.5), and a contract that runs out costing nothing. Only liquids that were made are bought, since the dispensers are free and endless, and the whole vessel is taken, with what the contract did not ask for. The pages price a litre at 8 to 40 and a vessel holds under a litre, so the markup is what makes a sale worth more than a few units. Not built: loans, the selling off of equipment and how deep is too deep, which equipment goes and what stays so that the game stays playable, bets and what a won bet pays, what a contract that runs out should cost, who sets the contracts, and a way to see the contract without going to the broker (the top left shows it once it is taken).
- **Open: the saves as documents.** The money, the stock and the loadout are DixScript documents (`tv_money.mdix`, `tv_stock.mdix`, `tv_loadout.mdix`) written and read through the `store` package, with flat names, since the pinned library writes dotted names that it cannot read and has no arrays. The text files of before are read when there is no document and written when the library is not there. Open: whether to drop the text files once the documents have been on a phone, compression and encryption of the documents, and whether a fixed upstream library should allow nested names.

