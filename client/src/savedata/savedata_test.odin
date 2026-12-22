// ============================================================================
// NOTICE: Full documentation, design decisions, and fix history for this file
// live in docs/client.md, section "savedata_test.odin"
// ============================================================================

package savedata

import "core:testing"

@(test)
what_is_put_in_fields_is_read_back_by_name_and_kind :: proc(t: ^testing.T) {
	f: Fields
	defer fields_destroy(&f)
	fields_put_int(&f, "balance", -35)
	fields_put_text(&f, "note", "dilute acid")
	fields_put_int(&f, "empty_count", 0)
	fields_put_text(&f, "blank", "")
	src := fields_source(&f)
	n, ok := source_int(src, "balance")
	testing.expect(t, ok && n == -35, "a negative whole number")
	n, ok = source_int(src, "empty_count")
	testing.expect(t, ok && n == 0, "zero is a value")
	text, tok := source_text(src, "note")
	defer delete(text)
	testing.expect(t, tok && text == "dilute acid", "a text")
	blank, bok := source_text(src, "blank")
	defer delete(blank)
	testing.expect(t, bok && blank == "", "an empty text is a text")
	// The other kind of value is not found, and neither is a name that is not there.
	_, ok = source_int(src, "note")
	testing.expect(t, !ok, "a text is not a number")
	_, tok = source_text(src, "balance")
	testing.expect(t, !tok, "a number is not a text")
	_, ok = source_int(src, "nothing")
	testing.expect(t, !ok, "no such name")
	testing.expect_value(t, len(f.list), 4)
}

@(test)
a_text_read_is_a_copy_that_the_caller_owns :: proc(t: ^testing.T) {
	f: Fields
	fields_put_text(&f, "note", "abc")
	src := fields_source(&f)
	text, _ := source_text(src, "note")
	was := raw_data(f.list[0].text)
	testing.expect(t, raw_data(text) != was, "a copy, and not the text of the field")
	fields_destroy(&f)
	testing.expect_value(t, text, "abc") // still there after the fields are gone
	delete(text)
}

@(test)
names_are_letters_digits_and_underscores_and_do_not_start_with_a_digit :: proc(t: ^testing.T) {
	for good in ([]string{"a", "balance", "slot3_kind", "_x", "A_1", "c0_s12_count", "az", "AZ", "zz", "ZZ", "a09"}) {
		testing.expectf(t, name_ok(good), "%v", good)
	}
	for bad in ([]string{"", "3d", "0a", "9", "a b", "a.b", "a-b", "a[0]", "a\"", "né"}) {
		testing.expectf(t, !name_ok(bad), "%v", bad)
	}
}

@(test)
the_name_of_a_part_of_a_listed_thing_is_its_prefix_index_and_part :: proc(t: ^testing.T) {
	buf: [64]u8
	testing.expect_value(t, name_of(buf[:], "slot", 3, "kind"), "slot3_kind")
	testing.expect_value(t, name_of(buf[:], "slot", 0, "kind"), "slot0_kind")
	testing.expect_value(t, name_of(buf[:], "c2_s14", -1, "count"), "c2_s14_count")
	testing.expect_value(t, name_of(buf[:], "item", 12, "mix"), "item12_mix")
	testing.expect(t, name_ok(name_of(buf[:], "item", 12, "mix")), "and every name it makes is one the database keeps")
}
