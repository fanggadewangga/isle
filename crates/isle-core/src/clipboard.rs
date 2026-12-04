use std::fs;
use std::path::{Path, PathBuf};
use std::sync::Mutex;
use std::time::{SystemTime, UNIX_EPOCH};

use rusqlite::{params, Connection, OptionalExtension};
use serde::{Deserialize, Serialize};
use sha2::{Digest, Sha256};
use thiserror::Error;

#[derive(Debug, Error)]
pub enum StoreError {
    #[error("sqlite error: {0}")]
    Sqlite(#[from] rusqlite::Error),
    #[error("io error: {0}")]
    Io(#[from] std::io::Error),
    #[error("invalid or empty payload")]
    InvalidPayload,
}

#[derive(Debug, Clone, Copy, PartialEq, Eq, Serialize, Deserialize, Default)]
#[serde(rename_all = "camelCase")]
pub enum SortOrder {
    #[default]
    Recent,
    MostUsed,
    Oldest,
    Largest,
}

#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct ClipRecord {
    pub id: i64,
    pub content: String,
    pub source_app: Option<String>,
    pub is_pinned: bool,
    pub use_count: u32,
    pub byte_size: usize,
    pub created_at: i64,
    pub last_used_at: i64,
}

fn now_ms() -> i64 {
    SystemTime::now()
        .duration_since(UNIX_EPOCH)
        .map(|d| d.as_millis() as i64)
        .unwrap_or(0)
}

fn harden_private(path: &Path, is_dir: bool) {
    #[cfg(unix)]
    {
        use std::os::unix::fs::PermissionsExt;
        let mode = if is_dir { 0o700 } else { 0o600 };
        let _ = fs::set_permissions(path, fs::Permissions::from_mode(mode));
    }
    #[cfg(not(unix))]
    let _ = (path, is_dir);
}

pub struct ClipboardStore {
    conn: Mutex<Connection>,
}

impl ClipboardStore {
    pub fn open(data_dir: PathBuf) -> Result<Self, StoreError> {
        fs::create_dir_all(&data_dir)?;
        harden_private(&data_dir, true);
        let db_path = data_dir.join("isle_clipboard.db");
        let conn = Connection::open(&db_path)?;
        harden_private(&db_path, false);

        conn.execute_batch(
            r#"
            PRAGMA journal_mode = WAL;
            PRAGMA synchronous = NORMAL;
            PRAGMA temp_store = MEMORY;
            PRAGMA cache_size = -4000;
            PRAGMA foreign_keys = ON;

            CREATE TABLE IF NOT EXISTS clips (
                id            INTEGER PRIMARY KEY AUTOINCREMENT,
                content_hash  TEXT NOT NULL UNIQUE,
                content       TEXT NOT NULL,
                byte_size     INTEGER NOT NULL,
                source_app    TEXT,
                is_pinned     INTEGER NOT NULL DEFAULT 0,
                use_count     INTEGER NOT NULL DEFAULT 1,
                created_at    INTEGER NOT NULL,
                last_used_at  INTEGER NOT NULL
            );

            CREATE VIRTUAL TABLE IF NOT EXISTS clips_fts USING fts5(
                content,
                source_app,
                content='clips',
                content_rowid='id',
                tokenize='unicode61'
            );

            CREATE TRIGGER IF NOT EXISTS clips_ai AFTER INSERT ON clips BEGIN
                INSERT INTO clips_fts(rowid, content, source_app)
                VALUES (new.id, new.content, COALESCE(new.source_app, ''));
            END;

            CREATE TRIGGER IF NOT EXISTS clips_ad AFTER DELETE ON clips BEGIN
                INSERT INTO clips_fts(clips_fts, rowid, content, source_app)
                VALUES ('delete', old.id, old.content, COALESCE(old.source_app, ''));
            END;
            "#,
        )?;

        Ok(Self {
            conn: Mutex::new(conn),
        })
    }

    pub fn upsert_text(
        &self,
        text: &str,
        source_app: Option<&str>,
        max_history: usize,
    ) -> Result<i64, StoreError> {
        if text.trim().is_empty() {
            return Err(StoreError::InvalidPayload);
        }
        let hash = hex::encode(Sha256::digest(text.as_bytes()));
        let now = now_ms();
        let conn = self.conn.lock().unwrap_or_else(|e| e.into_inner());

        let existing: Option<i64> = conn
            .query_row(
                "SELECT id FROM clips WHERE content_hash = ?1",
                params![hash],
                |r| r.get(0),
            )
            .optional()?;

        if let Some(id) = existing {
            conn.execute(
                "UPDATE clips SET last_used_at = ?1, use_count = use_count + 1, source_app = COALESCE(?2, source_app) WHERE id = ?3",
                params![now, source_app, id],
            )?;
            return Ok(id);
        }

        conn.execute(
            "INSERT INTO clips (content_hash, content, byte_size, source_app, is_pinned, use_count, created_at, last_used_at) VALUES (?1, ?2, ?3, ?4, 0, 1, ?5, ?5)",
            params![hash, text, text.len() as i64, source_app, now],
        )?;
        let id = conn.last_insert_rowid();

        if max_history > 0 {
            conn.execute(
                "DELETE FROM clips WHERE id IN (SELECT id FROM clips WHERE is_pinned = 0 ORDER BY last_used_at DESC, id DESC LIMIT -1 OFFSET ?1)",
                params![max_history as i64],
            )?;
        }
        Ok(id)
    }

    pub fn clear_all(&self) -> Result<usize, StoreError> {
        let conn = self.conn.lock().unwrap_or_else(|e| e.into_inner());
        let deleted = conn.execute("DELETE FROM clips", [])?;
        Ok(deleted)
    }

    pub fn list(
        &self,
        query: Option<&str>,
        sort: SortOrder,
        limit: usize,
    ) -> Result<Vec<ClipRecord>, StoreError> {
        let conn = self.conn.lock().unwrap_or_else(|e| e.into_inner());
        let order = match sort {
            SortOrder::Recent => "c.is_pinned DESC, c.last_used_at DESC, c.id DESC",
            SortOrder::MostUsed => {
                "c.is_pinned DESC, c.use_count DESC, c.last_used_at DESC, c.id DESC"
            }
            SortOrder::Oldest => "c.is_pinned DESC, c.created_at ASC, c.id ASC",
            SortOrder::Largest => {
                "c.is_pinned DESC, c.byte_size DESC, c.last_used_at DESC, c.id DESC"
            }
        };
        let lim = limit.clamp(1, 500) as i64;
        let q = query.map(str::trim).filter(|s| !s.is_empty());

        let mut out = Vec::new();
        if let Some(q) = q {
            let fts = q
                .split_whitespace()
                .map(|t| format!("\"{}\"*", t.replace('"', "\"\"")))
                .collect::<Vec<_>>()
                .join(" ");
            let sql = format!(
                "SELECT c.id, c.content, c.source_app, c.is_pinned, c.use_count, c.byte_size, c.created_at, c.last_used_at \
                 FROM clips c JOIN clips_fts f ON f.rowid = c.id WHERE clips_fts MATCH ?1 ORDER BY {order} LIMIT ?2"
            );
            let mut stmt = conn.prepare(&sql)?;
            let rows = stmt.query_map(params![fts, lim], row_to_record)?;
            for r in rows {
                out.push(r?);
            }
        } else {
            let sql = format!(
                "SELECT c.id, c.content, c.source_app, c.is_pinned, c.use_count, c.byte_size, c.created_at, c.last_used_at \
                 FROM clips c ORDER BY {order} LIMIT ?1"
            );
            let mut stmt = conn.prepare(&sql)?;
            let rows = stmt.query_map(params![lim], row_to_record)?;
            for r in rows {
                out.push(r?);
            }
        }
        Ok(out)
    }
}

fn row_to_record(row: &rusqlite::Row<'_>) -> rusqlite::Result<ClipRecord> {
    Ok(ClipRecord {
        id: row.get(0)?,
        content: row.get(1)?,
        source_app: row.get(2)?,
        is_pinned: row.get::<_, i64>(3)? != 0,
        use_count: row.get::<_, i64>(4)?.max(1) as u32,
        byte_size: row.get::<_, i64>(5)? as usize,
        created_at: row.get(6)?,
        last_used_at: row.get(7)?,
    })
}

#[cfg(test)]
mod tests {
    use super::{ClipboardStore, SortOrder};

    #[test]
    fn dedup_fts_search_and_most_used_sort() {
        let dir = tempfile::tempdir().unwrap();
        let store = ClipboardStore::open(dir.path().to_path_buf()).unwrap();
        store
            .upsert_text("cargo test", Some("Terminal"), 200)
            .unwrap();
        store
            .upsert_text("https://isle.dev", Some("Arc"), 200)
            .unwrap();
        store
            .upsert_text("cargo test", Some("Terminal"), 200)
            .unwrap();

        let items = store.list(None, SortOrder::MostUsed, 50).unwrap();
        assert_eq!(items.len(), 2);
        assert_eq!(items[0].content, "cargo test");
        assert_eq!(items[0].use_count, 2);

        let fts = store.list(Some("isle.dev"), SortOrder::Recent, 50).unwrap();
        assert_eq!(fts.len(), 1);
    }
}
