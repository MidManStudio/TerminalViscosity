// ============================================================================
// NOTICE: Full documentation, design decisions, and fix history for this file
// live in docs/client.md, section "economy_save.odin"
// ============================================================================

package economy

import "../chemistry"
import "core:fmt"
import "core:strconv"
import "core:strings"

MONEY_LIMIT :: 1_000_000_000 // a balance read from a file is believed up to this much, either way

// The money as text, one line each for the balance, the number of contracts offered, and the contract on the board
// as its state, compound, millilitres, purity and reward, with the seconds left in thousandths. The caller deletes it.
serialize :: proc(e: ^Economy) -> string {
	c := e.contract
	return fmt.aprintf(
		"balance=%d\nserial=%d\ncontract=%d,%d,%d,%d,%d,%d\n",
		e.balance,
		e.serial,
		int(c.state),
		int(c.compound),
		c.ml,
		int(c.min_purity * 1000 + 0.5),
		c.reward,
		int(c.seconds_left * 1000 + 0.5),
	)
}

// Reads the money that `serialize` wrote. A line that is wrong is skipped, and what could not be read is what a new
// player has, so a file that is damaged cannot stop the game. `found` says whether anything was read at all.
deserialize :: proc(text: string) -> (e: Economy, found: bool) {
	economy_init(&e)
	contract_read := false
	lines := strings.split_lines(text)
	defer delete(lines)
	for line in lines {
		at := strings.index_byte(line, '=')
		if at < 0 {
			continue
		}
		key, value := line[:at], line[at + 1:]
		switch key {
		case "balance":
			if n, ok := strconv.parse_int(value, 10); ok && n >= -MONEY_LIMIT && n <= MONEY_LIMIT {
				e.balance, found = i32(n), true
			}
		case "serial":
			if n, ok := strconv.parse_int(value, 10); ok && n >= 1 && n <= MONEY_LIMIT {
				e.serial, found = u32(n), true
			}
		case "contract":
			if c, ok := read_contract(value); ok {
				e.contract, contract_read, found = c, true, true
			}
		}
	}
	if !contract_read {
		e.contract = contract_for(e.serial - 1) // the one that was on the board, not yet taken
	}
	return
}

// The six numbers of a contract line. False if there are not six, one is not a number, or one is out of range.
read_contract :: proc(value: string) -> (c: Contract, ok: bool) {
	parts := strings.split(value, ",")
	defer delete(parts)
	if len(parts) != 6 {
		return
	}
	n: [6]int
	for part, i in parts {
		v, parsed := strconv.parse_int(part, 10)
		if !parsed {
			return
		}
		n[i] = v
	}
	if n[0] < 0 || n[0] > int(Contract_State.Accepted) || n[1] < 1 || n[1] > chemistry.COMPOUND_COUNT {
		return
	}
	if n[2] < 1 || n[2] > 1000 || n[3] < 0 || n[3] > 1000 || n[4] < 0 || n[4] > MONEY_LIMIT {
		return
	}
	if n[5] < 0 || n[5] > int(CONTRACT_SECONDS * 1000) || (n[0] == int(Contract_State.Accepted) && n[5] == 0) {
		return
	}
	return {
			state = Contract_State(n[0]),
			compound = chemistry.Id(n[1]),
			ml = i32(n[2]),
			min_purity = f32(n[3]) / 1000,
			reward = i32(n[4]),
			seconds_left = f32(n[5]) / 1000,
		},
		true
}
