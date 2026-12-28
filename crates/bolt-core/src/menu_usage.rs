//! Which entries of other apps the user picks from the right-click menu, so the ones they use can be shown
//! in the first menu instead of under "More options". One line per entry, "count<TAB>label", in the
//! settings folder; it never leaves the PC. Reading and writing touch the disk: not for the UI thread.

use std::path::PathBuf;

/// Entries kept at most; the least used are forgotten first.
const KEEP: usize = 200;

fn file() -> Option<PathBuf> {
    Some(crate::pins::config_dir()?.join("menu-usage.txt"))
}

pub fn parse(text: &str) -> Vec<(String, u32)> {
    text.lines()
        .filter_map(|line| {
            let (count, label) = line.split_once('\t')?;
            let label = label.trim();
            (!label.is_empty()).then(|| Some((label.to_string(), count.trim().parse().ok()?)))?
        })
        .collect()
}

pub fn serialize(usage: &[(String, u32)]) -> String {
    usage
        .iter()
        .map(|(label, count)| format!("{count}\t{label}\n"))
        .collect()
}

/// One more pick of `label`; the list stays sorted most used first and at most [`KEEP`] long.
pub fn bumped(mut usage: Vec<(String, u32)>, label: &str) -> Vec<(String, u32)> {
    match usage.iter_mut().find(|(known, _)| known == label) {
        Some((_, count)) => *count = count.saturating_add(1),
        None => usage.push((label.to_string(), 1)),
    }
    usage.sort_by_key(|entry| std::cmp::Reverse(entry.1));
    usage.truncate(KEEP);
    usage
}

pub fn load() -> Vec<(String, u32)> {
    file()
        .and_then(|f| std::fs::read_to_string(f).ok())
        .map(|t| parse(&t))
        .unwrap_or_default()
}

/// Records one pick of `label`.
pub fn record(label: &str) {
    let Some(file) = file() else { return };
    let usage = bumped(load(), label);
    if let Some(dir) = file.parent() {
        let _ = std::fs::create_dir_all(dir);
    }
    let _ = std::fs::write(file, serialize(&usage));
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn picks_are_counted_sorted_and_survive_the_file() {
        let usage = bumped(bumped(bumped(Vec::new(), "Open with Code"), "7-Zip"), "Open with Code");
        assert_eq!(usage, vec![("Open with Code".to_string(), 2), ("7-Zip".to_string(), 1)]);
        assert_eq!(parse(&serialize(&usage)), usage);
        // Lines that are not "count<TAB>label" are ignored.
        assert_eq!(parse("x\tA\n3\n\n2\t\n4\tB\n"), vec![("B".to_string(), 4)]);
    }
}
