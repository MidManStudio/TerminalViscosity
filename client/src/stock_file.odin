// ============================================================================
// NOTICE: Full documentation, design decisions, and fix history for this file
// live in docs/client.md, section "stock_file.odin"
// ============================================================================

package main

import "carry"
import "core:fmt"
import "inventory"
import "lab"
import "savedata"
import "store"

STOCK_FILE :: "tv_stock.mdix"
STOCK_TEXT_FILE :: "tv_stock.txt" // the file of before, which is read when there is no document and written when the library is not there

// Reads what the bag and the wall held last time, and where the stations stood. A missing file is the first run and is
// not a problem, and a file that is damaged gives back what could be read, with the rest as the lab starts. It cannot
// stop the game. A file from before stations could stand anywhere has the bench they were on, and they are put at the
// places of its spots. A station in the file that cannot stand where it says goes into the bag if there is room, so that
// it is not lost.
stock_load :: proc(s: ^carry.Stock, placed: ^lab.Placed) {
	names := [3]string{"bag", "wall", "hotbar"}
	containers := [3]^inventory.Container{&s.bag, &s.wall, &s.hotbar}
	if ds, opened := saves_open(STOCK_FILE); opened {
		defer saves_close(&ds)
		source := store.db_source(&ds)
		if _, has_stock := savedata.source_int(source, "stock_containers"); has_stock {
			n := inventory.from_source(source, names[:], containers[:])
			read, has_set, set_aside, set_aside_count := lab.placed_from_source(source)
			stock_finish(s, placed, n, STOCK_FILE, read, has_set, set_aside[:set_aside_count], "")
			return
		}
	}
	io := raylib_files()
	text, found := io.read(io.data, STOCK_TEXT_FILE, context.allocator)
	if !found {
		return
	}
	defer delete(text)
	n := inventory.deserialize(text, names[:], containers[:])
	read, has_set, set_aside, set_aside_count := lab.placed_deserialize(text)
	stock_finish(s, placed, n, STOCK_TEXT_FILE, read, has_set, set_aside[:set_aside_count], text)
}

// What follows reading the stacks and the stations of a file, in either kind: the stations are where it put them, with
// the ones that could not stand going into the bag, a file from before stations could stand anywhere has the bench they
// were on (`bench`, the text of the file, which is only the text file of before), and the stations that the file did not
// have are put back at their places.
stock_finish :: proc(
	s: ^carry.Stock,
	placed: ^lab.Placed,
	stacks: int,
	file: string,
	read: lab.Placed,
	has_set: bool,
	set_aside: []lab.Placement,
	bench: string,
) {
	if has_set {
		placed^ = read
		for pl in set_aside {
			inventory.add(&s.bag, carry.station_item(pl.kind), 1)
		}
	} else if bench != "" {
		placed^, _ = carry.placed_from_bench_file(bench)
	}
	if brought := carry.stock_restock(s, placed); brought > 0 {
		fmt.eprintfln("stock: %d stations that the file did not have are back at their places", brought)
	}
	fmt.eprintfln("stock: %d stacks and %d stations read from %v", stacks, placed.count, file)
}

// Writes the bag and the wall and where the stations stand, so they are as they were next time. It is called when
// something is moved and when the lab is left, and a failure to write is a line of text and nothing more.
stock_save :: proc(s: ^carry.Stock, placed: ^lab.Placed) {
	names := [3]string{"bag", "wall", "hotbar"}
	containers := [3]^inventory.Container{&s.bag, &s.wall, &s.hotbar}
	f: savedata.Fields
	defer savedata.fields_destroy(&f)
	inventory.to_fields(names[:], containers[:], &f)
	lab.placed_to_fields(placed, &f)
	if saves_write(STOCK_FILE, &f) {
		return
	}
	stacks := inventory.serialize(names[:], containers[:])
	defer delete(stacks)
	stations := lab.placed_serialize(placed)
	defer delete(stations)
	text := fmt.aprintf("%v%v", stacks, stations)
	defer delete(text)
	io := raylib_files()
	if !io.write(io.data, STOCK_TEXT_FILE, text) {
		fmt.eprintfln("stock: could not write %v", STOCK_TEXT_FILE)
	}
}
