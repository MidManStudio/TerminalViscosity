// ============================================================================
// NOTICE: Full documentation, design decisions, and fix history for this file
// live in docs/client.md, section "saves.odin"
// ============================================================================

package main

import "core:fmt"
import "savedata"
import "store"

// The DixScript library that the saves go through, once the game has loaded it. Until then, and when it did not load,
// the saves are the text files that there were before.
saves_library: ^store.Mdix

saves_ready :: proc() -> bool {
	return saves_library != nil && saves_library.loaded
}

// Reads the save at `file` with the library, as a place to read from. False if the library is not there or the file is
// not, and the caller reads the file of before. Every call is closed with `saves_close`. The step file says the library
// is in use, so that if it takes the game down, the next launch knows where and does without it once.
saves_open :: proc(file: string) -> (ds: store.Db_Source, ok: bool) {
	if !saves_ready() {
		return
	}
	io := raylib_files()
	text, found := io.read(io.data, file, context.allocator)
	if !found {
		return
	}
	defer delete(text)
	store.crumb(io, "saves")
	ds, ok = store.open_source(saves_library, text)
	if !ok {
		store.crumb(io, "done")
	}
	return
}

saves_close :: proc(ds: ^store.Db_Source) {
	store.close_source(ds)
	store.crumb(raylib_files(), "done")
}

// Writes the fields as a DixScript document at `file`, once the library has read the document back and found every field as
// it was. False if the library is not there, the fields are not ones it keeps, or the file could not be written, and the
// caller writes the file of before.
saves_write :: proc(file: string, f: ^savedata.Fields) -> bool {
	if !saves_ready() {
		return false
	}
	io := raylib_files()
	store.crumb(io, "saves")
	text, ok := store.write_fields(saves_library, f)
	store.crumb(io, "done")
	if !ok {
		fmt.eprintfln("saves: %v could not be made into a document, so the text file is written", file)
		return false
	}
	defer delete(text)
	if !io.write(io.data, file, text) {
		fmt.eprintfln("saves: could not write %v", file)
		return false
	}
	return true
}
