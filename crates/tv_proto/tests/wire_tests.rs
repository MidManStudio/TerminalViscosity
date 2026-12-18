// ============================================================================
// NOTICE: Full documentation, design decisions, and fix history for this file
// live in docs/tv_proto.md, section "wire_tests.rs"
// ============================================================================

//! Wire protocol tests: round trips, the datagram size budget, and hostile input.
use tv_proto::wire::{
    decode_events, encode_events, BalloonState, Chamber, Command, Event, PlayerState, Recipe,
    Snapshot, BALLOON_STATE_BYTES, PLAYER_STATE_BYTES, SNAPSHOT_HEADER_BYTES,
};
use tv_proto::{
    q_to_yaw, status_bit, yaw_to_q, BurstClass, DecodeError, Harm, StatusHit, BURST_KINDS,
    BURST_KIND_FIRST, BURST_STATES, BUTTON_DASH_BACK, BUTTON_DASH_FORWARD, BUTTON_DASH_LEFT,
    BUTTON_DASH_RIGHT, BUTTON_JET, BUTTON_JUMP, DEATH_BLOWN, DEATH_BURNED, DEATH_KINDS,
    DEATH_MELTED, DEATH_NONE, DEATH_SOAKED, DEATH_SUFFOCATED, MAX_BALLOONS_PER_SNAPSHOT,
    MAX_CHAMBERS, MAX_PAYLOAD_BYTES, MAX_PLAYERS, MOVE_DASHING, MOVE_JETTING,
};

fn recipe(n: usize) -> Recipe {
    Recipe {
        chambers: (0..n)
            .map(|i| Chamber {
                compound: i as u16 + 1,
                volume_ml: 100 + i as u16,
            })
            .collect(),
    }
}

fn balloon(i: u16) -> BalloonState {
    BalloonState {
        id: i,
        owner: (i % 8) as u8,
        compound: i * 3,
        pos_mm: [i as i32 * 1000, -(i as i32) * 7, 1_500_000],
        vel_cms: [i as i16, -(i as i16), 900],
        flags: (i % 3) as u8,
    }
}

fn player(i: u8) -> PlayerState {
    PlayerState {
        id: i,
        pos_mm: [i as i32 * 1500, 0, -(i as i32) * 900 - 12_345],
        yaw_q: (i as u16).wrapping_mul(8191),
        hp: i,
        statuses: i % 16,
        moves: i % 4,
        fuel_q: i.wrapping_mul(31),
        dash_q: 255u8.wrapping_sub(i.wrapping_mul(7)),
        death: i % 6,
    }
}

fn full_snapshot() -> Snapshot {
    Snapshot {
        tick: 123_456,
        players: (0..MAX_PLAYERS as u8).map(player).collect(),
        balloons: (0..MAX_BALLOONS_PER_SNAPSHOT as u16).map(balloon).collect(),
    }
}

#[test]
fn command_roundtrip() {
    let cmd = Command::Throw {
        slot: 2,
        burst: tv_proto::BurstClass::PLAIN,
        harm: tv_proto::Harm::PLAIN,
        recipe: recipe(3),
        dir: [100, -200, 300],
        power: 200,
    };
    assert_eq!(Command::decode(&cmd.encode()), Ok(cmd));
}

#[test]
fn input_roundtrip_keeps_signs_and_heading() {
    let cmd = Command::Input {
        forward: -127,
        strafe: 127,
        yaw_q: 54_321,
        buttons: BUTTON_JUMP,
    };
    let bytes = cmd.encode();
    assert_eq!(bytes.len(), 6);
    assert_eq!(Command::decode(&bytes), Ok(cmd));
    // No button, and every bit, come back as they went.
    for buttons in [0u8, 0xFF, 0x80] {
        let cmd = Command::Input {
            forward: 0,
            strafe: 0,
            yaw_q: 0,
            buttons,
        };
        assert_eq!(Command::decode(&cmd.encode()), Ok(cmd));
    }
}

#[test]
fn snapshot_roundtrip() {
    let snap = full_snapshot();
    let bytes = snap.encode().unwrap();
    assert_eq!(Snapshot::decode(&bytes), Ok(snap));
}

#[test]
fn events_roundtrip() {
    let events = vec![
        Event::Detonate {
            balloon: 1,
            compound: 2,
            volatility_q: 255,
            burst: BurstClass { state: 2, kind: 11 },
            pos_mm: [1, -2, 3],
            radius_mm: 4,
        },
        Event::Detonate {
            balloon: 9,
            compound: 8,
            volatility_q: 0,
            burst: BurstClass { state: 1, kind: 6 },
            pos_mm: [-1, 0, 7],
            radius_mm: 600,
        },
    ];
    let bytes = encode_events(&events).unwrap();
    assert_eq!(decode_events(&bytes), Ok(events));
}

#[test]
fn full_snapshot_fits_one_datagram() {
    let bytes = full_snapshot().encode().unwrap();
    assert_eq!(
        bytes.len(),
        SNAPSHOT_HEADER_BYTES
            + MAX_PLAYERS * PLAYER_STATE_BYTES
            + MAX_BALLOONS_PER_SNAPSHOT * BALLOON_STATE_BYTES
    );
    assert!(
        bytes.len() <= MAX_PAYLOAD_BYTES,
        "snapshot is {} bytes",
        bytes.len()
    );
}

#[test]
fn one_event_per_balloon_fits_one_datagram() {
    let e = Event::Detonate {
        balloon: 0,
        compound: 0,
        volatility_q: 0,
        burst: BurstClass::PLAIN,
        pos_mm: [0; 3],
        radius_mm: 0,
    };
    let events = vec![e; MAX_BALLOONS_PER_SNAPSHOT];
    assert!(encode_events(&events).unwrap().len() <= MAX_PAYLOAD_BYTES);
}

#[test]
fn oversized_snapshot_is_refused() {
    let mut snap = full_snapshot();
    snap.balloons.push(balloon(999));
    assert!(snap.encode().is_err());
    let mut snap = full_snapshot();
    snap.players.push(player(99));
    assert!(snap.encode().is_err());
}

#[test]
fn heading_survives_the_wire_and_wraps() {
    assert_eq!(yaw_to_q(0.0), 0);
    assert_eq!(yaw_to_q(std::f32::consts::FRAC_PI_2), 16_384);
    assert_eq!(yaw_to_q(std::f32::consts::PI), 32_768);
    // Turning a full circle, or a negative one, lands on the same heading.
    assert_eq!(yaw_to_q(-std::f32::consts::FRAC_PI_2), 49_152);
    assert_eq!(yaw_to_q(std::f32::consts::TAU + 1.0), yaw_to_q(1.0));
    for q in [0u16, 1, 999, 16_384, 40_000, 65_535] {
        let back = yaw_to_q(q_to_yaw(q)) as i32;
        assert!(
            (back - q as i32).abs() <= 1,
            "heading {q} came back as {back}"
        );
    }
}

#[test]
fn every_truncation_fails_without_panicking() {
    let cmd = Command::Throw {
        slot: 1,
        burst: tv_proto::BurstClass::PLAIN,
        harm: tv_proto::Harm::PLAIN,
        recipe: recipe(MAX_CHAMBERS),
        dir: [1, 2, 3],
        power: 9,
    }
    .encode();
    for len in 0..cmd.len() {
        assert!(
            Command::decode(&cmd[..len]).is_err(),
            "command prefix {len} decoded"
        );
    }
    let input = Command::Input {
        forward: 1,
        strafe: -1,
        yaw_q: 7,
        buttons: 1,
    }
    .encode();
    for len in 0..input.len() {
        assert!(
            Command::decode(&input[..len]).is_err(),
            "input prefix {len} decoded"
        );
    }
    let snap = full_snapshot().encode().unwrap();
    for len in 0..snap.len() {
        assert!(
            Snapshot::decode(&snap[..len]).is_err(),
            "snapshot prefix {len} decoded"
        );
    }
}

#[test]
fn trailing_bytes_are_rejected() {
    let mut bytes = Command::Throw {
        slot: 0,
        burst: tv_proto::BurstClass::PLAIN,
        harm: tv_proto::Harm::PLAIN,
        recipe: recipe(1),
        dir: [0; 3],
        power: 1,
    }
    .encode();
    bytes.push(0);
    assert_eq!(Command::decode(&bytes), Err(DecodeError::Trailing(1)));
}

#[test]
fn bad_tags_and_counts_are_rejected() {
    assert_eq!(Command::decode(&[0xFF]), Err(DecodeError::BadTag(0xFF)));
    assert_eq!(
        Snapshot::decode(&[0x01, 0, 0, 0, 0, 0, 200]),
        Err(DecodeError::TooMany {
            got: 200,
            max: MAX_BALLOONS_PER_SNAPSHOT
        })
    );
    assert_eq!(
        Snapshot::decode(&[0x01, 0, 0, 0, 0, 200, 0]),
        Err(DecodeError::TooMany {
            got: 200,
            max: MAX_PLAYERS
        })
    );
    // After the tag come the slot, the state and the kind, the harm (8 bytes), and then the count of chambers.
    let throw = Command::Throw {
        slot: 0,
        burst: BurstClass::PLAIN,
        harm: Harm::PLAIN,
        recipe: recipe(1),
        dir: [0, 1, 0],
        power: 1,
    }
    .encode();
    assert!(Command::decode(&throw).is_ok());
    // zero chambers
    let mut none = throw.clone();
    none[13] = 0;
    assert!(Command::decode(&none).is_err());
    // five chambers
    let mut five = throw.clone();
    five[13] = 5;
    assert!(matches!(
        Command::decode(&five),
        Err(DecodeError::TooMany { .. })
    ));
}

#[test]
fn hostile_event_count_does_not_allocate_huge() {
    assert_eq!(decode_events(&[0x21, 255]), Err(DecodeError::UnexpectedEnd));
}

#[test]
fn random_bytes_never_panic() {
    // Small xorshift so the test needs no dependencies and stays reproducible.
    let mut s: u64 = 0x2545_F491_4F6C_DD1D;
    for _ in 0..20_000 {
        s ^= s << 13;
        s ^= s >> 7;
        s ^= s << 17;
        let len = (s % 64) as usize;
        let buf: Vec<u8> = (0..len)
            .map(|i| (s >> ((i % 8) * 8)) as u8 ^ i as u8)
            .collect();
        let _ = Command::decode(&buf);
        let _ = Snapshot::decode(&buf);
        let _ = decode_events(&buf);
    }
}

#[test]
fn what_a_balloon_becomes_goes_with_the_throw_and_comes_back_in_the_burst() {
    let cmd = Command::Throw {
        slot: 1,
        burst: BurstClass { state: 2, kind: 12 },
        harm: tv_proto::Harm::PLAIN,
        recipe: recipe(2),
        dir: [1, 2, 3],
        power: 90,
    };
    let bytes = cmd.encode();
    assert_eq!(Command::decode(&bytes), Ok(cmd));
    // The state and the kind are the two bytes after the slot.
    assert_eq!(&bytes[..4], &[0x10, 1, 2, 12]);
    // And in the burst they are the two bytes after the volatility.
    let e = Event::Detonate {
        balloon: 7,
        compound: 3,
        volatility_q: 9,
        burst: BurstClass { state: 1, kind: 7 },
        pos_mm: [0; 3],
        radius_mm: 1,
    };
    let bytes = encode_events(&[e]).unwrap();
    let back = decode_events(&bytes).unwrap();
    assert_eq!(back, vec![e]);
    assert!(bytes.windows(2).any(|w| w == [1, 7]));
}

#[test]
fn a_state_and_a_kind_have_to_go_together() {
    assert_eq!(BURST_STATES, 3);
    assert_eq!(BURST_KINDS, 15);
    assert_eq!(BURST_KIND_FIRST, [0, 5, 9]);
    assert_eq!(BurstClass::PLAIN, BurstClass { state: 0, kind: 0 });
    assert!(BurstClass::PLAIN.is_valid());
    // Five splash kinds, four exploder kinds and six gas kinds, and nothing else is valid.
    for state in 0..=255u8 {
        for kind in 0..=255u8 {
            let want = match state {
                0 => kind < 5,
                1 => (5..9).contains(&kind),
                2 => (9..15).contains(&kind),
                _ => false,
            };
            assert_eq!(
                BurstClass { state, kind }.is_valid(),
                want,
                "state {state} kind {kind}"
            );
        }
    }
}

#[test]
fn a_throw_or_a_burst_with_a_state_and_kind_that_do_not_go_together_is_refused() {
    let good = Command::Throw {
        slot: 0,
        burst: BurstClass { state: 1, kind: 5 },
        harm: tv_proto::Harm::PLAIN,
        recipe: recipe(1),
        dir: [0, 1, 0],
        power: 1,
    }
    .encode();
    assert!(Command::decode(&good).is_ok());
    for (state, kind) in [
        (3u8, 0u8),
        (0, 5),
        (1, 4),
        (1, 9),
        (2, 8),
        (2, 15),
        (255, 255),
    ] {
        let mut bad = good.clone();
        bad[2] = state;
        bad[3] = kind;
        assert_eq!(
            Command::decode(&bad),
            Err(DecodeError::BadValue("burst class")),
            "state {state} kind {kind}"
        );
    }
    let event = Event::Detonate {
        balloon: 1,
        compound: 1,
        volatility_q: 0,
        burst: BurstClass { state: 0, kind: 4 },
        pos_mm: [0; 3],
        radius_mm: 1,
    };
    let bytes = encode_events(&[event]).unwrap();
    assert!(decode_events(&bytes).is_ok());
    // The class is the two bytes after tag, balloon, compound and volatility, and after the list's own header.
    let at = bytes.windows(2).position(|w| w == [0, 4]).unwrap();
    for (state, kind) in [(3u8, 0u8), (0, 5), (2, 8)] {
        let mut bad = bytes.clone();
        bad[at] = state;
        bad[at + 1] = kind;
        assert!(decode_events(&bad).is_err(), "state {state} kind {kind}");
    }
}

#[test]
fn what_a_balloon_does_goes_with_the_throw_after_what_it_becomes() {
    let harm = Harm {
        damage: 45,
        volatility_q: 204,
        death: 3,
        statuses: [
            StatusHit {
                kind: 4,
                power_q: 153,
                tenths: 60,
            },
            StatusHit {
                kind: 1,
                power_q: 77,
                tenths: 30,
            },
        ],
    };
    let cmd = Command::Throw {
        slot: 1,
        burst: BurstClass { state: 1, kind: 6 },
        harm,
        recipe: recipe(2),
        dir: [1, 2, 3],
        power: 90,
    };
    let bytes = cmd.encode();
    assert_eq!(Command::decode(&bytes), Ok(cmd));
    // The tag, the slot, the state and the kind, then the damage, the volatility, how it kills and the two statuses.
    assert_eq!(
        &bytes[..13],
        &[0x10, 1, 1, 6, 45, 204, 3, 4, 153, 60, 1, 77, 30]
    );
    assert_eq!(Harm::PLAIN.damage, 20);
    assert!(Harm::PLAIN.is_valid());
}

#[test]
fn a_status_that_does_not_exist_is_refused_in_either_place() {
    let good = Command::Throw {
        slot: 0,
        burst: BurstClass::PLAIN,
        harm: Harm::PLAIN,
        recipe: recipe(1),
        dir: [0, 1, 0],
        power: 1,
    }
    .encode();
    // The kinds of the two places are the 8th and the 11th byte.
    for at in [7usize, 10] {
        for kind in [4u8, 5, 6, 200, 255] {
            let mut bytes = good.clone();
            bytes[at] = kind;
            let got = Command::decode(&bytes);
            if kind < 5 {
                assert!(got.is_ok(), "kind {kind} at {at}");
            } else {
                assert_eq!(
                    got,
                    Err(DecodeError::BadValue("status kind or death")),
                    "kind {kind} at {at}"
                );
            }
        }
    }
}

#[test]
fn a_status_has_a_bit_and_none_has_none() {
    assert_eq!(status_bit(0), 0);
    assert_eq!(status_bit(1), 1);
    assert_eq!(status_bit(2), 2);
    assert_eq!(status_bit(3), 4);
    assert_eq!(status_bit(4), 8);
    assert_eq!(status_bit(5), 0);
    assert_eq!(status_bit(255), 0);
}

#[test]
fn a_snapshot_carries_the_statuses_and_refuses_bits_that_are_no_status() {
    let mut p = player(2);
    p.statuses = 0b1010;
    let snap = Snapshot {
        tick: 1,
        players: vec![p],
        balloons: vec![],
    };
    let bytes = snap.encode().unwrap();
    assert_eq!(Snapshot::decode(&bytes), Ok(snap.clone()));
    // The header is 7 bytes, and then id, position, heading and hit points, and the statuses.
    assert_eq!(bytes[7 + 16], 0b1010);
    assert_eq!(PLAYER_STATE_BYTES, 21);
    for bits in 0..=255u8 {
        let mut bad = bytes.clone();
        bad[7 + 16] = bits;
        assert_eq!(
            Snapshot::decode(&bad).is_ok(),
            bits <= 0b1111,
            "bits {bits}"
        );
    }
}

#[test]
fn a_snapshot_carries_the_jetpack_and_dash_and_refuses_moves_that_are_no_move() {
    let mut p = player(2);
    p.moves = MOVE_JETTING | MOVE_DASHING;
    p.fuel_q = 201;
    p.dash_q = 77;
    let snap = Snapshot {
        tick: 1,
        players: vec![p],
        balloons: vec![],
    };
    let bytes = snap.encode().unwrap();
    assert_eq!(Snapshot::decode(&bytes), Ok(snap.clone()));
    // After the statuses come the moves, the fuel and the wait for the dash, in that order.
    assert_eq!(bytes[7 + 17], 0b11);
    assert_eq!(bytes[7 + 18], 201);
    assert_eq!(bytes[7 + 19], 77);
    assert_eq!(bytes.len(), SNAPSHOT_HEADER_BYTES + PLAYER_STATE_BYTES);
    for bits in 0..=255u8 {
        let mut bad = bytes.clone();
        bad[7 + 17] = bits;
        assert_eq!(Snapshot::decode(&bad).is_ok(), bits <= 0b11, "bits {bits}");
    }
}

#[test]
fn the_button_and_move_bits_are_one_bit_each_and_none_is_shared() {
    let buttons = [
        BUTTON_JUMP,
        BUTTON_JET,
        BUTTON_DASH_FORWARD,
        BUTTON_DASH_BACK,
        BUTTON_DASH_LEFT,
        BUTTON_DASH_RIGHT,
    ];
    let mut seen = 0u8;
    for b in buttons {
        assert_eq!(b.count_ones(), 1);
        assert_eq!(seen & b, 0, "bit {b} is used twice");
        seen |= b;
    }
    assert_eq!(buttons, [1, 2, 4, 8, 16, 32]);
    assert_eq!((MOVE_JETTING, MOVE_DASHING), (1, 2));
}

#[test]
fn an_input_command_carries_every_button_bit_it_is_given() {
    for buttons in [
        0u8,
        BUTTON_JET | BUTTON_JUMP,
        BUTTON_DASH_LEFT,
        0b0011_1111,
        255,
    ] {
        let cmd = Command::Input {
            forward: -127,
            strafe: 127,
            yaw_q: 4242,
            buttons,
        };
        let bytes = cmd.encode();
        assert_eq!(*bytes.last().unwrap(), buttons);
        assert_eq!(Command::decode(&bytes), Ok(cmd));
    }
}

#[test]
fn a_way_of_killing_that_does_not_exist_is_refused_and_each_that_does_is_carried() {
    let good = Command::Throw {
        slot: 0,
        burst: BurstClass::PLAIN,
        harm: Harm::PLAIN,
        recipe: recipe(1),
        dir: [0, 1, 0],
        power: 1,
    }
    .encode();
    // How it kills is the 7th byte, after the tag, the slot, the state, the kind, the damage and the volatility.
    for death in 0..=255u8 {
        let mut bytes = good.clone();
        bytes[6] = death;
        let got = Command::decode(&bytes);
        if death < DEATH_KINDS {
            let Ok(Command::Throw { harm, .. }) = got else {
                panic!("death {death} should be carried");
            };
            assert_eq!(harm.death, death);
        } else {
            assert_eq!(got, Err(DecodeError::BadValue("status kind or death")));
        }
    }
}

#[test]
fn the_ways_of_dying_are_numbered_from_none_to_suffocated() {
    assert_eq!(
        [
            DEATH_NONE,
            DEATH_SOAKED,
            DEATH_MELTED,
            DEATH_BURNED,
            DEATH_BLOWN,
            DEATH_SUFFOCATED
        ],
        [0, 1, 2, 3, 4, 5]
    );
    assert_eq!(DEATH_KINDS, 6);
}

#[test]
fn a_snapshot_carries_how_a_player_was_knocked_out_and_refuses_a_way_that_is_not_one() {
    let mut p = player(2);
    p.hp = 0;
    p.death = DEATH_MELTED;
    let snap = Snapshot {
        tick: 1,
        players: vec![p],
        balloons: vec![],
    };
    let bytes = snap.encode().unwrap();
    assert_eq!(Snapshot::decode(&bytes), Ok(snap.clone()));
    // The way is the last byte of the player, after the wait for the dash.
    assert_eq!(bytes[7 + 20], DEATH_MELTED);
    for death in 0..=255u8 {
        let mut bad = bytes.clone();
        bad[7 + 20] = death;
        assert_eq!(
            Snapshot::decode(&bad).is_ok(),
            death < DEATH_KINDS,
            "death {death}"
        );
    }
}
