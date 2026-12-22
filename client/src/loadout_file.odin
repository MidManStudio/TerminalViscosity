// ============================================================================
// NOTICE: Full documentation, design decisions, and fix history for this file
// live in docs/client.md, section "loadout_file.odin"
// ============================================================================

package main

import "carry"
import "core:fmt"
import "savedata"
import "store"

LOADOUT_FILE :: "tv_loadout.mdix"
LOADOUT_TEXT_FILE :: "tv_loadout.txt" // the file of before, which is read when there is no document and written when the library is not there

// Makes the store for drawings if there is none yet, and reads the balloons the player
// saved last time into the loadout. A missing file is the first run and is not a problem,
// and a file that is damaged gives back what could be read. It cannot stop the game.
loadout_load :: proc(game: ^Game) {
	if game.art == nil {
		game.art = new(carry.Art_Store)
	}
	if ds, opened := saves_open(LOADOUT_FILE); opened {
		defer saves_close(&ds)
		if n := carry.from_source(store.db_source(&ds), &game.loadout, game.art); n > 0 {
			fmt.eprintfln("loadout: %d balloons read from %v", n, LOADOUT_FILE)
			return
		}
	}
	io := raylib_files()
	text, found := io.read(io.data, LOADOUT_TEXT_FILE, context.allocator)
	if !found {
		return
	}
	defer delete(text)
	n := carry.loadout_deserialize(text, &game.loadout, game.art)
	fmt.eprintfln("loadout: %d balloons read from %v", n, LOADOUT_TEXT_FILE)
}

// Writes the balloons of the player to the file, so they are there next time. It is
// called when a balloon is moved, when a drawing is finished, and when the lab is left,
// and a failure to write is a line of text and nothing more.
loadout_save :: proc(game: ^Game) {
	if game.art == nil {
		return
	}
	f: savedata.Fields
	defer savedata.fields_destroy(&f)
	carry.to_fields(&game.loadout, game.art, &f)
	if saves_write(LOADOUT_FILE, &f) {
		return
	}
	text := carry.loadout_serialize(&game.loadout, game.art)
	defer delete(text)
	io := raylib_files()
	if !io.write(io.data, LOADOUT_TEXT_FILE, text) {
		fmt.eprintfln("loadout: could not write %v", LOADOUT_TEXT_FILE)
	}
}
