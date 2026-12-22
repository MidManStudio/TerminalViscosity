// ============================================================================
// NOTICE: Full documentation, design decisions, and fix history for this file
// live in docs/client.md, section "savefile.odin"
// ============================================================================

package store

import "../savedata"
import "base:runtime"
import "core:strings"

// A document that the library has read, as a place that a save can be read from. It is made by `open_source` and let
// go with `close_source`.
Db_Source :: struct {
	m:  ^Mdix,
	db: rawptr,
}

// Has the library read the text. False if the library refused it. A text that is not a document at all gives a source
// with nothing in it, which is how the library answers, so a save that is damaged reads as a save that has nothing.
open_source :: proc(m: ^Mdix, text: string) -> (ds: Db_Source, ok: bool) {
	source := strings.clone_to_cstring(text)
	defer delete(source)
	db := m.load_str(source)
	if db == nil {
		return {}, false
	}
	return {m, db}, true
}

close_source :: proc(ds: ^Db_Source) {
	if ds.db != nil {
		ds.m.free_db(ds.db)
		ds.db = nil
	}
}

// The document as a place to read from by name.
db_source :: proc(ds: ^Db_Source) -> savedata.Source {
	return {data = ds, int_of = db_int_of, text_of = db_text_of}
}

db_int_of :: proc(data: rawptr, name: string) -> (int, bool) {
	ds := cast(^Db_Source)data
	path := strings.clone_to_cstring(name)
	defer delete(path)
	return db_get_int(ds.m, ds.db, path)
}

db_text_of :: proc(data: rawptr, name: string, allocator: runtime.Allocator) -> (string, bool) {
	ds := cast(^Db_Source)data
	path := strings.clone_to_cstring(name)
	defer delete(path)
	return db_get_string(ds.m, ds.db, path, allocator)
}

// Turns the fields into the text of a DixScript document with the library's builder, and then reads the text back with
// the library and checks that every field comes back as it was. False, with no text, if a name or a whole number is not
// one that the database keeps, if the library refuses, or if anything came back different, so a save that the library
// would not read back is never the one that replaces the old one. The caller deletes the text.
write_fields :: proc(m: ^Mdix, f: ^savedata.Fields) -> (text: string, ok: bool) {
	if len(f.list) == 0 {
		return
	}
	for field in f.list {
		if !savedata.name_ok(field.name) {
			return
		}
		if !field.is_text && (field.number > savedata.VALUE_LIMIT || field.number < -savedata.VALUE_LIMIT) {
			return
		}
	}
	builder := m.builder_new()
	if builder == nil {
		return
	}
	defer m.builder_free(builder)
	for field in f.list {
		name := strings.clone_to_cstring(field.name)
		defer delete(name)
		if field.is_text {
			value := strings.clone_to_cstring(field.text)
			defer delete(value)
			if !m.builder_set_string(builder, name, value) {
				return
			}
		} else if !m.builder_set_int(builder, name, i32(field.number)) {
			return
		}
	}
	written := m.builder_to_string(builder)
	if written == nil {
		return
	}
	text = strings.clone(string(written))
	m.free_string(written)

	ds, opened := open_source(m, text)
	if !opened {
		delete(text)
		return "", false
	}
	defer close_source(&ds)
	source := db_source(&ds)
	for field in f.list {
		same := false
		if field.is_text {
			got, found := savedata.source_text(source, field.name)
			same = found && got == field.text
			delete(got)
		} else {
			got, found := savedata.source_int(source, field.name)
			same = found && got == field.number
		}
		if !same {
			delete(text)
			return "", false
		}
	}
	return text, true
}
