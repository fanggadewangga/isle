use std::fs;
use std::path::{Path, PathBuf};

use serde::Serialize;

const USER_LIBRARY_TARGETS: &[(&str, &str)] = &[
    ("Library/Application Support", "Application Support"),
    ("Library/Caches", "Caches"),
    ("Library/Preferences", "Preferences"),
    ("Library/Logs", "Logs"),
    ("Library/Saved Application State", "Saved State"),
];

#[derive(Debug, Clone, PartialEq, Eq, Serialize)]
#[serde(rename_all = "camelCase")]
pub struct CleanCandidate {
    pub path: String,
    pub category: String,
    pub byte_size: u64,
}

fn is_safe_identifier(value: &str) -> bool {
    let trimmed = value.trim();
    !trimmed.is_empty()
        && !trimmed.contains('/')
        && !trimmed.contains('\\')
        && !trimmed.contains("..")
}

fn compute_entry_size(path: &Path) -> u64 {
    let Ok(meta) = fs::symlink_metadata(path) else {
        return 0;
    };
    if meta.file_type().is_symlink() {
        return 0;
    }
    if meta.is_file() {
        return meta.len();
    }
    if !meta.is_dir() {
        return 0;
    }

    let mut total = 0u64;
    let mut stack: Vec<PathBuf> = vec![path.to_path_buf()];
    while let Some(dir) = stack.pop() {
        let Ok(entries) = fs::read_dir(&dir) else {
            continue;
        };
        for entry in entries.flatten() {
            let p = entry.path();
            let Ok(m) = fs::symlink_metadata(&p) else {
                continue;
            };
            if m.file_type().is_symlink() {
                continue;
            }
            if m.is_file() {
                total = total.saturating_add(m.len());
            } else if m.is_dir() {
                stack.push(p);
            }
        }
    }
    total
}

/// Scans only allowlisted `~/Library/*` directories for leftover files/folders belonging to
/// `bundle_id` or `app_name`. Never follows symlinks and never modifies the filesystem (dry-run).
pub fn scan_app_leftovers(home_dir: &Path, bundle_id: &str, app_name: &str) -> Vec<CleanCandidate> {
    let bundle_ok = is_safe_identifier(bundle_id);
    let name_ok = is_safe_identifier(app_name) && app_name.trim().len() >= 3;
    if !bundle_ok && !name_ok {
        return Vec::new();
    }

    let bundle_lower = bundle_id.trim().to_ascii_lowercase();
    let name_lower = app_name.trim().to_ascii_lowercase();

    let mut results = Vec::new();
    for (rel_dir, category) in USER_LIBRARY_TARGETS {
        let base = home_dir.join(rel_dir);
        let Ok(entries) = fs::read_dir(&base) else {
            continue;
        };
        for entry in entries.flatten() {
            let path = entry.path();
            let Ok(meta) = fs::symlink_metadata(&path) else {
                continue;
            };
            // Security invariant: never include symlinks in cleaner candidates.
            if meta.file_type().is_symlink() {
                continue;
            }
            let Some(fname) = path.file_name().and_then(|n| n.to_str()) else {
                continue;
            };
            let lower = fname.to_ascii_lowercase();

            let matches_bundle = bundle_ok
                && (lower == bundle_lower
                    || lower == format!("{bundle_lower}.plist")
                    || lower == format!("{bundle_lower}.savedstate"));
            let matches_name = name_ok && lower == name_lower;

            if matches_bundle || matches_name {
                results.push(CleanCandidate {
                    path: path.to_string_lossy().into_owned(),
                    category: (*category).to_string(),
                    byte_size: compute_entry_size(&path),
                });
            }
        }
    }

    results.sort_by(|a, b| b.byte_size.cmp(&a.byte_size).then(a.path.cmp(&b.path)));
    results
}

#[cfg(test)]
mod tests {
    use super::scan_app_leftovers;
    use std::fs;

    #[test]
    fn finds_matching_leftovers_and_skips_unrelated_and_symlinks() {
        let home = tempfile::tempdir().unwrap();
        let caches = home.path().join("Library/Caches");
        let prefs = home.path().join("Library/Preferences");
        fs::create_dir_all(caches.join("com.example.demo")).unwrap();
        fs::create_dir_all(&prefs).unwrap();

        fs::write(caches.join("com.example.demo/cache.bin"), vec![1u8; 2048]).unwrap();
        fs::write(prefs.join("com.example.demo.plist"), vec![2u8; 512]).unwrap();
        fs::write(prefs.join("com.apple.finder.plist"), vec![3u8; 512]).unwrap();

        #[cfg(unix)]
        {
            let outside = home.path().join("important.txt");
            fs::write(&outside, vec![9u8; 4096]).unwrap();
            std::os::unix::fs::symlink(&outside, caches.join("DemoApp")).unwrap();
        }

        let found = scan_app_leftovers(home.path(), "com.example.demo", "DemoApp");
        assert_eq!(found.len(), 2);
        assert_eq!(found[0].byte_size, 2048);
        assert_eq!(found[1].byte_size, 512);
        assert!(found.iter().all(|c| !c.path.contains("finder")));
    }

    #[test]
    fn rejects_path_traversal_identifiers() {
        let home = tempfile::tempdir().unwrap();
        assert!(scan_app_leftovers(home.path(), "../etc", "..").is_empty());
    }
}
