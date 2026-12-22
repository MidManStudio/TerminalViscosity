// ============================================================================
// NOTICE: Full documentation, design decisions, and fix history for this file
// live in docs/client.md, section "loadout_save_test.odin"
// ============================================================================

package carry

import "../chemistry"
import "../savedata"
import "core:strings"
import "core:testing"

drawn :: proc(store: ^Art_Store, color: u8) -> u16 {
	id := art_new(store)
	c := art_get(store, id)
	canvas_dab(c, 100, 100, 30, color)
	canvas_dab(c, 255, 40, 12, color) // across the seam
	return id
}

@(test)
a_loadout_survives_being_saved_and_read_back :: proc(t: ^testing.T) {
	store, fresh := new(Art_Store), new(Art_Store)
	defer free(store)
	defer free(fresh)
	lo := new_loadout()
	lo.hand = balloon(id(.Water), 400)
	lo.hand.mix.heat_c = 70
	lo.paint = balloon(id(.Ethanol), 1000)
	lo.paint.art = drawn(store, 5)
	lo.slots[0] = balloon(id(.Ethanol), 340)
	chemistry.mix_add(&lo.slots[0].mix, .Acetic_Acid, 300, 0.53, ROOM_C) // a mixture: two compounds, one of them not pure
	chemistry.mix_add(&lo.slots[0].mix, .Water, 0.3, 0.5, ROOM_C) // and a trace that rounds to nothing and is not kept
	lo.slots[0].art = drawn(store, 9)
	lo.slots[2] = balloon(id(.Acetic_Acid), 1)
	text := loadout_serialize(&lo, store)
	defer delete(text)

	back := new_loadout()
	testing.expect_value(t, loadout_deserialize(text, &back, fresh), 4)
	testing.expect_value(t, main_of(&back.hand.mix), id(.Water))
	testing.expect_value(t, ml_of(&back.hand.mix), 400)
	testing.expect_value(t, back.hand.mix.items[0].purity, f32(0.25)) // the purity of tap water is kept
	testing.expect_value(t, back.hand.mix.heat_c, ROOM_C) // the temperature is not kept
	testing.expect(t, back.hand.art == 0, "no drawing, none made")
	testing.expect_value(t, main_of(&back.paint.mix), id(.Ethanol))
	testing.expect_value(t, ml_of(&back.paint.mix), 1000)
	testing.expect_value(t, back.slots[0].mix.count, 2)
	testing.expect_value(t, back.slots[0].mix.items[0].compound, chemistry.Id.Ethanol)
	testing.expect_value(t, back.slots[0].mix.items[0].ml, f32(340))
	testing.expect_value(t, back.slots[0].mix.items[1].compound, chemistry.Id.Acetic_Acid)
	testing.expect_value(t, back.slots[0].mix.items[1].ml, f32(300))
	testing.expect(t, abs(back.slots[0].mix.items[1].purity - 0.53) < 1e-6, "purity is kept to the nearest percent, and 53 is not 52")
	testing.expect(t, !back.slots[1].used, "an empty hook stays empty")
	testing.expect_value(t, ml_of(&back.slots[2].mix), 1)
	for pair in ([][2]^Item{{&lo.paint, &back.paint}, {&lo.slots[0], &back.slots[0]}}) {
		was, now := art_get(store, pair[0].art), art_get(fresh, pair[1].art)
		testing.expect(t, was != nil && now != nil, "the drawing came back")
		testing.expect(t, was.px == now.px, "pixel for pixel")
	}
	testing.expect(t, back.paint.art != back.slots[0].art, "each has a drawing of its own")
}

@(test)
an_empty_loadout_is_just_the_header_and_reads_back_empty :: proc(t: ^testing.T) {
	store := new(Art_Store)
	defer free(store)
	lo := new_loadout()
	text := loadout_serialize(&lo, store)
	defer delete(text)
	testing.expect_value(t, text, "tvloadout 2\n")
	testing.expect_value(t, loadout_deserialize(text, &lo, store), 0)
}

@(test)
text_without_the_header_is_not_read_at_all :: proc(t: ^testing.T) {
	store := new(Art_Store)
	defer free(store)
	lo := new_loadout()
	testing.expect_value(t, loadout_deserialize("item slot0 3:500:100 -\n", &lo, store), 0)
	testing.expect_value(t, loadout_deserialize("tvloadout 1\nitem slot0 3 500 -\n", &lo, store), 0)
	testing.expect_value(t, loadout_deserialize("", &lo, store), 0)
	testing.expect(t, !lo.slots[0].used, "nothing was put in")
}

@(test)
a_bad_line_is_skipped_and_the_good_ones_still_come_back :: proc(t: ^testing.T) {
	store := new(Art_Store)
	defer free(store)
	lo := new_loadout()
	text := strings.join(
		[]string{
			"tvloadout 2",
			"item slot0 3:500:100 -", // good
			"item nowhere 3:500:100 -", // no such place
			"item slot1 0:500:100 -", // no compound
			"item slot1 99:500:100 -", // a compound that does not exist
			"item slot1 3:0:100 -", // no liquid
			"item slot1 3:99999:100 -", // more than a balloon holds
			"item slot1 3:600:100,2:600:100 -", // more than a balloon holds in all
			"item slot1 3:500:101 -", // a purity over 100
			"item slot1 3:abc:100 -", // not a number
			"item slot1 3:500 -", // an ingredient with a field short
			"item slot1 3:500:100:7 -", // and one with a field over
			"item slot1 1:1:1,2:1:1,3:1:1,4:1:1,5:1:1,6:1:1,7:1:1,8:1:1,9:1:1 -", // nine compounds
			"item slot1 3:500:100", // a field short
			"item slot1 3:500:100 - extra", // a field over
			"junk",
			"",
			"item slot1 7:250:100 zz", // art that is not hex: the balloon comes back without it
			"item slot2 9:1000:100 0100", // art that is hex but too short to decode
		},
		"\n",
		context.temp_allocator,
	)
	testing.expect_value(t, loadout_deserialize(text, &lo, store), 3)
	testing.expect_value(t, main_of(&lo.slots[0].mix), 3)
	testing.expect(t, lo.slots[1].used && main_of(&lo.slots[1].mix) == 7 && lo.slots[1].art == 0, "a bad drawing is left off")
	testing.expect(t, lo.slots[2].used && lo.slots[2].art == 0, "and so is one that does not decode")
	count := 0
	for used in store.used {
		if used {
			count += 1
		}
	}
	testing.expect_value(t, count, 0) // and no drawing is left in use for them
}

@(test)
when_the_store_is_full_balloons_come_back_without_drawings :: proc(t: ^testing.T) {
	src, dst := new(Art_Store), new(Art_Store)
	defer free(src)
	defer free(dst)
	lo := new_loadout()
	lo.slots[0] = balloon(3, 100)
	lo.slots[0].art = drawn(src, 5)
	text := loadout_serialize(&lo, src)
	defer delete(text)
	for _ in 0 ..< ART_POOL {
		art_new(dst)
	}
	back := new_loadout()
	testing.expect_value(t, loadout_deserialize(text, &back, dst), 1)
	testing.expect(t, back.slots[0].used && back.slots[0].art == 0, "the balloon came back, with no room for its drawing")
}

@(test)
the_place_names_are_the_hand_the_paint_station_and_each_hook :: proc(t: ^testing.T) {
	testing.expect_value(t, place_name(0), "hand")
	testing.expect_value(t, place_name(1), "paint")
	testing.expect_value(t, place_name(2), "slot0")
	testing.expect_value(t, place_name(2 + LOADOUT_SLOTS - 1), "slot2")
	lo := new_loadout()
	testing.expect(t, place_item(&lo, 0) == &lo.hand && place_item(&lo, 1) == &lo.paint, "the first two")
	testing.expect(t, place_item(&lo, 2) == &lo.slots[0], "then the hooks")
	testing.expect(t, place_item(&lo, 2 + LOADOUT_SLOTS) == nil, "and nothing after")
}

@(test)
the_amount_is_saved_to_the_nearest_millilitre :: proc(t: ^testing.T) {
	store := new(Art_Store)
	defer free(store)
	lo := new_loadout()
	lo.slots[0] = balloon(3, 640.6)
	lo.slots[1] = balloon(3, 640.4)
	text := loadout_serialize(&lo, store)
	defer delete(text)
	testing.expect(t, strings.contains(text, "item slot0 3:641:100 -"), "up")
	testing.expect(t, strings.contains(text, "item slot1 3:640:100 -"), "and down")
}

@(test)
a_loadout_survives_being_put_in_fields_and_read_back :: proc(t: ^testing.T) {
	store, fresh := new(Art_Store), new(Art_Store)
	defer free(store)
	defer free(fresh)
	lo := new_loadout()
	lo.hand = balloon(id(.Water), 400)
	lo.paint = balloon(id(.Ethanol), 1000)
	lo.paint.art = drawn(store, 5)
	lo.slots[0] = balloon(id(.Ethanol), 340)
	chemistry.mix_add(&lo.slots[0].mix, .Acetic_Acid, 300, 0.53, ROOM_C)
	lo.slots[0].art = drawn(store, 9)
	lo.slots[2] = balloon(id(.Acetic_Acid), 1)
	f: savedata.Fields
	defer savedata.fields_destroy(&f)
	to_fields(&lo, store, &f)
	src := savedata.fields_source(&f)
	count, _ := savedata.source_int(src, "item_count")
	testing.expect_value(t, count, 4)
	place, _ := savedata.source_text(src, "item0_place")
	defer delete(place)
	testing.expect_value(t, place, "hand")
	art0, _ := savedata.source_text(src, "item0_art")
	defer delete(art0)
	testing.expect_value(t, art0, "-") // no drawing is a dash
	mix1, _ := savedata.source_text(src, "item1_mix")
	defer delete(mix1)
	testing.expect_value(t, mix1, "3:1000:100") // the text has the same ingredients
	art1, _ := savedata.source_text(src, "item1_art")
	defer delete(art1)
	testing.expect(t, len(art1) > 100 && art1 != "-", "a drawing is a long text")

	back := new_loadout()
	testing.expect_value(t, from_source(src, &back, fresh), 4)
	testing.expect_value(t, main_of(&back.hand.mix), id(.Water))
	testing.expect_value(t, ml_of(&back.hand.mix), 400)
	testing.expect_value(t, back.slots[0].mix.count, 2)
	testing.expect(t, abs(back.slots[0].mix.items[1].purity - 0.53) < 1e-6, "purity to the nearest percent")
	testing.expect(t, !back.slots[1].used, "an empty hook stays empty")
	testing.expect_value(t, ml_of(&back.slots[2].mix), 1)
	for pair in ([][2]^Item{{&lo.paint, &back.paint}, {&lo.slots[0], &back.slots[0]}}) {
		was, now := art_get(store, pair[0].art), art_get(fresh, pair[1].art)
		testing.expect(t, was != nil && now != nil, "the drawing came back")
		testing.expect(t, was.px == now.px, "pixel for pixel")
	}
	// The text of the same loadout reads back to the same balloons.
	text := loadout_serialize(&lo, store)
	defer delete(text)
	from_text := new_loadout()
	third := new(Art_Store)
	defer free(third)
	testing.expect_value(t, loadout_deserialize(text, &from_text, third), 4)
	testing.expect_value(t, from_text.slots[0].mix, back.slots[0].mix)
	testing.expect_value(t, from_text.hand.mix, back.hand.mix)
}

@(test)
an_empty_loadout_is_a_count_of_nothing_and_fields_with_damage_in_them_are_skipped :: proc(t: ^testing.T) {
	store := new(Art_Store)
	defer free(store)
	lo := new_loadout()
	f: savedata.Fields
	defer savedata.fields_destroy(&f)
	to_fields(&lo, store, &f)
	testing.expect_value(t, len(f.list), 1)
	empty := new_loadout()
	testing.expect_value(t, from_source(savedata.fields_source(&f), &empty, store), 0)
	nothing: savedata.Fields
	testing.expect_value(t, from_source(savedata.fields_source(&nothing), &empty, store), 0)

	// A place that does not exist, ingredients that are not, a part missing, and a drawing that does not decode.
	g: savedata.Fields
	defer savedata.fields_destroy(&g)
	savedata.fields_put_int(&g, "item_count", 6)
	rows := [?][3]string {
		{"hand", "3:400:100", "-"},
		{"slot9", "3:500:100", "-"}, // a place that is not one
		{"paint", "not ingredients", "-"},
		{"slot1", "3:300:100", "zz"}, // a drawing that is not hexadecimal
		{"slot2", "3:200:100", "00"}, // a drawing that does not decode
	}
	for row, i in rows {
		buf: [32]u8
		savedata.fields_put_text(&g, savedata.name_of(buf[:], "item", i, "place"), row[0])
		savedata.fields_put_text(&g, savedata.name_of(buf[:], "item", i, "mix"), row[1])
		savedata.fields_put_text(&g, savedata.name_of(buf[:], "item", i, "art"), row[2])
	}
	savedata.fields_put_text(&g, "item5_place", "slot0") // the last has only a place
	back := new_loadout()
	got := from_source(savedata.fields_source(&g), &back, store)
	testing.expect_value(t, got, 3)
	testing.expect(t, back.hand.used, "the good one")
	testing.expect(t, back.slots[1].used && back.slots[1].art == 0, "a balloon with a bad drawing comes back without one")
	testing.expect(t, back.slots[2].used && back.slots[2].art == 0, "and so does one whose drawing does not decode")
	testing.expect(t, !back.paint.used, "bad ingredients are no balloon")
	testing.expect(t, !back.slots[0].used, "a part missing is no balloon, and a place that is not one is no balloon")
	// A count past the places there are reads no more than the places there are.
	h: savedata.Fields
	defer savedata.fields_destroy(&h)
	savedata.fields_put_int(&h, "item_count", 1_000_000)
	for i in 0 ..< 20 {
		buf: [32]u8
		savedata.fields_put_text(&h, savedata.name_of(buf[:], "item", i, "place"), "hand")
		savedata.fields_put_text(&h, savedata.name_of(buf[:], "item", i, "mix"), "3:400:100")
		savedata.fields_put_text(&h, savedata.name_of(buf[:], "item", i, "art"), "-")
	}
	back2 := new_loadout()
	testing.expect_value(t, from_source(savedata.fields_source(&h), &back2, store), 2 + LOADOUT_SLOTS)
}

@(test)
a_balloon_in_fields_with_a_part_missing_is_not_read :: proc(t: ^testing.T) {
	store := new(Art_Store)
	defer free(store)
	for missing in ([]string{"place", "mix", "art"}) {
		f: savedata.Fields
		savedata.fields_put_int(&f, "item_count", 1)
		for part in ([][2]string{{"place", "hand"}, {"mix", "3:400:100"}, {"art", "-"}}) {
			if part[0] != missing {
				buf: [32]u8
				savedata.fields_put_text(&f, savedata.name_of(buf[:], "item", 0, part[0]), part[1])
			}
		}
		lo := new_loadout()
		testing.expectf(t, from_source(savedata.fields_source(&f), &lo, store) == 0 && !lo.hand.used, "without its %v", missing)
		savedata.fields_destroy(&f)
	}
}
