// ============================================================================
// NOTICE: Full documentation, design decisions, and fix history for this file
// live in docs/client.md, section "shop.odin"
// ============================================================================

package economy

// What the shop sells and what it costs. The first thing on the shelf is the medikit, which the first aid cabinet of
// the lab uses up. Every number here is a first guess.

START_MEDIKITS :: i32(1) // what the cabinet holds for a new player
MEDIKIT_PRICE :: i32(20)
MEDIKIT_MAX :: i32(5) // as many as the cabinet holds

Shop_Item :: enum u8 {
	Medikit,
}

// Why a thing cannot be bought now.
Shop_Problem :: enum u8 {
	None,
	No_Money, // the balance does not cover it: there are no loans yet
	Full, // there is no room for another
}

shop_price :: proc(item: Shop_Item) -> i32 {
	switch item {
	case .Medikit:
		return MEDIKIT_PRICE
	}
	return 0
}

shop_owned :: proc(e: ^Economy, item: Shop_Item) -> i32 {
	switch item {
	case .Medikit:
		return e.medikits
	}
	return 0
}

shop_problem :: proc(e: ^Economy, item: Shop_Item) -> Shop_Problem {
	switch item {
	case .Medikit:
		if e.medikits >= MEDIKIT_MAX {
			return .Full
		}
	}
	if e.balance < shop_price(item) {
		return .No_Money
	}
	return .None
}

// Buys one, if there is money and room for it. Nothing changes when it gives back anything but `None`.
shop_buy :: proc(e: ^Economy, item: Shop_Item) -> Shop_Problem {
	problem := shop_problem(e, item)
	if problem != .None {
		return problem
	}
	charge(e, shop_price(item))
	switch item {
	case .Medikit:
		e.medikits += 1
	}
	return .None
}

// Uses up one medikit. False if there is none.
use_medikit :: proc(e: ^Economy) -> bool {
	if e.medikits <= 0 {
		return false
	}
	e.medikits -= 1
	return true
}
