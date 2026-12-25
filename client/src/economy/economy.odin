// ============================================================================
// NOTICE: Full documentation, design decisions, and fix history for this file
// live in docs/client.md, section "economy.odin"
// ============================================================================

// Package economy is the player's money and what the broker does with it: the balance, which can go below zero when the
// player owes, the contract that the broker has on offer, and what a vessel is worth when it is handed over. It knows
// the compound pages and nothing else: no vessels, no scenes, no raylib. Every number here is a first guess.
package economy

import "../chemistry"
import "core:math"

START_BALANCE :: i32(200) // what the player begins with
DEATH_BILL :: i32(50) // what a knock-out in the lab costs
SELL_MARKUP :: f32(5) // what a made liquid sells for, as a multiple of the page's price per litre
CONTRACT_PREMIUM :: f32(1.5) // and what a contract pays over that
CONTRACT_SECONDS :: f32(600) // how long a contract runs once it is accepted, in seconds of play
REQUEST_KINDS :: 2 // how many different requests the broker has before it starts over
MATCH_ML :: f32(0.5) // a vessel that is this much short of the amount asked still counts, for rounding
MATCH_PURITY :: f32(0.005) // and one this much short of the purity asked

Contract_State :: enum u8 {
	Offered, // on the board, and not yet taken: no clock runs
	Accepted, // taken: the clock runs
}

// What a buyer asks for: an amount of one compound, made and not bought, at a purity at least so high.
Request :: struct {
	compound:   chemistry.Id,
	ml:         i32,
	min_purity: f32,
}

Contract :: struct {
	state:        Contract_State,
	compound:     chemistry.Id,
	ml:           i32,
	min_purity:   f32,
	reward:       i32,
	seconds_left: f32, // while it is accepted
}

Economy :: struct {
	balance:  i32, // what the player has, and below zero what they owe
	contract: Contract, // the one on the board, always one
	serial:   u32, // how many contracts have been offered, which picks the next
	medikits: i32, // what the first aid cabinet holds
}

// What kind of handover a vessel would be.
Sale_Kind :: enum u8 {
	Nothing, // nothing in it that the broker buys
	Spot, // the liquids that were made, at the price of the day
	Contract, // what the accepted contract asks for, at its reward
}

Appraisal :: struct {
	kind:  Sale_Kind,
	value: i32,
}

// The request that comes `serial`th, the same for every player, taking turns.
request_for :: proc(serial: u32) -> Request {
	switch serial % REQUEST_KINDS {
	case 0:
		return {.Dilute_Sulfuric_Acid, 400, 0.4}
	}
	return {.Ethyl_Acetate, 250, 0.5}
}

// What a litre of a compound at a purity is worth to the broker: the page's price for the purity band that the
// purity falls in, and for a compound with no bands, the page's price.
price_of :: proc(id: chemistry.Id, purity: f32) -> f32 {
	c := chemistry.compound_of(id)
	if c == nil {
		return 0
	}
	factor := f32(1)
	if form, ok := chemistry.form_of(id, purity); ok {
		factor = form.price_factor
	}
	return c.price * factor
}

// What `ml` of a made liquid at a purity sells for, before it is rounded.
value_of :: proc(id: chemistry.Id, ml, purity: f32) -> f32 {
	return ml / 1000 * price_of(id, purity) * SELL_MARKUP
}

// What a request pays as a contract.
reward_of :: proc(r: Request) -> i32 {
	return i32(math.round(value_of(r.compound, f32(r.ml), r.min_purity) * CONTRACT_PREMIUM))
}

contract_for :: proc(serial: u32) -> Contract {
	r := request_for(serial)
	return {compound = r.compound, ml = r.ml, min_purity = r.min_purity, reward = reward_of(r)}
}

// A new player's money, with the first contract on the board.
economy_init :: proc(e: ^Economy) {
	e^ = {
		balance  = START_BALANCE,
		contract = contract_for(0),
		serial   = 1,
		medikits = START_MEDIKITS,
	}
}

// Puts the next contract on the board, not taken.
offer_next :: proc(e: ^Economy) {
	e.contract = contract_for(e.serial)
	e.serial += 1
}

// Takes the contract on the board and starts its clock. False if it was taken already.
accept :: proc(e: ^Economy) -> bool {
	if e.contract.state == .Accepted {
		return false
	}
	e.contract.state = .Accepted
	e.contract.seconds_left = CONTRACT_SECONDS
	return true
}

// Runs the clock of a contract that has been accepted, and when it reaches zero the contract is gone and the next one is
// on the board, which is what the return value says. One that has not been accepted has no clock.
tick :: proc(e: ^Economy, dt: f32) -> (expired: bool) {
	if e.contract.state != .Accepted {
		return false
	}
	e.contract.seconds_left -= dt
	if e.contract.seconds_left <= 0 {
		offer_next(e)
		return true
	}
	return false
}

pay :: proc(e: ^Economy, amount: i32) {
	e.balance += amount
}

// Takes money, and the balance can go below zero: the player owes.
charge :: proc(e: ^Economy, amount: i32) {
	e.balance -= amount
}

// What a knock-out costs: the lab heals the player up and sends the bill.
bill_death :: proc(e: ^Economy) {
	charge(e, DEATH_BILL)
}

in_debt :: proc(e: ^Economy) -> bool {
	return e.balance < 0
}

// Whether a mixture holds what the contract asks for: enough of the compound, made and not poured from a bottle, at a
// purity high enough.
meets :: proc(c: ^Contract, m: ^chemistry.Mixture) -> bool {
	for i in 0 ..< m.count {
		it := m.items[i]
		if it.compound == c.compound && it.made && it.ml + MATCH_ML >= f32(c.ml) && it.purity + MATCH_PURITY >= c.min_purity {
			return true
		}
	}
	return false
}

// What handing a vessel over would do, without doing it. A contract that has been accepted and is met pays its reward.
// Anything else pays for each liquid that was made at its price of the day, and a liquid that came out of a bottle is
// worth nothing, since it was not made.
appraise :: proc(e: ^Economy, m: ^chemistry.Mixture) -> Appraisal {
	if e.contract.state == .Accepted && meets(&e.contract, m) {
		return {.Contract, e.contract.reward}
	}
	spot := f32(0)
	for i in 0 ..< m.count {
		it := m.items[i]
		if it.made {
			spot += value_of(it.compound, it.ml, it.purity)
		}
	}
	value := i32(math.round(spot))
	if value <= 0 {
		return {}
	}
	return {.Spot, value}
}

// Hands a vessel's liquid over: pays for it, empties the vessel, and when it was the contract, puts the next one on the
// board. Does nothing if there is nothing the broker buys.
sell :: proc(e: ^Economy, m: ^chemistry.Mixture) -> Appraisal {
	a := appraise(e, m)
	if a.kind == .Nothing {
		return a
	}
	pay(e, a.value)
	m^ = {}
	if a.kind == .Contract {
		offer_next(e)
	}
	return a
}
