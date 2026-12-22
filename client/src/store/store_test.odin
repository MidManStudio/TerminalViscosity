// ============================================================================
// NOTICE: Full documentation, design decisions, and fix history for this file
// live in docs/client.md, section "store_test.odin"
// ============================================================================

package store

import "../savedata"
import "base:runtime"
import "core:os"
import "core:strings"
import "core:testing"

// Files held in memory, standing in for the device's storage.
Memory_Files :: struct {
	names: [8]string,
	texts: [8]string,
	count: int,
}

memory_read :: proc(data: rawptr, name: string, allocator: runtime.Allocator) -> (text: string, ok: bool) {
	files := cast(^Memory_Files)data
	for i in 0 ..< files.count {
		if files.names[i] == name {
			return strings.clone(files.texts[i], allocator), true
		}
	}
	return "", false
}

memory_write :: proc(data: rawptr, name: string, text: string) -> bool {
	files := cast(^Memory_Files)data
	for i in 0 ..< files.count {
		if files.names[i] == name {
			delete(files.texts[i])
			files.texts[i] = strings.clone(text)
			return true
		}
	}
	if files.count == len(files.names) {
		return false
	}
	files.names[files.count] = strings.clone(name)
	files.texts[files.count] = strings.clone(text)
	files.count += 1
	return true
}

memory_io :: proc(files: ^Memory_Files) -> File_IO {
	return {data = files, read = memory_read, write = memory_write}
}

memory_free :: proc(files: ^Memory_Files) {
	for i in 0 ..< files.count {
		delete(files.names[i])
		delete(files.texts[i])
	}
}

memory_text :: proc(files: ^Memory_Files, name: string) -> string {
	for i in 0 ..< files.count {
		if files.names[i] == name {
			return files.texts[i]
		}
	}
	return ""
}

// The libraries under test come from the environment, so these tests skip
// themselves on a machine that has not built or downloaded them.
library_from_env :: proc(variable: string) -> (path: string, found: bool) {
	return os.lookup_env(variable, context.allocator)
}

@(test)
a_missing_library_is_a_message_and_not_a_crash :: proc(t: ^testing.T) {
	files: Memory_Files
	defer memory_free(&files)
	s: Store
	run_check(&s, memory_io(&files), "/no/such/place/libmdix_ffi.so")
	testing.expect_value(t, s.check.status, Status.Failed)
	testing.expect(t, strings.contains(check_text(&s.check), "mdix not loaded"))
	testing.expect(t, strings.contains(check_text(&s.check), "libmdix_ffi.so"))
	// A failure the code handled is not a crash, so the next launch tries again.
	testing.expect_value(t, memory_text(&files, STEP_FILE), "retry")
}

@(test)
a_launch_that_stopped_inside_the_library_skips_it_once :: proc(t: ^testing.T) {
	files: Memory_Files
	defer memory_free(&files)
	memory_write(&files, STEP_FILE, "parse")
	s: Store
	run_check(&s, memory_io(&files), "/no/such/place/libmdix_ffi.so")
	testing.expect_value(t, s.check.status, Status.Skipped)
	testing.expect(t, strings.contains(check_text(&s.check), "'parse'"))
	testing.expect(t, !s.mdix.loaded)
	// The next launch goes ahead, here as far as the missing library.
	testing.expect_value(t, memory_text(&files, STEP_FILE), "retry")
	run_check(&s, memory_io(&files), "/no/such/place/libmdix_ffi.so")
	testing.expect_value(t, s.check.status, Status.Failed)
}

@(test)
a_finished_or_handled_launch_is_not_treated_as_a_crash :: proc(t: ^testing.T) {
	for step in ([]string{"done", "retry", ""}) {
		files: Memory_Files
		defer memory_free(&files)
		memory_write(&files, STEP_FILE, step)
		s: Store
		run_check(&s, memory_io(&files), "/no/such/place/libmdix_ffi.so")
		testing.expectf(t, s.check.status == .Failed, "step '%v' was treated as a crash", step)
	}
}

@(test)
the_check_passes_and_counts_launches_with_the_stand_in_library :: proc(t: ^testing.T) {
	path, found := library_from_env("TV_MDIX_FAKE_LIB")
	if !found {
		testing.expect(t, true, "TV_MDIX_FAKE_LIB is not set, skipped")
		return
	}
	defer delete(path)
	files: Memory_Files
	defer memory_free(&files)
	for launch in 1 ..= 3 {
		s: Store
		run_check(&s, memory_io(&files), path)
		testing.expectf(t, s.check.status == .Ok, "launch %v: %v", launch, check_text(&s.check))
		testing.expect_value(t, s.check.launches, launch)
	}
	testing.expect_value(t, memory_text(&files, STEP_FILE), "done")
	testing.expect(t, strings.contains(memory_text(&files, PROFILE_FILE), "launches"))
}

@(test)
an_unreadable_profile_starts_over :: proc(t: ^testing.T) {
	path, found := library_from_env("TV_MDIX_FAKE_LIB")
	if !found {
		testing.expect(t, true, "TV_MDIX_FAKE_LIB is not set, skipped")
		return
	}
	defer delete(path)
	files: Memory_Files
	defer memory_free(&files)
	memory_write(&files, PROFILE_FILE, "this is (( not a profile")
	s: Store
	run_check(&s, memory_io(&files), path)
	testing.expectf(t, s.check.status == .Ok, "%v", check_text(&s.check))
	testing.expect_value(t, s.check.launches, 1)
	testing.expect(t, strings.contains(check_text(&s.check), "started over"))
}

@(test)
the_real_library_passes_the_same_check :: proc(t: ^testing.T) {
	path, found := library_from_env("TV_MDIX_LIB")
	if !found {
		testing.expect(t, true, "TV_MDIX_LIB is not set, skipped")
		return
	}
	defer delete(path)
	files: Memory_Files
	defer memory_free(&files)
	for launch in 1 ..= 2 {
		s: Store
		run_check(&s, memory_io(&files), path)
		testing.expectf(t, s.check.status == .Ok, "launch %v: %v", launch, check_text(&s.check))
		testing.expect_value(t, s.check.launches, launch)
	}
}

// The real library, or nothing: the tests of the saves need a library that writes and reads documents as the game's does.
real_library :: proc(m: ^Mdix) -> bool {
	path, found := library_from_env("TV_MDIX_LIB")
	if !found {
		return false
	}
	defer delete(path)
	return mdix_open(m, path)
}

@(test)
fields_written_with_the_real_library_are_read_back_by_name :: proc(t: ^testing.T) {
	m: Mdix
	if !real_library(&m) {
		testing.expect(t, true, "TV_MDIX_LIB is not set, skipped")
		return
	}
	f: savedata.Fields
	defer savedata.fields_destroy(&f)
	savedata.fields_put_int(&f, "balance", -35)
	savedata.fields_put_int(&f, "most", 2_000_000_000)
	savedata.fields_put_int(&f, "least", -2_000_000_000)
	savedata.fields_put_int(&f, "zero", 0)
	savedata.fields_put_text(&f, "mix", "1:100:80,2:50:90")
	savedata.fields_put_text(&f, "blank", "")
	big := strings.repeat("0123456789abcdef", 8192) // 131072 characters, as a drawing is
	defer delete(big)
	savedata.fields_put_text(&f, "art", big)
	for i in 0 ..< 300 {
		buf: [32]u8
		savedata.fields_put_int(&f, savedata.name_of(buf[:], "slot", i, "kind"), i * 7 - 100)
	}
	text, ok := write_fields(&m, &f)
	testing.expect(t, ok, "written and read back")
	defer delete(text)
	testing.expect(t, strings.contains(text, "@DATA"), "it is a DixScript document")

	ds, opened := open_source(&m, text)
	testing.expect(t, opened, "opened")
	defer close_source(&ds)
	source := db_source(&ds)
	n, nok := savedata.source_int(source, "balance")
	testing.expect(t, nok && n == -35, "negative")
	n, nok = savedata.source_int(source, "most")
	testing.expect(t, nok && n == 2_000_000_000, "the most")
	n, nok = savedata.source_int(source, "least")
	testing.expect(t, nok && n == -2_000_000_000, "the least")
	n, nok = savedata.source_int(source, "slot299_kind")
	testing.expect(t, nok && n == 299 * 7 - 100, "the last of 300")
	got, tok := savedata.source_text(source, "art")
	defer delete(got)
	testing.expect(t, tok && got == big, "a drawing comes back whole")
	_, found := savedata.source_int(source, "slot300_kind")
	testing.expect(t, !found, "a name that was not written is not there")
	mix, mok := savedata.source_text(source, "mix")
	defer delete(mix)
	testing.expect(t, mok && mix == "1:100:80,2:50:90", "colons and commas")
}

@(test)
fields_that_the_database_cannot_keep_are_refused_and_never_written_wrong :: proc(t: ^testing.T) {
	m: Mdix
	if !real_library(&m) {
		testing.expect(t, true, "TV_MDIX_LIB is not set, skipped")
		return
	}
	refused :: proc(t: ^testing.T, m: ^Mdix, put: proc(f: ^savedata.Fields), what: string) {
		f: savedata.Fields
		defer savedata.fields_destroy(&f)
		put(&f)
		text, ok := write_fields(m, &f)
		testing.expectf(t, !ok, "%v was written", what)
		delete(text)
	}
	refused(t, &m, proc(f: ^savedata.Fields) {}, "nothing")
	refused(t, &m, proc(f: ^savedata.Fields) {savedata.fields_put_int(f, "a.b", 1)}, "a dotted name")
	refused(t, &m, proc(f: ^savedata.Fields) {savedata.fields_put_int(f, "3d", 1)}, "a name that starts with a digit")
	refused(t, &m, proc(f: ^savedata.Fields) {savedata.fields_put_int(f, "big", 2_000_000_001)}, "a number past the limit")
	refused(t, &m, proc(f: ^savedata.Fields) {savedata.fields_put_int(f, "small", -2_000_000_001)}, "a number past the limit")
	// The pinned library cannot read back a quote, a backslash or a newline in a text, so a text with one is refused here and
	// the save is written as the text file of before. The saves have none of them: their texts are names, ingredients
	// and hexadecimal.
	refused(t, &m, proc(f: ^savedata.Fields) {savedata.fields_put_text(f, "odd", "say \"hi\"")}, "a quote")
	refused(t, &m, proc(f: ^savedata.Fields) {savedata.fields_put_text(f, "odd", "a\\b")}, "a backslash")
	refused(t, &m, proc(f: ^savedata.Fields) {savedata.fields_put_text(f, "odd", "one\ntwo")}, "a newline")
	// A text with a tab, an accent, or punctuation that a document uses is kept, and comes back as it was.
	g: savedata.Fields
	defer savedata.fields_destroy(&g)
	savedata.fields_put_int(&g, "first", 1)
	savedata.fields_put_text(&g, "odd", "caf\u00e9 {a} [b] (c) a = b, c; # // tab\there")
	text, ok := write_fields(&m, &g)
	defer delete(text)
	testing.expect(t, ok, "kept")
	ds, opened := open_source(&m, text)
	defer close_source(&ds)
	got, found := savedata.source_text(db_source(&ds), "odd")
	defer delete(got)
	testing.expect(t, opened && found && got == "caf\u00e9 {a} [b] (c) a = b, c; # // tab\there", "what was written is what comes back")
}

@(test)
a_text_that_is_not_a_document_reads_as_a_source_with_nothing_in_it :: proc(t: ^testing.T) {
	m: Mdix
	if !real_library(&m) {
		testing.expect(t, true, "TV_MDIX_LIB is not set, skipped")
		return
	}
	for junk in ([]string{"this is not mdix", "", "balance=5\nserial=2\n", "@DATA(("}) {
		ds, opened := open_source(&m, junk)
		if opened {
			_, found := savedata.source_int(db_source(&ds), "balance")
			testing.expectf(t, !found, "found something in %q", junk)
			close_source(&ds)
		}
	}
}
