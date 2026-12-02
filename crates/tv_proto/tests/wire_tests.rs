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
    q_to_yaw, yaw_to_q, BurstClass, DecodeError, BURST_KINDS, BURST_KIND_FIRST, BURST_STATES,
    BUTTON_JUMP, MAX_BALLOONS_PER_SNAPSHOT, MAX_CHAMBERS, MAX_PAYLOAD_BYTES, MAX_PLAYERS,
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
    // zero chambers (after the tag come the slot, the state and the kind)
    assert!(Command::decode(&[0x10, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0]).is_err());
    // five chambers
    assert!(matches!(
        Command::decode(&[0x10, 0, 0, 0, 5]),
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
