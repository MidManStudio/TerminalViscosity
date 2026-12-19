// ============================================================================
// NOTICE: Full documentation, design decisions, and fix history for this file
// live in docs/client.md, section "broker.odin"
// ============================================================================

package carry

import "../economy"
import "../lab"

// What the crosshair can be on in the broker's room: the counter, where a vessel is handed over, and the board, where
// the contract is posted.
Broker_Spot :: enum u8 {
	None,
	Counter,
	Board,
}

// What the grab button would do at a spot, which the button says before it is pressed.
Broker_Action :: enum u8 {
	Nothing, // the crosshair is on neither
	Accept, // the board, with a contract not yet taken
	Taken, // the board, with the contract taken already: nothing to do but make it
	Sell, // the counter, with a vessel of made liquid, at the price of the day
	Deliver, // the counter, with a vessel that is what the accepted contract asks for
	Empty, // the counter, with nothing in the hands
	Worthless, // the counter, with a vessel that holds nothing the broker buys
}

// What would happen, and for how much: the reward of the contract for Accept, and what is paid for Sell and Deliver.
Broker_Plan :: struct {
	action: Broker_Action,
	value:  i32,
}

// The spot the crosshair is on, within reach of the hands. The counter and the board are not in one line from any place
// that a player can stand, since the counter is as high as the board is low and they are apart sideways, so at most one
// is hit.
broker_aim :: proc(v: View) -> Broker_Spot {
	dir := -v.back
	counter_lo, counter_hi := lab.broker_counter_box()
	board_lo, board_hi := lab.broker_board_box()
	if t, hit := ray_box(v.eye, dir, counter_lo, counter_hi); hit && t <= REACH {
		return .Counter
	}
	if t, hit := ray_box(v.eye, dir, board_lo, board_hi); hit && t <= REACH {
		return .Board
	}
	return .None
}

// What the grab button would do, without doing it.
broker_plan :: proc(e: ^economy.Economy, props: ^Props, spot: Broker_Spot) -> Broker_Plan {
	switch spot {
	case .None:
		return {}
	case .Board:
		if e.contract.state == .Accepted {
			return {.Taken, 0}
		}
		return {.Accept, e.contract.reward}
	case .Counter:
		if props.held == -1 {
			return {.Empty, 0}
		}
		a := economy.appraise(e, &props.items[props.held].mix)
		switch a.kind {
		case .Nothing:
			return {.Worthless, 0}
		case .Spot:
			return {.Sell, a.value}
		case .Contract:
			return {.Deliver, a.value}
		}
	}
	return {}
}

// Whether the button is lit: pressing it does something.
broker_ready :: proc(p: Broker_Plan) -> bool {
	return p.action == .Accept || p.action == .Sell || p.action == .Deliver
}

// Does what the grab button does, and gives back what was done: nothing at all if the button was not lit.
broker_use :: proc(e: ^economy.Economy, props: ^Props, spot: Broker_Spot) -> Broker_Plan {
	plan := broker_plan(e, props, spot)
	if !broker_ready(plan) {
		return {}
	}
	if plan.action == .Accept {
		economy.accept(e)
	} else {
		economy.sell(e, &props.items[props.held].mix)
	}
	return plan
}
