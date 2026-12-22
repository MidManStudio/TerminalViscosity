// ============================================================================
// NOTICE: Full documentation, design decisions, and fix history for this file
// live in docs/client.md, section "savedata.odin"
// ============================================================================

// Package savedata is what a save is made of before it is a file: a list of named whole numbers and texts, and a way to
// read the same from a place that holds them. It knows no file and no library, so what is saved and read back can be
// tested in memory, and package store turns it into a DixScript document and back.
package savedata

import "base:runtime"
import "core:fmt"
import "core:strings"

VALUE_LIMIT :: 2_000_000_000 // a whole number kept in a save is at most this, either way, which is what the database holds

// One named value: a text or a whole number.
Field :: struct {
	name:    string,
	text:    string,
	number:  int,
	is_text: bool,
}

// What a save writes, in the order it wrote it. The strings are copies that it owns.
Fields :: struct {
	list: [dynamic]Field,
}

fields_destroy :: proc(f: ^Fields) {
	for field in f.list {
		delete(field.name)
		delete(field.text)
	}
	delete(f.list)
	f^ = {}
}

fields_put_int :: proc(f: ^Fields, name: string, value: int) {
	append(&f.list, Field{name = strings.clone(name), number = value})
}

fields_put_text :: proc(f: ^Fields, name: string, text: string) {
	append(&f.list, Field{name = strings.clone(name), text = strings.clone(text), is_text = true})
}

// A name that the database can keep: letters, digits and underscores, and not starting with a digit.
name_ok :: proc(name: string) -> bool {
	if len(name) == 0 || (name[0] >= '0' && name[0] <= '9') {
		return false
	}
	for c in transmute([]u8)name {
		if !(c >= 'a' && c <= 'z' || c >= 'A' && c <= 'Z' || c >= '0' && c <= '9' || c == '_') {
			return false
		}
	}
	return true
}

// The name of the part of one of a list: `slot3_kind` for ("slot", 3, "kind"), or `slot_count` for ("slot", -1, "count").
// The name is made in `buf`, which must be big enough.
name_of :: proc(buf: []u8, prefix: string, index: int, part: string) -> string {
	if index < 0 {
		return fmt.bprintf(buf, "%v_%v", prefix, part)
	}
	return fmt.bprintf(buf, "%v%d_%v", prefix, index, part)
}

// Where a save is read from: the two questions it asks, by name. A name that is not there, or is the other kind of
// value, is not found.
Source :: struct {
	data:    rawptr,
	int_of:  proc(data: rawptr, name: string) -> (value: int, ok: bool),
	text_of: proc(data: rawptr, name: string, allocator: runtime.Allocator) -> (text: string, ok: bool),
}

source_int :: proc(s: Source, name: string) -> (int, bool) {
	return s.int_of(s.data, name)
}

// A text that the caller owns.
source_text :: proc(s: Source, name: string, allocator := context.allocator) -> (string, bool) {
	return s.text_of(s.data, name, allocator)
}

// A list of fields as a place to read from, for tests and for anything that is not in a file.
fields_source :: proc(f: ^Fields) -> Source {
	return {data = f, int_of = fields_int_of, text_of = fields_text_of}
}

fields_find :: proc(f: ^Fields, name: string) -> ^Field {
	for &field in f.list {
		if field.name == name {
			return &field
		}
	}
	return nil
}

fields_int_of :: proc(data: rawptr, name: string) -> (int, bool) {
	field := fields_find(cast(^Fields)data, name)
	if field == nil || field.is_text {
		return 0, false
	}
	return field.number, true
}

fields_text_of :: proc(data: rawptr, name: string, allocator: runtime.Allocator) -> (string, bool) {
	field := fields_find(cast(^Fields)data, name)
	if field == nil || !field.is_text {
		return "", false
	}
	return strings.clone(field.text, allocator), true
}
