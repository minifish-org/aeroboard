//! The lobby and consent controls share the same NSH widgets as the board.
use super::*;
use aeroboard::pairing::Peer;
use std::collections::BTreeMap;

fn secondary(name: &str, press: impl Fn() + 'static) -> View {
    button(name, press)
        .w_full()
        .h(px(46.))
        .rounded(px(12.))
        .hover(|s| s.bg(rgb(0xeeeae1)))
        .child(label(name, 16., TEAL, FontWeight::SEMIBOLD))
}

pub(super) fn fork(ui: Ui, w: f32) -> View {
    let message = "Play this position against Medium AI in a separate game. Your shared match stays saved and the two games can’t merge.";
    view()
        .w(px(w))
        .items_center()
        .gap(px(18.))
        .child(icon(Icon::Chip, TEAL, 44.))
        .child(title("Continue with AI?", 26.))
        .child(label(message, 16., MUTED, FontWeight::NORMAL).text_center())
        .child(action("Create AI copy", Icon::Chip, true, move || {
            ui.go(Command::Branch)
        }))
        .child(secondary("Cancel", move || ui.back()))
}

// Target only full service identifiers. If even the short random suffixes
// collide, asking one person to refresh is safer than guessing which to dial.
fn choices(players: &[Peer]) -> BTreeMap<String, Option<Peer>> {
    let mut list = BTreeMap::new();
    for &peer in players {
        list.entry(peer.label())
            .and_modify(|slot| *slot = None)
            .or_insert(Some(peer));
    }
    list
}

fn browsing(ui: Ui, me: Peer, players: &[Peer]) -> View {
    let own = me.label();
    let card = view()
        .w_full()
        .items_center()
        .p(px(22.))
        .gap(px(8.))
        .rounded(px(22.))
        .bg(rgb(MINT))
        .child(icon(Icon::Nearby, TEAL, 44.))
        .child(label("Your nearby name", 14., TEAL, FontWeight::SEMIBOLD))
        .child(
            view()
                .accessible(true)
                .test_id("Nearby name")
                .label(own.clone())
                .child(title(&own, 27.)),
        );
    let rows = choices(players).into_iter().map(|(name, peer)| {
        let Some(peer) = peer else {
            return view().child(note(format!(
                "Two players share {name}. Ask one to tap Search again for a new name."
            )));
        };
        button(&format!("Invite {name}"), move || {
            ui.send(Command::Invite(peer))
        })
        .flex_row()
        .w_full()
        .h(px(60.))
        .px(px(16.))
        .justify_between()
        .rounded(px(14.))
        .bg(rgb(WHITE))
        .border_1()
        .border_color(rgb(LINE))
        .hover(|s| s.bg(rgb(MINT)))
        .child(title(name, 17.))
        .child(label("Invite", 16., TEAL, FontWeight::SEMIBOLD))
    });
    let list = view()
        .w_full()
        .gap(px(9.))
        .child(
            players
                .is_empty()
                .then(|| label("Looking for players…", 15., MUTED, FontWeight::MEDIUM)),
        )
        .children(rows);
    let help = "Turn on Wi-Fi, allow Local Network and open Nearby on both devices. Choose the name on the other screen.";
    view()
        .flex_1()
        .w_full()
        .gap(px(16.))
        .child(card)
        .child(label(help, 16., MUTED, FontWeight::NORMAL))
        .child(title("Players nearby", 19.))
        .child(scroll().flex_1().child(list))
        .child(secondary("Search again", move || {
            ui.send(Command::Reconnect)
        }))
}

fn verification(ui: Ui, code: &str, incoming: bool, confirmed: bool) -> View {
    if confirmed {
        return view().h(px(54.)).justify_center().child(label(
            "Waiting for the other player…",
            16.,
            TEAL,
            FontWeight::SEMIBOLD,
        ));
    }
    let compare = code.to_owned();
    let accept = if incoming {
        "Accept & verify"
    } else {
        "Codes match"
    };
    action(accept, Icon::Check, true, move || {
        ui.send(Command::Confirm(compare.clone()))
    })
}

pub(super) fn lobby(ui: Ui, w: f32, status: &Status, error: &str) -> View {
    let center = view().w_full().items_center().gap(px(16.));
    let content = match status {
        Status::Browsing { me, players } => browsing(ui, *me, players),
        Status::Contacting(peer) => center
            .child(title(format!("Contacting {}", peer.label()), 22.))
            .child(secondary("Cancel", move || ui.send(Command::Decline))),
        Status::Comparing {
            peer,
            code,
            incoming,
            confirmed,
        } => {
            let verb = if *incoming {
                "Invitation from"
            } else {
                "Inviting"
            };
            let cancel = if *incoming { "Decline" } else { "Cancel" };
            let help =
                "Compare all 12 characters on both screens in person. Decline if they differ.";
            let display = view()
                .w_full()
                .bg(rgb(MINT))
                .rounded(px(18.))
                .py(px(20.))
                .items_center()
                .accessible(true)
                .test_id("Pairing code")
                .label(code.clone())
                .child(label(code, 32., TEAL, FontWeight::BOLD).font_family("Menlo"));
            center
                .child(icon(Icon::Nearby, TEAL, 44.))
                .child(label(verb, 16., MUTED, FontWeight::MEDIUM))
                .child(title(peer.label(), 25.))
                .child(display)
                .child(label(help, 16., INK, FontWeight::NORMAL).text_center())
                .child(verification(ui, code, *incoming, *confirmed))
                .child(secondary(cancel, move || ui.send(Command::Decline)))
        }
        Status::Paused => center
            .child(icon(Icon::Nearby, TEAL, 44.))
            .child(title("Nearby paused", 25.))
            .child(note(error))
            .child(action("Try again", Icon::Replay, true, move || {
                ui.send(Command::Reconnect)
            })),
        _ => center.child(title("Checking the match…", 22.)),
    };
    view()
        .w(px(w))
        .flex_1()
        .py(px(10.))
        .gap(px(17.))
        .child(navbar(ui, "Nearby", false))
        .child(view().w_full().flex_1().justify_center().child(content))
}

#[test]
fn ambiguous_labels_are_never_invitable() {
    let peer = |suffix| {
        let service = format!("p1-0000000000000000abcd00{:034x}", suffix);
        Peer::parse(&service, false).unwrap()
    };
    let (a, b) = (peer(1), peer(2));
    assert_ne!(a, b);
    assert_eq!(a.label(), b.label());
    assert_eq!(choices(&[a, b])[&a.label()], None);
    assert_eq!(choices(&[b])[&b.label()], Some(b));
}

fn pair_button(name: &str, primary: bool, press: impl Fn() + 'static) -> View {
    let (fill, color) = if primary { (TEAL, WHITE) } else { (MINT, TEAL) };
    button(name, press)
        .flex_1()
        .h(px(50.))
        .rounded(px(14.))
        .bg(rgb(fill))
        .child(label(name, 15., color, FontWeight::SEMIBOLD))
}

pub(super) fn footer(ui: Ui, t: &Table, network: &Status) -> View {
    let row = view()
        .w_full()
        .flex_row()
        .h(px(52.))
        .gap(px(10.))
        .items_center()
        .justify_between();
    let receipt = || {
        label(
            format!(
                "Move {}  ·  {}",
                t.stamp.seq,
                hex::encode_upper(&t.stamp.digest[..3])
            ),
            14.,
            MUTED,
            FontWeight::MEDIUM,
        )
    };
    match network {
        Status::Connected(Phase::Offered) => row
            .child(pair_button("Decline", false, move || {
                ui.send(Command::DeclineRematch)
            }))
            .child(pair_button("Accept rematch", true, move || {
                ui.send(Command::Rematch)
            })),
        Status::Connected(Phase::Offering) => {
            row.justify_center()
                .child(label("Rematch requested…", 16., TEAL, FontWeight::MEDIUM))
        }
        Status::Connected(_) if t.board.finished() && !t.pending => {
            row.child(receipt())
                .child(pair_button("Rematch", true, move || {
                    ui.send(Command::Rematch)
                }))
        }
        Status::Connected(_) => row
            .child(label(
                if t.pending {
                    "Confirming move…"
                } else {
                    "Connected"
                },
                15.,
                TEAL,
                FontWeight::SEMIBOLD,
            ))
            .child(receipt()),
        Status::Paused if t.board.finished() && !t.pending => {
            row.child(receipt())
                .child(pair_button("Reconnect", true, move || {
                    ui.send(Command::Reconnect)
                }))
        }
        _ => {
            let paused = matches!(network, Status::Paused);
            row.child(pair_button(
                if paused {
                    "Reconnect"
                } else {
                    "Stop searching"
                },
                paused,
                move || {
                    ui.send(if paused {
                        Command::Reconnect
                    } else {
                        Command::Pause
                    })
                },
            ))
            .child((!t.board.finished()).then(|| {
                pair_button("Continue vs AI", false, move || {
                    ui.send(Command::Pause);
                    ui.panel.set(Panel::Fork);
                })
            }))
        }
    }
}
