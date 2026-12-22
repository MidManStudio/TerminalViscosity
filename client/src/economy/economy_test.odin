// ============================================================================
// NOTICE: Full documentation, design decisions, and fix history for this file
// live in docs/client.md, section "economy_test.odin"
// ============================================================================

package economy

import "../chemistry"
import "../savedata"
import "core:testing"

near :: proc(a, b: f32, tolerance := f32(1e-4)) -> bool {
	return abs(a - b) <= tolerance
}

// A mixture of one made liquid, as a reaction leaves it.
made_of :: proc(id: chemistry.Id, ml, purity: f32) -> chemistry.Mixture {
	m: chemistry.Mixture
	m.items[0] = {id, ml, purity, true}
	m.count = 1
	return m
}

fresh :: proc() -> Economy {
	e: Economy
	economy_init(&e)
	return e
}

@(test)
a_new_player_has_two_hundred_and_the_first_contract_on_the_board :: proc(t: ^testing.T) {
	e := fresh()
	testing.expect_value(t, e.balance, i32(200))
	testing.expect_value(t, e.serial, u32(1))
	c := e.contract
	testing.expect_value(t, c.state, Contract_State.Offered)
	testing.expect_value(t, c.compound, chemistry.Id.Dilute_Sulfuric_Acid)
	testing.expect_value(t, c.ml, i32(400))
	testing.expect(t, near(c.min_purity, 0.4), "purity at least 0.4")
	testing.expect_value(t, c.reward, i32(24)) // 0.4 litre at 8 a litre, times 5, times 1.5
	testing.expect_value(t, c.seconds_left, f32(0))
}

@(test)
the_broker_takes_turns_between_two_requests_and_their_rewards_are_pinned :: proc(t: ^testing.T) {
	first, second := contract_for(0), contract_for(1)
	testing.expect_value(t, first.compound, chemistry.Id.Dilute_Sulfuric_Acid)
	testing.expect_value(t, first.reward, i32(24))
	testing.expect_value(t, second.compound, chemistry.Id.Ethyl_Acetate)
	testing.expect_value(t, second.ml, i32(250))
	testing.expect(t, near(second.min_purity, 0.5), "purity at least 0.5")
	testing.expect_value(t, second.reward, i32(47)) // 0.25 litre at 25 a litre, times 5, times 1.5, rounded
	testing.expect_value(t, contract_for(2), first)
	testing.expect_value(t, contract_for(3), second)
	testing.expect_value(t, contract_for(101), second)
}

@(test)
what_a_liquid_sells_for_is_the_page_price_by_the_band_of_its_purity :: proc(t: ^testing.T) {
	// A compound with no bands sells at its page price: dilute sulfuric acid is 8 a litre.
	testing.expect(t, near(price_of(.Dilute_Sulfuric_Acid, 0.5), 8), "no bands")
	// Ethanol has two bands, fermentation grade at a factor of 1 and absolute at 2.5, and the page says 9 a litre.
	testing.expect(t, near(price_of(.Ethanol, 0.5), 9), "fermentation grade")
	testing.expect(t, near(price_of(.Ethanol, 0.95), 22.5), "absolute")
	// Water is worth nothing at any purity.
	testing.expect_value(t, price_of(.Water, 0.2), f32(0))
	testing.expect_value(t, price_of(.Water, 0.99), f32(0))
	testing.expect_value(t, price_of(.None, 1), f32(0))
	testing.expect(t, near(value_of(.Dilute_Sulfuric_Acid, 450, 0.5), 18), "0.45 litre at 8 a litre, times 5")
	testing.expect(t, near(value_of(.Dilute_Sulfuric_Acid, 0, 0.5), 0), "none of it")
}

@(test)
a_contract_has_no_clock_until_it_is_accepted_and_runs_out_into_the_next_one :: proc(t: ^testing.T) {
	e := fresh()
	testing.expect(t, !tick(&e, 5000), "a contract that has not been accepted does not run out")
	testing.expect_value(t, e.contract.state, Contract_State.Offered)
	testing.expect_value(t, e.contract.seconds_left, f32(0))
	testing.expect(t, accept(&e), "taken")
	testing.expect_value(t, e.contract.state, Contract_State.Accepted)
	testing.expect_value(t, e.contract.seconds_left, f32(600))
	testing.expect(t, !accept(&e), "it cannot be taken twice")
	testing.expect_value(t, e.contract.seconds_left, f32(600))
	testing.expect(t, !tick(&e, 100), "the clock runs")
	testing.expect_value(t, e.contract.seconds_left, f32(500))
	testing.expect(t, !tick(&e, 499), "one second left")
	testing.expect(t, near(e.contract.seconds_left, 1), "one second left")
	testing.expect(t, tick(&e, 1), "and it ends at zero")
	testing.expect_value(t, e.contract.state, Contract_State.Offered)
	testing.expect_value(t, e.contract.compound, chemistry.Id.Ethyl_Acetate)
	testing.expect_value(t, e.serial, u32(2))
	testing.expect_value(t, e.balance, i32(200)) // an expired contract costs nothing yet
}

@(test)
what_is_owed_can_go_below_zero_and_each_knock_out_costs_fifty :: proc(t: ^testing.T) {
	e := fresh()
	bill_death(&e)
	testing.expect_value(t, e.balance, i32(150))
	testing.expect(t, !in_debt(&e), "not in debt")
	for _ in 0 ..< 3 {
		bill_death(&e)
	}
	testing.expect_value(t, e.balance, i32(0))
	testing.expect(t, !in_debt(&e), "nothing owed at zero")
	bill_death(&e)
	testing.expect_value(t, e.balance, i32(-50))
	testing.expect(t, in_debt(&e), "owing")
	pay(&e, 80)
	testing.expect_value(t, e.balance, i32(30))
	charge(&e, 31)
	testing.expect_value(t, e.balance, i32(-1))
	testing.expect(t, in_debt(&e), "one short is owing")
}

@(test)
only_made_liquids_are_bought_and_a_poured_one_is_worth_nothing :: proc(t: ^testing.T) {
	e := fresh()
	m := made_of(.Dilute_Sulfuric_Acid, 450, 0.5)
	testing.expect_value(t, appraise(&e, &m), Appraisal{.Spot, 18})
	m.items[0].made = false
	testing.expect_value(t, appraise(&e, &m), Appraisal{})
	empty: chemistry.Mixture
	testing.expect_value(t, appraise(&e, &empty), Appraisal{})
	water := made_of(.Water, 500, 0.99)
	testing.expect_value(t, appraise(&e, &water), Appraisal{}) // water is worth nothing
	// Two made liquids add up: 0.1 litre of absolute ethanol at 22.5 times 5, and the 18 of the acid.
	both := made_of(.Dilute_Sulfuric_Acid, 450, 0.5)
	both.items[1] = {.Ethanol, 100, 0.95, true}
	both.count = 2
	testing.expect_value(t, appraise(&e, &both), Appraisal{.Spot, 29}) // 18 and 11.25, rounded
	// A liquid worth less than half a unit rounds to nothing, and one worth half a unit or more rounds up.
	pinch := made_of(.Dilute_Sulfuric_Acid, 10, 0.5)
	testing.expect_value(t, appraise(&e, &pinch), Appraisal{}) // 0.4
	more := made_of(.Dilute_Sulfuric_Acid, 15, 0.5)
	testing.expect_value(t, appraise(&e, &more), Appraisal{.Spot, 1}) // 0.6
	nearly := made_of(.Dilute_Sulfuric_Acid, 470, 0.5)
	testing.expect_value(t, appraise(&e, &nearly), Appraisal{.Spot, 19}) // 18.8
}

@(test)
a_contract_is_paid_only_once_accepted_and_only_for_enough_at_the_purity :: proc(t: ^testing.T) {
	e := fresh()
	m := made_of(.Dilute_Sulfuric_Acid, 450, 0.5)
	testing.expect_value(t, appraise(&e, &m), Appraisal{.Spot, 18}) // on the board and not taken: the price of the day
	accept(&e)
	testing.expect_value(t, appraise(&e, &m), Appraisal{.Contract, 24})
	m.items[0].ml = 399.5
	testing.expect_value(t, appraise(&e, &m).kind, Sale_Kind.Contract) // half a millilitre short is rounding, exactly
	m.items[0].ml = 399.6
	testing.expect_value(t, appraise(&e, &m).kind, Sale_Kind.Contract)
	m.items[0].ml = 399.4
	testing.expect_value(t, appraise(&e, &m).kind, Sale_Kind.Spot)
	m.items[0].ml = 450
	m.items[0].purity = 0.396
	testing.expect_value(t, appraise(&e, &m).kind, Sale_Kind.Contract) // so is a hair of purity
	m.items[0].purity = 0.39
	testing.expect_value(t, appraise(&e, &m).kind, Sale_Kind.Spot)
	m.items[0].purity = 0.5
	m.items[0].made = false
	testing.expect_value(t, appraise(&e, &m).kind, Sale_Kind.Nothing) // poured from a bottle is not made
	other := made_of(.Ethyl_Acetate, 450, 0.9)
	testing.expect_value(t, appraise(&e, &other).kind, Sale_Kind.Spot) // the wrong compound is sold at the day's price
	// The wanted liquid can be the second in the vessel.
	both := made_of(.Ethyl_Acetate, 10, 0.9)
	both.items[1] = {.Dilute_Sulfuric_Acid, 400, 0.4, true}
	both.count = 2
	testing.expect_value(t, appraise(&e, &both).kind, Sale_Kind.Contract)
}

@(test)
selling_pays_empties_the_vessel_and_a_contract_brings_the_next_one :: proc(t: ^testing.T) {
	e := fresh()
	nothing := made_of(.Water, 500, 0.99)
	testing.expect_value(t, sell(&e, &nothing), Appraisal{})
	testing.expect_value(t, nothing.count, 1) // nothing was taken
	testing.expect_value(t, e.balance, i32(200))

	spot := made_of(.Dilute_Sulfuric_Acid, 450, 0.5)
	spot.heat_c = 60
	a := sell(&e, &spot)
	testing.expect_value(t, a, Appraisal{.Spot, 18})
	testing.expect_value(t, e.balance, i32(218))
	testing.expect_value(t, spot, chemistry.Mixture{})
	testing.expect_value(t, e.contract.compound, chemistry.Id.Dilute_Sulfuric_Acid) // the board is as it was
	testing.expect_value(t, e.serial, u32(1))

	accept(&e)
	wanted := made_of(.Dilute_Sulfuric_Acid, 450, 0.5)
	b := sell(&e, &wanted)
	testing.expect_value(t, b, Appraisal{.Contract, 24})
	testing.expect_value(t, e.balance, i32(242))
	testing.expect_value(t, wanted.count, 0)
	testing.expect_value(t, e.contract.state, Contract_State.Offered)
	testing.expect_value(t, e.contract.compound, chemistry.Id.Ethyl_Acetate)
	testing.expect_value(t, e.serial, u32(2))
}

@(test)
the_first_contract_can_be_made_from_the_bottles_of_the_lab :: proc(t: ^testing.T) {
	// Tap water and sulfuric acid in nine parts to one, the water first, makes dilute sulfuric acid.
	m: chemistry.Mixture
	chemistry.mix_add(&m, .Water, 360, 0.25, 20)
	chemistry.mix_add(&m, .Sulfuric_Acid, 40, 1, 20)
	done := chemistry.settle(&m, .Any)
	testing.expect(t, done.count >= 1, "it reacted")
	e := fresh()
	accept(&e)
	a := appraise(&e, &m)
	testing.expectf(t, a == Appraisal{.Contract, 24}, "got %v with %v ml at %v", a, m.items[0].ml, m.items[0].purity)
}

@(test)
the_second_contract_can_be_made_on_a_hot_bath_from_ethanol_acetic_acid_and_a_little_sulfuric_acid :: proc(t: ^testing.T) {
	m: chemistry.Mixture
	chemistry.mix_add(&m, .Ethanol, 250, 0.95, 80)
	chemistry.mix_add(&m, .Acetic_Acid, 250, 0.8, 80)
	chemistry.mix_add(&m, .Sulfuric_Acid, 10, 1, 80)
	done := chemistry.settle(&m, .Hot_Bath)
	testing.expect(t, done.count >= 1, "it reacted")
	e := fresh()
	offer_next(&e)
	accept(&e)
	testing.expect_value(t, e.contract.compound, chemistry.Id.Ethyl_Acetate)
	a := appraise(&e, &m)
	testing.expectf(t, a == Appraisal{.Contract, 47}, "got %v", a)
}

@(test)
the_money_is_written_and_read_back_as_it_was :: proc(t: ^testing.T) {
	e := fresh()
	e.balance = -35
	accept(&e)
	tick(&e, 123.456)
	text := serialize(&e)
	defer delete(text)
	read, found := deserialize(text)
	testing.expect(t, found, "found")
	testing.expect_value(t, read.balance, i32(-35))
	testing.expect_value(t, read.serial, e.serial)
	testing.expect_value(t, read.contract.state, Contract_State.Accepted)
	testing.expect_value(t, read.contract.compound, chemistry.Id.Dilute_Sulfuric_Acid)
	testing.expect_value(t, read.contract.ml, i32(400))
	testing.expect(t, near(read.contract.min_purity, 0.4), "purity")
	testing.expect_value(t, read.contract.reward, i32(24))
	testing.expect(t, near(read.contract.seconds_left, 476.544, 0.001), "the clock is where it was, to a thousandth")

	// A contract that was not taken has no clock to write.
	offered := fresh()
	offer_next(&offered)
	text2 := serialize(&offered)
	defer delete(text2)
	read2, _ := deserialize(text2)
	testing.expect_value(t, read2.contract, offered.contract)
	testing.expect_value(t, read2.serial, u32(2))
}

@(test)
a_missing_or_damaged_money_file_gives_a_new_player_and_never_stops_the_game :: proc(t: ^testing.T) {
	blank, found := deserialize("")
	testing.expect(t, !found, "nothing read")
	testing.expect_value(t, blank, fresh())
	junk, found2 := deserialize("nonsense\n=\nbalance\nbalance=abc\nserial=-4\nserial=0\ncontract=1,2\n")
	testing.expect(t, !found2, "none of it is a line")
	testing.expect_value(t, junk, fresh())
	// A line that is right is kept beside lines that are wrong.
	some, found3 := deserialize("balance=75\ncontract=1,2,3\nserial=x\n")
	testing.expect(t, found3, "the balance was read")
	testing.expect_value(t, some.balance, i32(75))
	testing.expect_value(t, some.contract, contract_for(0))
	testing.expect_value(t, some.serial, u32(1))
	// The contract on the board is the one before the serial when the contract line is bad.
	next, _ := deserialize("balance=1\nserial=4\n")
	testing.expect_value(t, next.contract, contract_for(3))
	testing.expect_value(t, next.serial, u32(4))
	// Every part of a contract line is checked.
	bad := [?]string {
		"contract=2,1,400,400,24,1000", // a state that does not exist
		"contract=1,0,400,400,24,1000", // no compound
		"contract=1,18,400,400,24,1000", // a compound past the last
		"contract=1,65537,400,400,24,1000", // one that would wrap round to water
		"contract=1,3,0,400,24,1000", // nothing asked for
		"contract=1,3,1001,400,24,1000", // more than a litre
		"contract=1,3,400,1001,24,1000", // a purity above one
		"contract=1,3,400,400,-1,1000", // a negative reward
		"contract=1,3,400,400,24,-1", // time that has gone backwards
		"contract=1,3,400,400,24,600001", // longer than a contract runs
		"contract=1,3,400,400,24,0", // accepted with no time left
		"contract=1,3,400,400,24,1000,5", // seven numbers
	}
	for line in bad {
		_, ok := deserialize(line)
		testing.expectf(t, !ok, "%v", line)
	}
	good, ok := deserialize("contract=1,3,400,400,24,1000\nserial=2")
	testing.expect(t, ok, "a good line")
	testing.expect_value(t, good.contract.seconds_left, f32(1))
	last, last_ok := deserialize("contract=0,17,400,400,24,0")
	testing.expect(t, last_ok, "the last compound is a compound")
	testing.expect_value(t, last.contract.compound, chemistry.Id.Persulfate)
	// A balance that cannot be believed is not.
	huge, _ := deserialize("balance=99999999999")
	testing.expect_value(t, huge.balance, START_BALANCE)
	edge, _ := deserialize("balance=-1000000000")
	testing.expect_value(t, edge.balance, i32(-1_000_000_000))
}

@(test)
the_money_is_put_in_fields_and_read_back_as_it_was :: proc(t: ^testing.T) {
	e := fresh()
	e.balance = -35
	accept(&e)
	tick(&e, 123.456)
	f: savedata.Fields
	defer savedata.fields_destroy(&f)
	to_fields(&e, &f)
	testing.expect_value(t, len(f.list), 8)
	read, found := from_source(savedata.fields_source(&f))
	testing.expect(t, found, "found")
	testing.expect_value(t, read.balance, i32(-35))
	testing.expect_value(t, read.serial, e.serial)
	testing.expect_value(t, read.contract.state, Contract_State.Accepted)
	testing.expect_value(t, read.contract.compound, chemistry.Id.Dilute_Sulfuric_Acid)
	testing.expect_value(t, read.contract.ml, i32(400))
	testing.expect(t, near(read.contract.min_purity, 0.4), "purity")
	testing.expect_value(t, read.contract.reward, i32(24))
	testing.expect(t, near(read.contract.seconds_left, 476.544, 0.001), "the clock is where it was, to a thousandth")
	// The numbers are those of the contract line of the text, in thousandths.
	left := savedata.fields_find(&f, "contract_left")
	testing.expect(t, left != nil && left.number == 476544, "seconds in thousandths")
	purity := savedata.fields_find(&f, "contract_purity")
	testing.expect(t, purity != nil && purity.number == 400, "purity in thousandths")
	// A contract that was not taken has no clock to write.
	offered := fresh()
	offer_next(&offered)
	g: savedata.Fields
	defer savedata.fields_destroy(&g)
	to_fields(&offered, &g)
	read2, _ := from_source(savedata.fields_source(&g))
	testing.expect_value(t, read2.contract, offered.contract)
	testing.expect_value(t, read2.serial, u32(2))
}

@(test)
a_save_with_nothing_or_damage_in_it_gives_a_new_player_and_never_stops_the_game :: proc(t: ^testing.T) {
	empty: savedata.Fields
	blank, found := from_source(savedata.fields_source(&empty))
	testing.expect(t, !found, "nothing read")
	testing.expect_value(t, blank, fresh())
	// Text where a number should be is not a number, and a number out of range is not believed.
	f: savedata.Fields
	defer savedata.fields_destroy(&f)
	savedata.fields_put_text(&f, "balance", "75")
	savedata.fields_put_int(&f, "serial", 0)
	junk, found2 := from_source(savedata.fields_source(&f))
	testing.expect(t, !found2, "none of it is believed")
	testing.expect_value(t, junk, fresh())
	// What is right is kept beside what is wrong, and the board is the contract before the serial when its part is bad.
	g: savedata.Fields
	defer savedata.fields_destroy(&g)
	savedata.fields_put_int(&g, "balance", 75)
	savedata.fields_put_int(&g, "serial", 4)
	savedata.fields_put_int(&g, "contract_state", 1)
	some, found3 := from_source(savedata.fields_source(&g))
	testing.expect(t, found3, "the balance was read")
	testing.expect_value(t, some.balance, i32(75))
	testing.expect_value(t, some.serial, u32(4))
	testing.expect_value(t, some.contract, contract_for(3))
	// A contract with a number missing is dropped, also when the missing one would have been allowed as nothing.
	m: savedata.Fields
	defer savedata.fields_destroy(&m)
	without := []struct {
		name:  string,
		value: int,
	}{{"contract_state", 0}, {"contract_compound", 3}, {"contract_ml", 400}, {"contract_purity", 400}, {"contract_left", 0}}
	for part in without {
		savedata.fields_put_int(&m, part.name, part.value)
	}
	missing, got := from_source(savedata.fields_source(&m))
	testing.expect(t, !got, "a contract without a reward is not one")
	testing.expect_value(t, missing.contract, contract_for(0))
	// Every number of a contract is checked, one wrong at a time.
	bad := [?][6]int {
		{2, 1, 400, 400, 24, 1000},
		{1, 0, 400, 400, 24, 1000},
		{1, 18, 400, 400, 24, 1000},
		{1, 65537, 400, 400, 24, 1000},
		{1, 3, 0, 400, 24, 1000},
		{1, 3, 1001, 400, 24, 1000},
		{1, 3, 400, 1001, 24, 1000},
		{1, 3, 400, 400, -1, 1000},
		{1, 3, 400, 400, 24, -1},
		{1, 3, 400, 400, 24, 600001},
		{1, 3, 400, 400, 24, 0},
	}
	names := [6]string{"contract_state", "contract_compound", "contract_ml", "contract_purity", "contract_reward", "contract_left"}
	for row in bad {
		h: savedata.Fields
		for name, i in names {
			savedata.fields_put_int(&h, name, row[i])
		}
		_, ok := from_source(savedata.fields_source(&h))
		testing.expectf(t, !ok, "%v", row)
		savedata.fields_destroy(&h)
	}
	last: savedata.Fields
	defer savedata.fields_destroy(&last)
	last_numbers := [6]int{0, 17, 400, 400, 24, 0}
	for name, i in names {
		savedata.fields_put_int(&last, name, last_numbers[i])
	}
	good, good_ok := from_source(savedata.fields_source(&last))
	testing.expect(t, good_ok, "the last compound is a compound")
	testing.expect_value(t, good.contract.compound, chemistry.Id.Persulfate)
	// A balance that cannot be believed is not.
	huge: savedata.Fields
	defer savedata.fields_destroy(&huge)
	savedata.fields_put_int(&huge, "balance", 1_000_000_001)
	h2, _ := from_source(savedata.fields_source(&huge))
	testing.expect_value(t, h2.balance, START_BALANCE)
	edge: savedata.Fields
	defer savedata.fields_destroy(&edge)
	savedata.fields_put_int(&edge, "balance", -1_000_000_000)
	e2, _ := from_source(savedata.fields_source(&edge))
	testing.expect_value(t, e2.balance, i32(-1_000_000_000))
}
