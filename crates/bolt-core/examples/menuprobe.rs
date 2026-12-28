//! Reads the shell's right-click entries for one path several times and prints how long each read took and
//! which entries came back, to see entries that only turn up on a later read. Read-only: nothing is chosen.
//! Usage: menuprobe PATH [ROUNDS] [GAP_MS]
use std::path::PathBuf;
use std::sync::mpsc;
use std::time::{Duration, Instant};

fn main() {
    let mut args = std::env::args().skip(1);
    let path = PathBuf::from(args.next().expect("menuprobe PATH [ROUNDS] [GAP_MS]"));
    let rounds: usize = args.next().and_then(|a| a.parse().ok()).unwrap_or(4);
    let gap: u64 = args.next().and_then(|a| a.parse().ok()).unwrap_or(1500);
    let mut before: Vec<String> = Vec::new();
    for round in 1..=rounds {
        let (tx, rx) = mpsc::channel();
        let started = Instant::now();
        bolt_core::menu::query(
            0,
            vec![path.clone()],
            false,
            move |items, chooser| {
                let labels: Vec<String> = items.iter().filter(|i| !i.separator).map(|i| i.label.clone()).collect();
                let _ = tx.send(labels);
                drop(chooser);
            },
            |_| {},
        );
        let labels = rx.recv_timeout(Duration::from_secs(60)).unwrap_or_default();
        let new: Vec<&String> = labels.iter().filter(|l| !before.contains(l)).collect();
        let gone: Vec<&String> = before.iter().filter(|l| !labels.contains(l)).collect();
        println!(
            "round {round}: {} entries in {} ms; new {:?}; gone {:?}",
            labels.len(),
            started.elapsed().as_millis(),
            new,
            gone
        );
        before = labels;
        std::thread::sleep(Duration::from_millis(gap));
    }
}
