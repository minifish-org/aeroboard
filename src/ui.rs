use nsh_core::prelude::*;

#[component]
pub fn App() -> impl IntoElement {
    #[cfg(target_os = "macos")]
    {
        use nsh_core::{
            desktop::WindowAttributes,
            element::desktop::{OpenChange, quit, window as desktop_window},
        };
        let mut attributes = WindowAttributes::default();
        attributes.min_size = Some(Some(Size::new(px(370.0), px(575.0))));
        desktop_window()
            .id("match")
            .title("AeroBoard")
            .default_size(Size::new(px(548.), px(748.)))
            .attributes(attributes)
            .on_open_change(|change: &OpenChange| {
                if !change.open {
                    quit();
                }
            })
            .content(screen)
    }
    #[cfg(target_os = "ios")]
    screen()
}

mod art;
mod nearby;
use aeroboard::{
    ai::Level,
    app::{self, Command, Screen, Table},
    rules::{Side, coordinate},
    store::Library,
};
use aeroboard::{nearby::room::Status, protocol::Phase};
use art::{Icon, icon};
use crossbeam_channel::Sender;
use nsh_core::platform::Lifecycle;
use std::path::PathBuf;

const PAPER: u32 = 0xfaf7ef;
const INK: u32 = 0x15374a;
const TEAL: u32 = 0x006d68;
const MUTED: u32 = 0x536b72;
const MINT: u32 = 0xdceee6;
const WHITE: u32 = 0xfffef9;
const LINE: u32 = 0xd9dfd9;
const RUST: u32 = 0x9a470e;

#[derive(Clone, Copy, PartialEq, Eq)]
enum Panel {
    Main,
    Games,
    Help,
    Fork,
}

#[derive(Clone, Copy)]
struct Ui {
    tx: Stored<Sender<Command>>,
    state: Signal<Screen>,
    panel: Signal<Panel>,
    level: Signal<Level>,
    focus: Signal<Option<u8>>,
}

impl Ui {
    fn send(self, cmd: Command) {
        self.tx.with(|tx| {
            let _ = tx.send(cmd);
        });
    }
    fn go(self, cmd: Command) {
        self.panel.set(Panel::Main);
        self.focus.set(None);
        self.send(cmd);
    }
    fn back(self) {
        if self.panel.get_untracked() != Panel::Main {
            self.panel.set(Panel::Main)
        } else {
            self.go(Command::Home)
        }
    }
}

fn save_path() -> PathBuf {
    #[cfg(debug_assertions)]
    if let Some(path) = std::env::var_os("AEROBOARD_SAVES") {
        return std::env::home_dir().expect("Apple home").join(path);
    }
    std::env::home_dir()
        .expect("An Apple app has a home directory")
        .join("Library/Application Support/org.minifish.aeroboard/Matches")
}

fn screen() -> impl IntoElement {
    let (tx, mut updates) = app::launch(save_path());
    let ui = Ui {
        tx: stored(tx.clone()),
        state: signal(Screen::default()),
        panel: signal(Panel::Main),
        level: signal(Level::Medium),
        focus: signal(None),
    };
    cleanup(move || {
        let _ = tx.send(Command::Stop);
    });
    // NSH polls this future on its UI executor when the worker publishes.
    // No display link, polling timer or background write touches a signal.
    spawn(async move {
        while updates.changed().await.is_ok() {
            let next = updates.borrow_and_update().clone();
            if !ui.state.try_set(next) {
                break;
            }
        }
    });
    let paused = computed(|| lifecycle() == Lifecycle::Background);
    effect(move || ui.send(Command::Suspend(paused.get())));
    #[cfg(target_os = "macos")]
    keys(ui);
    view()
        .flex_1()
        .items_center()
        .justify_center()
        .bg(rgb(PAPER))
        .pt(|| safe_area().top)
        .pb(|| safe_area().bottom)
        .pl(|| safe_area().left)
        .pr(|| safe_area().right)
        .child(dynamic(move || {
            let state = ui.state.get();
            let area = safe_area();
            let size = window();
            let w = (size.width.0 - area.left.0 - area.right.0).max(290.);
            let h = (size.height.0 - area.top.0 - area.bottom.0).max(445.);
            let content = (w - 40.).min(480.);
            let panel = match ui.panel.get() {
                Panel::Help => instructions(ui, content),
                Panel::Games => games(ui, content, &state.library),
                Panel::Fork => nearby::fork(ui, content),
                Panel::Main => match (&state.table, &state.nearby) {
                    (Some(t), network) => table(ui, w, h, t, &state.note, network.as_ref()),
                    (None, Some(status)) => nearby::lobby(ui, content, status, &state.note),
                    (None, None) => home(ui, content, h, &state),
                },
            };
            view()
                .w(px(w))
                .h(px(h))
                .items_center()
                .justify_center()
                .child(panel)
        }))
}

fn label(value: impl Into<String>, size: f32, color: u32, weight: FontWeight) -> Text {
    text(value.into())
        .text_size(px(size))
        .font_weight(weight)
        .text_color(rgb(color))
}
fn title(value: impl Into<String>, size: f32) -> Text {
    label(value, size, INK, FontWeight::BOLD).letter_spacing(px(-0.5))
}
fn note(value: impl Into<String>) -> Text {
    label(value, 14., RUST, FontWeight::MEDIUM)
        .text_center()
        .role(AccessibilityRole::Alert)
}

fn button(name: &str, action: impl Fn() + 'static) -> View {
    view()
        .accessible(true)
        .label(name.to_owned())
        .role(AccessibilityRole::Button)
        .test_id(name)
        .focusable(true)
        .cursor_pointer()
        .on_press(action)
        .items_center()
        .justify_center()
        .flex_shrink_0()
        .active(|s| s.opacity(0.7))
}

fn tool(name: &str, kind: Icon, action: impl Fn() + 'static) -> View {
    button(name, action)
        .w(px(44.))
        .h(px(44.))
        .rounded(px(22.))
        .hover(|s| s.bg(rgb(MINT)))
        .child(icon(kind, TEAL, 22.))
}

fn action(name: &str, kind: Icon, primary: bool, press: impl Fn() + 'static) -> View {
    let (fill, color, hover) = if primary {
        (TEAL, WHITE, 0x005c58)
    } else {
        (MINT, 0x075753, 0xcce3db)
    };
    button(name, press)
        .h(px(54.))
        .w_full()
        .flex_row()
        .gap(px(11.))
        .rounded(px(15.))
        .bg(rgb(fill))
        .hover(move |s| s.bg(rgb(hover)))
        .child(icon(kind, color, 22.))
        .child(label(name, 18., color, FontWeight::SEMIBOLD))
}

fn navbar(ui: Ui, name: &str, help: bool) -> View {
    view()
        .w_full()
        .h(px(46.))
        .flex_shrink_0()
        .flex_row()
        .items_center()
        .justify_between()
        .child(tool("Back", Icon::Back, move || ui.back()))
        .child(title(name, 21.))
        .child(if help {
            tool("How to play", Icon::Book, move || ui.panel.set(Panel::Help))
        } else {
            view().w(px(44.))
        })
}

fn home(ui: Ui, w: f32, h: f32, state: &Screen) -> View {
    let has_saves = !state.library.entries.is_empty();
    let warning = if !state.note.is_empty() {
        Some(state.note.as_str())
    } else if state.library.damaged > 0 {
        Some("Unreadable saves were left untouched.")
    } else {
        None
    };
    let compact = h < 680.;
    let gap = if compact { 10. } else { 15. };
    let h_art = (h
        - 310.
        - gap * 5.
        - if has_saves { 58. } else { 0. }
        - if warning.is_some() { 46. } else { 0. })
    .clamp(74., w * 0.70);
    let chosen = ui.level.get();
    let header = view()
        .w_full()
        .h(px(46.))
        .flex_row()
        .items_center()
        .justify_between()
        .child(
            view()
                .flex_row()
                .items_center()
                .gap(px(8.))
                .child(icon(Icon::Plane, TEAL, 27.))
                .child(title("AeroBoard", 23.)),
        )
        .child(tool("How to play", Icon::Book, move || {
            ui.panel.set(Panel::Help)
        }));
    let levels = view()
        .flex_row()
        .w_full()
        .h(px(50.))
        .bg(rgb(0xecece4))
        .p(px(4.))
        .rounded(px(14.))
        .children([Level::Easy, Level::Medium, Level::Hard].map(|level| {
            let active = level == chosen;
            let bg = if active { WHITE } else { 0xecece4 };
            let item = button(level.label(), move || ui.level.set(level))
                .label(format!(
                    "{} difficulty{}",
                    level.label(),
                    if active { ", selected" } else { "" }
                ))
                .flex_1()
                .flex_row()
                .gap(px(5.))
                .rounded(px(11.))
                .bg(rgb(bg))
                .hover(|s| s.bg(rgb(0xf7f6ee)))
                .child(active.then(|| icon(Icon::Check, TEAL, 16.)))
                .child(label(
                    level.label(),
                    15.,
                    if active { TEAL } else { MUTED },
                    FontWeight::SEMIBOLD,
                ));
            if active { item.shadow_sm() } else { item }
        }));
    view()
        .w(px(w))
        .items_center()
        .gap(px(gap))
        .child(header)
        .child(
            view()
                .w_full()
                .rounded(px(24.))
                .overflow_hidden()
                .child(art::poster(w, h_art)),
        )
        .child(
            view()
                .w_full()
                .gap(px(3.))
                .child(title("Reversi", if compact { 34. } else { 40. }))
                .child(label(
                    "Trap a line of discs to flip them.",
                    16.,
                    MUTED,
                    FontWeight::MEDIUM,
                )),
        )
        .child(action("Nearby", Icon::Nearby, true, move || {
            ui.go(Command::Nearby)
        }))
        .child(view().w_full().gap(px(10.)).child(levels).child(action(
            "Play AI",
            Icon::Chip,
            false,
            move || ui.go(Command::New(chosen)),
        )))
        .child(has_saves.then(|| {
            let last = &state.library.entries[0];
            let what = last.level.map_or("Nearby", |l| l.label());
            button("Resume", move || ui.panel.set(Panel::Games))
                .w_full()
                .h(px(48.))
                .flex_row()
                .gap(px(9.))
                .rounded(px(12.))
                .hover(|s| s.bg(rgb(0xefece3)))
                .child(icon(Icon::Resume, TEAL, 17.))
                .child(label("Resume", 17., TEAL, FontWeight::SEMIBOLD))
                .child(label(
                    format!("{}  ·  {}–{}", what, last.scores.0, last.scores.1),
                    15.,
                    MUTED,
                    FontWeight::MEDIUM,
                ))
        }))
        .child(warning.map(note))
}

fn instructions(ui: Ui, w: f32) -> View {
    use Side::{Black, White};
    let example = view()
        .items_center()
        .flex_row()
        .justify_center()
        .gap(px(7.))
        .p(px(14.))
        .bg(rgb(0x21795a))
        .rounded(px(16.))
        .accessible(true)
        .label("Two white discs trapped between two black discs.")
        .children([Black, White, White, Black].map(|side| art::token(side, 42.)));
    let sections = [
        (
            "Black opens",
            "Place a disc on a gold ring. Trap at least one opposing disc between your new disc and another of yours.",
        ),
        (
            "Flip every line",
            "All trapped discs flip to your color, horizontally, vertically and diagonally. The gold dot marks the last disc placed.",
        ),
        (
            "Finish ahead",
            "If you have no legal move, you pass automatically. When neither side can move, the player with more discs wins. Equal scores are a draw.",
        ),
        (
            "Play nearby",
            "Turn on Wi-Fi and open Nearby together. Choose the name on the other screen. Confirm only if both codes match in full.",
        ),
    ];
    let instructions = view()
        .gap(px(22.))
        .pb(px(20.))
        .child(example)
        .children(sections.map(|(heading, body)| {
            view().gap(px(6.)).child(title(heading, 19.)).child(label(
                body,
                16.,
                MUTED,
                FontWeight::NORMAL,
            ))
        }))
        .child(cfg!(target_os = "macos").then(|| {
            label(
                "Use the arrow keys to select a square and Return to play. Escape goes back.",
                15.,
                TEAL,
                FontWeight::MEDIUM,
            )
        }));
    view()
        .w(px(w))
        .flex_1()
        .py(px(10.))
        .gap(px(16.))
        .child(navbar(ui, "How to play", false))
        .child(scroll().flex_1().child(instructions))
}

fn games(ui: Ui, w: f32, library: &Library) -> View {
    view()
        .w(px(w))
        .flex_1()
        .py(px(10.))
        .gap(px(14.))
        .child(navbar(ui, "Resume", false))
        .child((library.damaged > 0).then(|| note("Unreadable saves were left untouched.")))
        .child(
            scroll()
                .flex_1()
                .child(
                    view()
                        .w_full()
                        .gap(px(10.))
                        .children(library.entries.iter().map(|entry| {
                            let id = entry.id;
                            let name = match entry.level {
                                Some(level) => format!(
                                    "{} AI{}",
                                    level.label(),
                                    if entry.branch { " · Local copy" } else { "" }
                                ),
                                None => "Nearby".to_string(),
                            };
                            let info = format!(
                                "{} · {} · {}",
                                entry.us.label(),
                                if entry.finished {
                                    "Final".into()
                                } else {
                                    format!("Turn {}", entry.seq + 1)
                                },
                                hex::encode_upper(&id[..2])
                            );
                            let scores = format!("{}–{}", entry.scores.0, entry.scores.1);
                            button(&format!("{name}, {info}, {scores}"), move || {
                                ui.go(Command::Resume(id))
                            })
                            .flex_row()
                            .gap(px(12.))
                            .w_full()
                            .bg(rgb(WHITE))
                            .p(px(15.))
                            .rounded(px(16.))
                            .border_1()
                            .border_color(rgb(LINE))
                            .hover(|s| s.bg(rgb(MINT)))
                            .child(
                                view()
                                    .flex_1()
                                    .gap(px(4.))
                                    .child(title(name, 17.))
                                    .child(label(info, 13., MUTED, FontWeight::MEDIUM)),
                            )
                            .child(title(scores, 21.))
                            .child(icon(Icon::Right, TEAL, 18.))
                        })),
                ),
        )
}

fn score(t: &Table, side: Side) -> View {
    let name = if t.us == side {
        "You".to_owned()
    } else {
        t.level
            .map_or_else(|| "Nearby".to_owned(), |l| format!("{} AI", l.label()))
    };
    let active = t.board.turn() == side && !t.board.finished();
    let count = t.board.score(side);
    view()
        .flex_1()
        .h(px(72.))
        .flex_row()
        .items_center()
        .px(px(9.))
        .gap(px(5.))
        .bg(rgb(if active { MINT } else { WHITE }))
        .border_1()
        .border_color(rgb(if active { TEAL } else { LINE }))
        .rounded(px(15.))
        .accessible(true)
        .label(format!("{name}, {}, {count} discs", side.label()))
        .child(art::token(side, 28.))
        .child(
            view()
                .flex_1()
                .gap(px(2.))
                .child(
                    label(name, 14., INK, FontWeight::SEMIBOLD)
                        .whitespace_nowrap()
                        .shrink_to_fit(0.8),
                )
                .child(label(side.label(), 13., MUTED, FontWeight::MEDIUM)),
        )
        .child(title(count.to_string(), 26.))
}

fn status(t: &Table) -> (String, String) {
    let b = t.board;
    if b.finished() {
        let verdict = match b.score(t.us).cmp(&b.score(t.us.other())) {
            std::cmp::Ordering::Equal => "Draw",
            std::cmp::Ordering::Greater => "You win",
            std::cmp::Ordering::Less => "You lose",
        };
        return (
            verdict.into(),
            format!(
                "Final score  ·  Black {}   White {}",
                b.score(Side::Black),
                b.score(Side::White)
            ),
        );
    }
    let turn = if b.turn() == t.us {
        "Your turn"
    } else if t.level.is_some() {
        "AI is thinking…"
    } else {
        "Opponent’s turn"
    };
    let last = t
        .last
        .map(|(side, i)| format!("{} played {}", side.label(), coordinate(i)));
    let info = if let Some(side) = t.passed {
        format!("{} had no move and passed", side.label())
    } else {
        last.unwrap_or_else(|| {
            if t.us == Side::Black {
                "Choose a gold ring to play".into()
            } else {
                "Black plays first".into()
            }
        })
    };
    (turn.to_string(), info)
}

fn table_status(t: &Table, error: &str, network: Option<&Status>) -> (String, String) {
    match network {
        Some(Status::Paused) if t.board.finished() && !t.pending => {
            // A peer leaving the results screen cannot undo an agreed score.
            let (result, mut detail) = status(t);
            if !error.is_empty() {
                detail.push('\n');
                detail.push_str(error);
            }
            (result, detail)
        }
        Some(Status::Paused) => ("Game paused".to_string(), error.to_owned()),
        Some(Status::Reconnecting) => (
            "Reconnecting…".into(),
            format!(
                "Open game {} on both devices.",
                hex::encode_upper(&t.stamp.id[..2])
            ),
        ),
        Some(Status::Synchronizing) => (
            "Checking moves…".into(),
            "Comparing both saved games.".into(),
        ),
        Some(Status::Connected(Phase::Offered)) => (
            "Rematch?".into(),
            "Your opponent wants to play again.".into(),
        ),
        Some(Status::Connected(_)) if t.board.finished() && t.pending => (
            "Confirming score…".into(),
            "Waiting for the other player.".into(),
        ),
        _ => status(t),
    }
}

#[test]
fn disconnect_preserves_only_an_agreed_final_score() {
    use aeroboard::{game::Stamp, rules::Board};
    let mut table = Table {
        us: Side::Black,
        level: None,
        stamp: Stamp {
            id: [1; 16],
            seq: 60,
            digest: [0; 32],
        },
        board: Board::from_bits(u64::MAX, 0, Side::Black).unwrap(),
        last: None,
        passed: None,
        playable: false,
        pending: true,
    };
    let left = "Player left the game";
    let paused = Some(&Status::Paused);
    assert_eq!(table_status(&table, left, paused).0, "Game paused");
    table.pending = false;
    let (result, detail) = table_status(&table, left, paused);
    assert_eq!(result, "You win");
    assert!(detail.contains("Black 64") && detail.contains(left));
}

fn table(ui: Ui, w: f32, h: f32, t: &Table, error: &str, network: Option<&Status>) -> View {
    let gap = if h < 685. { 9. } else { 15. };
    let reserve = if matches!(network, Some(Status::Paused)) && !error.is_empty() {
        42.
    } else {
        0.
    };
    let edge = (w - 20.)
        .min(h - 237. - 4. * gap - reserve)
        .clamp(220., 610.)
        .floor();
    let width = (w - 32.).min(edge.max(345.));
    let (turn, detail) = table_status(t, error, network);
    let b = t.board;
    let stamp = t.stamp;
    let (rim, s) = art::board_size(edge);
    let last = t.last.map(|(_, i)| i);
    let legal = b.legal();
    let playable = t.playable;
    let targets = view()
        .absolute()
        .left(px(rim))
        .top(px(rim))
        .w(px(8. * s))
        .h(px(8. * s))
        .children((0..8).map(|r| {
            view()
                .flex_row()
                .w_full()
                .h(px(s))
                .children((0..8).map(move |c| {
                    let i = r * 8 + c;
                    let can_play = playable && legal & (1 << i) != 0;
                    let desc = match b.at(i) {
                        Some(side) if last == Some(i) => format!("{}, last move", side.label()),
                        Some(side) => side.label().to_owned(),
                        None if can_play => "legal move".into(),
                        None => "empty".into(),
                    };
                    let square = view()
                        .w(px(s))
                        .h(px(s))
                        .accessible(true)
                        .test_id(&coordinate(i))
                        .label(format!("{}, {desc}", coordinate(i)));
                    if can_play {
                        square
                            .role(AccessibilityRole::Button)
                            .focusable(true)
                            .cursor_pointer()
                            .hover(|style| style.bg(rgba(0xffef9444)))
                            .active(|style| style.bg(rgba(0xffef9477)))
                            .on_press(move || {
                                ui.focus.set(None);
                                ui.send(Command::Place(stamp, i));
                            })
                    } else {
                        square.role(AccessibilityRole::Text)
                    }
                }))
        }));
    let surface = view()
        .relative()
        .w(px(edge))
        .h(px(edge))
        .flex_shrink_0()
        .child(
            canvas(move || art::board(edge, b, last, playable, ui.focus.get()))
                .w_full()
                .h_full()
                .accessible(false),
        )
        .child(targets);
    let footer = if let Some(network) = network {
        nearby::footer(ui, t, network)
    } else if !error.is_empty() {
        view().child(note(error))
    } else if b.finished() {
        action("Rematch", Icon::Replay, true, move || {
            ui.go(Command::Rematch)
        })
    } else {
        let count = legal.count_ones();
        let plural = if count == 1 { "" } else { "s" };
        view()
            .w_full()
            .h(px(48.))
            .flex_row()
            .justify_between()
            .items_center()
            .px(px(4.))
            .child(label(
                if playable {
                    format!("{count} legal move{plural}")
                } else {
                    format!("Move {}", stamp.seq)
                },
                14.,
                MUTED,
                FontWeight::MEDIUM,
            ))
            .child(
                button("New game", move || ui.go(Command::Rematch))
                    .h(px(44.))
                    .flex_row()
                    .gap(px(6.))
                    .px(px(6.))
                    .child(icon(Icon::Replay, TEAL, 17.))
                    .child(label("New game", 15., TEAL, FontWeight::SEMIBOLD)),
            )
    };
    view()
        .w_full()
        .items_center()
        .gap(px(gap))
        .child(view().w(px(width)).child(navbar(ui, "Reversi", true)))
        .child(
            view()
                .w(px(width))
                .flex_row()
                .gap(px(10.))
                .child(score(t, Side::Black))
                .child(score(t, Side::White)),
        )
        .child(
            view()
                .items_center()
                .gap(px(3.))
                .accessible(true)
                .role(AccessibilityRole::Status)
                .test_id("Game status")
                .label(format!("{turn}. {detail}"))
                .child(title(turn, 24.))
                .w(px(width))
                .child(label(detail, 15., MUTED, FontWeight::MEDIUM).text_center()),
        )
        .child(surface)
        .child(view().w(px(width)).child(footer))
}

#[cfg(target_os = "macos")]
fn keys(ui: Ui) {
    use aeroboard::rules::squares;
    on_key("escape", move |_| ui.back());
    on_key("cmd+n", move |_| {
        ui.go(Command::New(ui.level.get_untracked()))
    });
    on_key("cmd+r", move |_| {
        if ui.state.get_untracked().table.is_some() {
            ui.go(Command::Rematch);
        }
    });
    for (key, dx, dy) in [
        ("left", -1, 0),
        ("right", 1, 0),
        ("up", 0, -1),
        ("down", 0, 1),
    ] {
        on_key(key, move |_| {
            if ui.panel.get_untracked() != Panel::Main {
                return;
            }
            let Some(table) = ui.state.get_untracked().table else {
                return;
            };
            if !table.playable {
                return;
            }
            let next = if let Some(i) = ui.focus.get_untracked() {
                let col = (i as i32 % 8 + dx).clamp(0, 7);
                let row = (i as i32 / 8 + dy).clamp(0, 7);
                Some((row * 8 + col) as u8)
            } else {
                squares(table.board.legal()).next()
            };
            ui.focus.set(next);
        });
    }
    on_key("enter", move |_| {
        if ui.panel.get_untracked() != Panel::Main {
            return;
        }
        if let Some(t) = ui.state.get_untracked().table {
            if t.playable
                && let Some(i) = ui
                    .focus
                    .get_untracked()
                    .or_else(|| squares(t.board.legal()).next())
            {
                ui.focus.set(None);
                ui.send(Command::Place(t.stamp, i));
            }
        } else if ui.state.get_untracked().nearby.is_none() {
            ui.go(Command::New(ui.level.get_untracked()));
        }
    });
}
