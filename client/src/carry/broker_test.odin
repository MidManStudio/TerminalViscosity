// ============================================================================
// NOTICE: Full documentation, design decisions, and fix history for this file
// live in docs/client.md, section "broker_test.odin"
// ============================================================================

package carry

import "../chemistry"
import "../economy"
import "core:testing"

// The view of a player at `eye` looking at `target`.
view_at :: proc(eye, target: Vec3) -> View {
	dir := target - eye
	dir = dir / sqrt_f32(dot(dir, dir))
	right := cross(dir, Vec3{0, 1, 0})
	right = right / sqrt_f32(dot(right, right))
	back := -dir
	return {eye = eye, right = right, up = cross(back, right), back = back}
}

// A bench with a vessel in the hands that holds `ml` of `id` at `purity`, made by a reaction or poured from a bottle.
holding :: proc(id: chemistry.Id, ml, purity: f32, made: bool) -> Props {
	props: Props
	props_init(&props)
	pr: Prop
	pr.kind = .Bottle
	pr.mix.items[0] = {id, ml, purity, made}
	pr.mix.count = 1
	give_held(&props, pr)
	return props
}

fresh_economy :: proc() -> economy.Economy {
	e: economy.Economy
	economy.economy_init(&e)
	return e
}

@(test)
the_crosshair_is_on_the_counter_or_the_board_only_within_reach :: proc(t: ^testing.T) {
	// Standing in front of the counter, looking down at the middle of its top.
	at_counter := view_at({2.3, 1.6, -1.4}, {2.3, 1.1, -3.15})
	testing.expect_value(t, broker_aim(at_counter), Broker_Spot.Counter)
	// Standing under the board, looking at its middle.
	at_board := view_at({-2.5, 1.6, -2.2}, {-2.5, 1.7, -3.94})
	testing.expect_value(t, broker_aim(at_board), Broker_Spot.Board)
	// The same looks from too far: the counter at 3 m and the board at 3 m.
	testing.expect_value(t, broker_aim(view_at({2.3, 1.6, 0}, {2.3, 1.1, -3.15})), Broker_Spot.None)
	testing.expect_value(t, broker_aim(view_at({-2.5, 1.6, -0.9}, {-2.5, 1.7, -3.94})), Broker_Spot.None)
	// Looking at the floor, or the wall between them, or away.
	testing.expect_value(t, broker_aim(view_at({2.3, 1.6, -1.4}, {2.3, 0, -1.0})), Broker_Spot.None)
	testing.expect_value(t, broker_aim(view_at({-0.5, 1.6, -2.2}, {-0.5, 1.7, -4.0})), Broker_Spot.None)
	testing.expect_value(t, broker_aim(view_at({2.3, 1.6, -1.4}, {2.3, 1.6, 4})), Broker_Spot.None)
	// Just inside reach (1.9 m) and just outside (2.1 m) of the board.
	testing.expect_value(t, broker_aim(view_at({-2.5, 1.7, -3.94 + 1.9}, {-2.5, 1.7, -3.94})), Broker_Spot.Board)
	testing.expect_value(t, broker_aim(view_at({-2.5, 1.7, -3.94 + 2.1}, {-2.5, 1.7, -3.94})), Broker_Spot.None)
}

@(test)
the_board_offers_the_contract_and_then_says_it_is_taken :: proc(t: ^testing.T) {
	e := fresh_economy()
	props: Props
	props_init(&props)
	testing.expect_value(t, broker_plan(&e, &props, .Board), Broker_Plan{.Accept, 24})
	testing.expect(t, broker_ready(broker_plan(&e, &props, .Board)), "lit")
	economy.accept(&e)
	testing.expect_value(t, broker_plan(&e, &props, .Board), Broker_Plan{.Taken, 0})
	testing.expect(t, !broker_ready(broker_plan(&e, &props, .Board)), "dim once taken")
	testing.expect_value(t, broker_plan(&e, &props, .None), Broker_Plan{})
	testing.expect(t, !broker_ready({}), "dim for nothing")
}

@(test)
the_counter_says_what_a_vessel_would_fetch_before_it_is_handed_over :: proc(t: ^testing.T) {
	e := fresh_economy()
	empty: Props
	props_init(&empty)
	testing.expect_value(t, broker_plan(&e, &empty, .Counter), Broker_Plan{.Empty, 0})
	testing.expect(t, !broker_ready({.Empty, 0}), "dim with empty hands")

	poured := holding(.Dilute_Sulfuric_Acid, 450, 0.5, false)
	testing.expect_value(t, broker_plan(&e, &poured, .Counter), Broker_Plan{.Worthless, 0})
	testing.expect(t, !broker_ready({.Worthless, 0}), "dim for what was poured")

	made := holding(.Dilute_Sulfuric_Acid, 450, 0.5, true)
	testing.expect_value(t, broker_plan(&e, &made, .Counter), Broker_Plan{.Sell, 18})
	testing.expect(t, broker_ready({.Sell, 18}), "lit for a sale")
	economy.accept(&e)
	testing.expect_value(t, broker_plan(&e, &made, .Counter), Broker_Plan{.Deliver, 24})
	testing.expect(t, broker_ready({.Deliver, 24}), "lit for the contract")
	testing.expect_value(t, made.items[0].mix.count, 1) // looking is not selling
}

@(test)
using_the_button_accepts_sells_and_delivers_and_does_nothing_when_dim :: proc(t: ^testing.T) {
	e := fresh_economy()
	props := holding(.Dilute_Sulfuric_Acid, 450, 0.5, true)
	// A sale at the counter: paid, emptied, still in the hands, and the board as it was.
	done := broker_use(&e, &props, .Counter)
	testing.expect_value(t, done, Broker_Plan{.Sell, 18})
	testing.expect_value(t, e.balance, i32(218))
	testing.expect_value(t, props.items[0].mix.count, 0)
	testing.expect_value(t, props.held, 0)
	testing.expect_value(t, e.contract.state, economy.Contract_State.Offered)
	// Nothing left to sell: the button is dim and nothing happens.
	testing.expect_value(t, broker_use(&e, &props, .Counter), Broker_Plan{})
	testing.expect_value(t, e.balance, i32(218))
	// The board takes the contract, once.
	testing.expect_value(t, broker_use(&e, &props, .Board), Broker_Plan{.Accept, 24})
	testing.expect_value(t, e.contract.state, economy.Contract_State.Accepted)
	testing.expect_value(t, broker_use(&e, &props, .Board), Broker_Plan{})
	testing.expect_value(t, e.contract.seconds_left, f32(600))
	// A vessel that is what it asks for pays the reward and brings the next contract.
	props.items[0].mix.items[0] = {.Dilute_Sulfuric_Acid, 400, 0.4, true}
	props.items[0].mix.count = 1
	testing.expect_value(t, broker_use(&e, &props, .Counter), Broker_Plan{.Deliver, 24})
	testing.expect_value(t, e.balance, i32(242))
	testing.expect_value(t, e.contract.state, economy.Contract_State.Offered)
	testing.expect_value(t, e.contract.compound, chemistry.Id.Ethyl_Acetate)
	// The crosshair on neither does nothing.
	testing.expect_value(t, broker_use(&e, &props, .None), Broker_Plan{})
}
