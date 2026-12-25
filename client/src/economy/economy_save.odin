// ============================================================================
// NOTICE: Full documentation, design decisions, and fix history for this file
// live in docs/client.md, section "economy_save.odin"
// ============================================================================

package economy

import "../chemistry"
import "../savedata"
import "core:fmt"
import "core:strconv"
import "core:strings"

MONEY_LIMIT :: 1_000_000_000 // a balance read from a file is believed up to this much, either way

// The money as text, one line each for the balance, the number of contracts offered, and the contract on the board
// as its state, compound, millilitres, purity and reward, with the seconds left in thousandths. The caller deletes it.
serialize :: proc(e: ^Economy) -> string {
	c := e.contract
	return fmt.aprintf(
		"balance=%d\nserial=%d\ncontract=%d,%d,%d,%d,%d,%d\nmedikits=%d\n",
		e.balance,
		e.serial,
		int(c.state),
		int(c.compound),
		c.ml,
		int(c.min_purity * 1000 + 0.5),
		c.reward,
		int(c.seconds_left * 1000 + 0.5),
		e.medikits,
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
		case "medikits":
			if n, ok := strconv.parse_int(value, 10); ok && n >= 0 && n <= int(MEDIKIT_MAX) {
				e.medikits, found = i32(n), true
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
	return contract_from_numbers(n)
}

// The contract that six numbers make, the state, the compound, the millilitres, the purity and the seconds left in
// thousandths, and the reward. False if any is out of range.
contract_from_numbers :: proc(n: [6]int) -> (c: Contract, ok: bool) {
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

// The money as fields of a save: `balance`, `serial`, and the contract on the board as `contract_state`,
// `contract_compound`, `contract_ml`, `contract_purity`, `contract_reward` and `contract_left`, which are the numbers of
// the contract line of the text, the purity and the seconds in thousandths.
to_fields :: proc(e: ^Economy, f: ^savedata.Fields) {
	c := e.contract
	savedata.fields_put_int(f, "balance", int(e.balance))
	savedata.fields_put_int(f, "serial", int(e.serial))
	savedata.fields_put_int(f, "medikits", int(e.medikits))
	savedata.fields_put_int(f, "contract_state", int(c.state))
	savedata.fields_put_int(f, "contract_compound", int(c.compound))
	savedata.fields_put_int(f, "contract_ml", int(c.ml))
	savedata.fields_put_int(f, "contract_purity", int(c.min_purity * 1000 + 0.5))
	savedata.fields_put_int(f, "contract_reward", int(c.reward))
	savedata.fields_put_int(f, "contract_left", int(c.seconds_left * 1000 + 0.5))
}

// Reads the money from a save, as `deserialize` reads the text: it starts from a new player and overwrites what could be
// read, a part that is wrong is skipped, a contract with any part wrong is dropped for the one before `serial`, and
// `found` says whether anything was read at all.
from_source :: proc(s: savedata.Source) -> (e: Economy, found: bool) {
	economy_init(&e)
	if n, ok := savedata.source_int(s, "balance"); ok && n >= -MONEY_LIMIT && n <= MONEY_LIMIT {
		e.balance, found = i32(n), true
	}
	if n, ok := savedata.source_int(s, "serial"); ok && n >= 1 && n <= MONEY_LIMIT {
		e.serial, found = u32(n), true
	}
	if n, ok := savedata.source_int(s, "medikits"); ok && n >= 0 && n <= int(MEDIKIT_MAX) {
		e.medikits, found = i32(n), true
	}
	contract_read := false
	names := [6]string{"contract_state", "contract_compound", "contract_ml", "contract_purity", "contract_reward", "contract_left"}
	numbers: [6]int
	all := true
	for name, i in names {
		n, ok := savedata.source_int(s, name)
		numbers[i] = n
		all &&= ok
	}
	if all {
		if c, ok := contract_from_numbers(numbers); ok {
			e.contract, contract_read, found = c, true, true
		}
	}
	if !contract_read {
		e.contract = contract_for(e.serial - 1)
	}
	return
}
