// ============================================================================
// NOTICE: Full documentation, design decisions, and fix history for this file
// live in docs/client.md, section "money_file.odin"
// ============================================================================

package main

import "core:fmt"
import "economy"
import "savedata"
import "store"

MONEY_FILE :: "tv_money.mdix"
MONEY_TEXT_FILE :: "tv_money.txt" // the file of before, which is read when there is no document and written when the library is not there

// Reads the money of the player and the contract on the board, from the DixScript document if there is one and else from
// the text file of before. A missing file is the first run, which starts with the money of a new player, and a file that
// is damaged gives back what could be read. It cannot stop the game.
money_load :: proc(game: ^Game) {
	economy.economy_init(&game.econ)
	if ds, opened := saves_open(MONEY_FILE); opened {
		defer saves_close(&ds)
		if read, ok := economy.from_source(store.db_source(&ds)); ok {
			game.econ = read
			fmt.eprintfln("money: %d, from %v", game.econ.balance, MONEY_FILE)
			return
		}
	}
	io := raylib_files()
	text, found := io.read(io.data, MONEY_TEXT_FILE, context.allocator)
	if !found {
		return
	}
	defer delete(text)
	read, ok := economy.deserialize(text)
	if ok {
		game.econ = read
	}
	fmt.eprintfln("money: %d, from %v", game.econ.balance, MONEY_TEXT_FILE)
}

// Writes the money and the contract, with the seconds left on it. It is called when something changes, now and then
// while a contract is running, and when the game is left, and a failure to write is a line of text and nothing more.
money_save :: proc(game: ^Game) {
	f: savedata.Fields
	defer savedata.fields_destroy(&f)
	economy.to_fields(&game.econ, &f)
	if saves_write(MONEY_FILE, &f) {
		return
	}
	text := economy.serialize(&game.econ)
	defer delete(text)
	io := raylib_files()
	if !io.write(io.data, MONEY_TEXT_FILE, text) {
		fmt.eprintfln("money: could not write %v", MONEY_TEXT_FILE)
	}
}

MONEY_SAVE_EVERY :: 600 // frames between writes while a contract is running, so a game that is closed has the clock near where it was

// One frame of the money: the clock of a contract that has been taken runs in every scene, a contract that runs out is
// said so, and the clock is written now and then. The notice fades.
game_money_step :: proc(game: ^Game, dt: f32) {
	game.notice_timer = max(game.notice_timer - dt, 0)
	if economy.tick(&game.econ, dt) {
		game_notice(game, "the contract ran out")
		money_save(game)
	} else if game.econ.contract.state == .Accepted && game.frame % MONEY_SAVE_EVERY == 0 {
		money_save(game)
	}
}
