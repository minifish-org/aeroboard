//! The second player for scripts/test-ios.sh nearby. Test coordination uses
//! the XCTest runner's own tmp folder to compare the two displayed codes.
//! Discovery, pairing, all actions and recovery use production code.
#![cfg(target_os = "macos")]
use aeroboard::{
    app::{self, Command},
    nearby::room::Status,
    protocol::Phase,
    rules::{Side, squares},
    store::Store,
};
use anyhow::{Context, Result, ensure};
use std::{
    fs,
    path::PathBuf,
    process::{Child, Command as Process},
    thread::sleep,
    time::{Duration, Instant, SystemTime},
};

fn container(sim: &str, bundle: &str) -> Result<Option<PathBuf>> {
    let output = Process::new("xcrun")
        .args(["simctl", "get_app_container", sim, bundle, "data"])
        .output()?;
    if !output.status.success() {
        return Ok(None);
    }
    Ok(Some(PathBuf::from(
        String::from_utf8(output.stdout)?.trim(),
    )))
}

fn runner_dir(sim: &str, start: SystemTime, test: &mut Child) -> Result<PathBuf> {
    for _ in 0..180 {
        ensure!(test.try_wait()?.is_none(), "XCTest stopped before pairing");
        if let Some(home) = container(sim, "org.minifish.aeroboard.uitests.xctrunner")? {
            let tmp = home.join("tmp");
            let marker = tmp.join("AeroBoard.ready");
            if let Ok(meta) = marker.metadata()
                && meta.modified()? >= start
            {
                let id = fs::read_to_string(marker)?;
                ensure!(id.len() == 36 && id.chars().all(|c| c.is_ascii_hexdigit() || c == '-'));
                return Ok(tmp.join(id));
            }
        }
        sleep(Duration::from_millis(450));
    }
    anyhow::bail!("No XCTest pairing marker")
}

fn opponent(sim: &str, start: SystemTime, test: &mut Child) -> Result<()> {
    let dir = runner_dir(sim, start, test)?;
    let publish = |name: &str, value: &str| -> Result<()> {
        let temp = dir.join("publishing");
        fs::write(&temp, value)?;
        fs::rename(temp, dir.join(name))?;
        Ok(())
    };
    let profile = tempfile::tempdir()?;
    let (tx, state) = app::launch(profile.path().into());
    tx.send(Command::Nearby)?;
    let mut mac_name = None;
    let mut invited = false;
    let mut declined = false;
    let mut accepted = false;
    let mut first = None;
    let mut played = None;
    let mut result = false;
    let mut was_connected = false;
    let mut interrupted = None;
    let mut recoveries = 0;
    let timer = Instant::now();
    while timer.elapsed() < Duration::from_secs(300) {
        ensure!(
            test.try_wait()?.is_none(),
            "XCTest stopped before the rematch"
        );
        sleep(Duration::from_millis(50));
        let screen = state.borrow().clone();
        match screen.nearby {
            Some(Status::Browsing { me, players }) => {
                if mac_name != Some(me) {
                    publish(if declined { "mac-again" } else { "mac" }, &me.label())?;
                    mac_name = Some(me);
                }
                if !invited && let Ok(name) = fs::read_to_string(dir.join("invite-me")) {
                    let mut choices = players.iter().filter(|p| p.label() == name);
                    if let Some(&peer) = choices.next() {
                        ensure!(choices.next().is_none(), "Ambiguous simulator name");
                        tx.send(Command::Invite(peer))?;
                        invited = true;
                    }
                }
            }
            Some(Status::Comparing {
                peer,
                code,
                incoming: true,
                confirmed: false,
            }) if declined && !accepted => {
                ensure!(
                    fs::read_to_string(dir.join("phone"))? == peer.label(),
                    "Unexpected peer"
                );
                if !dir.join("mac-code").exists() {
                    publish("mac-code", &code)?;
                }
                if let Ok(phone) = fs::read_to_string(dir.join("phone-code")) {
                    ensure!(code == phone, "Code mismatch");
                    tx.send(Command::Confirm(code))?;
                    accepted = true;
                }
            }
            Some(Status::Connected(phase)) => {
                let table = screen.table.context("Missing match")?;
                if !was_connected {
                    if let Some(expected) = interrupted.take() {
                        ensure!(table.stamp == expected, "Changed position on reconnect");
                        publish(&format!("restored-{recoveries}"), "yes")?;
                    }
                    println!(
                        "{:?} connected at move {}",
                        timer.elapsed(),
                        table.stamp.seq
                    );
                }
                was_connected = true;
                let original = *first.get_or_insert(table.stamp.id);
                if original != table.stamp.id && dir.join("leave").is_file() {
                    ensure!(recoveries == 3 && result, "Incomplete recovery test");
                    // All moves are already complete. Independently reopen
                    // the two isolated files and compare only public history.
                    let bundle = if std::env::var("AEROBOARD_UI").as_deref() == Ok("swiftui") {
                        "org.minifish.aeroboard.swiftui"
                    } else {
                        "org.minifish.aeroboard"
                    };
                    let home = container(sim, bundle)?.context("Simulator app")?;
                    let run = dir.file_name().unwrap().to_str().unwrap();
                    let phone = Store::new(home.join(format!("Library/Caches/test-{run}")));
                    let mac = Store::new(profile.path());
                    ensure!(
                        phone.load(original)?.history()? == mac.load(original)?.history()?,
                        "Different signed histories on disk"
                    );
                    println!("Both saved histories and confirmed digests match");
                    tx.send(Command::Home)?;
                    return Ok(());
                }
                if table.playable && played != Some(table.stamp) {
                    let i = squares(table.board.legal()).next().unwrap();
                    tx.send(Command::Place(table.stamp, i))?;
                    played = Some(table.stamp);
                }
                if table.board.finished() && !table.pending && !result {
                    let score = format!(
                        "Black {}   White {}",
                        table.board.score(Side::Black),
                        table.board.score(Side::White)
                    );
                    println!("{:?} {} actions, {score}", timer.elapsed(), table.stamp.seq);
                    publish("score", &score)?;
                    result = true;
                }
                if phase == Phase::Offered {
                    tx.send(Command::Rematch)?;
                }
            }
            Some(Status::Reconnecting) => {
                if was_connected {
                    let table = screen.table.context("Missing interrupted match")?;
                    ensure!(table.stamp.seq == 2, "Unexpected disconnect");
                    interrupted = Some(table.stamp);
                    recoveries += 1;
                    publish(&format!("away-{recoveries}"), "yes")?;
                    println!("{:?} reconnect started", timer.elapsed());
                }
                was_connected = false;
            }
            Some(Status::Paused) if invited && !declined && dir.join("declining").exists() => {
                ensure!(screen.table.is_none());
                println!("{:?} simulator declined the first invite", timer.elapsed());
                tx.send(Command::Nearby)?;
                declined = true;
            }
            Some(Status::Paused) => anyhow::bail!("Mac peer paused: {}", screen.note),
            _ => {}
        }
    }
    anyhow::bail!("Timed out waiting for simulator")
}

#[test]
#[ignore = "run with SIM_ID=<UDID> scripts/test-ios.sh nearby"]
fn simulator_against_mac() -> Result<()> {
    let sim = std::env::var("SIM_ID")?;
    let start = SystemTime::now();
    let mut test = Process::new("xcodebuild")
        .args([
            "test",
            "-quiet",
            "-project",
            "apple/UITests.xcodeproj",
            "-scheme",
            "UITests",
            "-only-testing:UITests/UITests/testNearby",
            "-destination",
            &format!("platform=iOS Simulator,id={sim}"),
            "-parallel-testing-enabled",
            "NO",
            "-test-timeouts-enabled",
            "YES",
            "-default-test-execution-time-allowance",
            "360",
            "-collect-test-diagnostics",
            "never",
            "-derivedDataPath",
            "target/apple/UITests",
        ])
        .spawn()?;
    let outcome = opponent(&sim, start, &mut test);
    if let Err(error) = &outcome {
        eprintln!("Mac player stopped: {error:#}");
    }
    let status = test.wait()?;
    outcome?;
    ensure!(status.success(), "Simulator test failed");
    Ok(())
}
