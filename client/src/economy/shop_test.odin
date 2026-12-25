// ============================================================================
// NOTICE: Full documentation, design decisions, and fix history for this file
// live in docs/client.md, section "shop_test.odin"
// ============================================================================

package economy

import "../savedata"
import "core:strings"
import "core:testing"

@(test)
a_medikit_is_bought_with_money_and_used_up :: proc(t: ^testing.T) {
	e: Economy
	economy_init(&e)
	testing.expect_value(t, e.medikits, START_MEDIKITS)
	testing.expect_value(t, shop_buy(&e, .Medikit), Shop_Problem.None)
	testing.expect_value(t, e.medikits, START_MEDIKITS + 1)
	testing.expect_value(t, e.balance, START_BALANCE - MEDIKIT_PRICE)
	testing.expect(t, use_medikit(&e) && use_medikit(&e))
	testing.expect(t, !use_medikit(&e), "none left")
	testing.expect_value(t, e.medikits, 0)
}

@(test)
the_shop_refuses_without_the_money_or_the_room_and_changes_nothing :: proc(t: ^testing.T) {
	e: Economy
	economy_init(&e)
	e.balance = MEDIKIT_PRICE - 1
	testing.expect_value(t, shop_buy(&e, .Medikit), Shop_Problem.No_Money)
	testing.expect(t, e.balance == MEDIKIT_PRICE - 1 && e.medikits == START_MEDIKITS)
	e.balance = MEDIKIT_PRICE
	testing.expect_value(t, shop_buy(&e, .Medikit), Shop_Problem.None)
	testing.expect_value(t, e.balance, 0)
	e.balance, e.medikits = 1000, MEDIKIT_MAX
	testing.expect_value(t, shop_buy(&e, .Medikit), Shop_Problem.Full)
	testing.expect(t, e.balance == 1000 && e.medikits == MEDIKIT_MAX)
	testing.expect_value(t, shop_owned(&e, .Medikit), MEDIKIT_MAX)
}

@(test)
the_medikits_are_saved_and_a_save_of_before_has_the_first :: proc(t: ^testing.T) {
	e: Economy
	economy_init(&e)
	e.medikits = 4
	text := serialize(&e)
	defer delete(text)
	testing.expect(t, strings.contains(text, "medikits=4\n"))
	read, _ := deserialize(text)
	testing.expect_value(t, read.medikits, 4)
	old, _ := deserialize("balance=75\n")
	testing.expect_value(t, old.medikits, START_MEDIKITS)
	for bad in ([]string{"medikits=-1\n", "medikits=6\n", "medikits=x\n"}) {
		got, _ := deserialize(bad)
		testing.expect_value(t, got.medikits, START_MEDIKITS)
	}
	f: savedata.Fields
	defer savedata.fields_destroy(&f)
	to_fields(&e, &f)
	source := savedata.fields_source(&f)
	from, found := from_source(source)
	testing.expect(t, found && from.medikits == 4)
}
