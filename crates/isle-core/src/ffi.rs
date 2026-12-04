use std::ffi::{CStr, CString};
use std::os::raw::c_char;
use std::path::{Path, PathBuf};
use std::sync::{Mutex, OnceLock};

use crate::clean_url::clean_url;
use crate::cleaner::scan_app_leftovers;
use crate::clipboard::{ClipboardStore, SortOrder};

static GLOBAL_CLIPBOARD: OnceLock<Mutex<Option<(PathBuf, ClipboardStore)>>> = OnceLock::new();

fn with_store<T>(data_dir: &Path, f: impl FnOnce(&ClipboardStore) -> T) -> Option<T> {
    let cell = GLOBAL_CLIPBOARD.get_or_init(|| Mutex::new(None));
    let mut guard = cell.lock().unwrap_or_else(|e| e.into_inner());
    let needs_open = match guard.as_ref() {
        Some((p, _)) => p != data_dir,
        None => true,
    };
    if needs_open {
        let store = ClipboardStore::open(data_dir.to_path_buf()).ok()?;
        *guard = Some((data_dir.to_path_buf(), store));
    }
    guard.as_ref().map(|(_, store)| f(store))
}

fn to_c_string(s: String) -> *mut c_char {
    CString::new(s)
        .unwrap_or_else(|_| CString::new("").unwrap())
        .into_raw()
}

/// Cleans tracking parameters from a UTF-8 URL string. Caller must free with `isle_free_string`.
///
/// # Safety
/// `input` must be a valid NUL-terminated UTF-8 C string or null.
#[no_mangle]
pub unsafe extern "C" fn isle_clean_url(input: *const c_char) -> *mut c_char {
    if input.is_null() {
        return to_c_string(String::new());
    }
    let raw = unsafe { CStr::from_ptr(input) }.to_string_lossy();
    to_c_string(clean_url(&raw))
}

/// Scans user Library directories for app leftovers and returns a JSON array string.
/// Caller must free with `isle_free_string`.
///
/// # Safety
/// All non-null pointers must be valid NUL-terminated UTF-8 C strings.
#[no_mangle]
pub unsafe extern "C" fn isle_scan_app_leftovers_json(
    home_dir: *const c_char,
    bundle_id: *const c_char,
    app_name: *const c_char,
) -> *mut c_char {
    if home_dir.is_null() || bundle_id.is_null() || app_name.is_null() {
        return to_c_string("[]".into());
    }
    let home = unsafe { CStr::from_ptr(home_dir) }.to_string_lossy();
    let bid = unsafe { CStr::from_ptr(bundle_id) }.to_string_lossy();
    let name = unsafe { CStr::from_ptr(app_name) }.to_string_lossy();

    let found = scan_app_leftovers(Path::new(home.as_ref()), &bid, &name);
    let json = serde_json::to_string(&found).unwrap_or_else(|_| "[]".into());
    to_c_string(json)
}

/// Persists a clipboard text item into the local SQLite FTS5 store. Returns item ID or -1 on error.
///
/// # Safety
/// All non-null pointers must be valid NUL-terminated UTF-8 C strings.
#[no_mangle]
pub unsafe extern "C" fn isle_clipboard_upsert(
    data_dir: *const c_char,
    text: *const c_char,
    source_app: *const c_char,
    max_history: u32,
) -> i64 {
    if data_dir.is_null() || text.is_null() {
        return -1;
    }
    let dir = unsafe { CStr::from_ptr(data_dir) }.to_string_lossy();
    let content = unsafe { CStr::from_ptr(text) }.to_string_lossy();
    let app = if source_app.is_null() {
        None
    } else {
        let s = unsafe { CStr::from_ptr(source_app) }.to_string_lossy();
        if s.is_empty() {
            None
        } else {
            Some(s.into_owned())
        }
    };
    with_store(Path::new(dir.as_ref()), |store| {
        store
            .upsert_text(&content, app.as_deref(), max_history as usize)
            .unwrap_or(-1)
    })
    .unwrap_or(-1)
}

/// Lists clipboard records as JSON. Caller must free with `isle_free_string`.
///
/// # Safety
/// All non-null pointers must be valid NUL-terminated UTF-8 C strings.
#[no_mangle]
pub unsafe extern "C" fn isle_clipboard_list_json(
    data_dir: *const c_char,
    query: *const c_char,
    limit: u32,
) -> *mut c_char {
    if data_dir.is_null() {
        return to_c_string("[]".into());
    }
    let dir = unsafe { CStr::from_ptr(data_dir) }.to_string_lossy();
    let q = if query.is_null() {
        None
    } else {
        Some(
            unsafe { CStr::from_ptr(query) }
                .to_string_lossy()
                .into_owned(),
        )
    };
    let json = with_store(Path::new(dir.as_ref()), |store| {
        let rows = store
            .list(q.as_deref(), SortOrder::Recent, limit as usize)
            .unwrap_or_default();
        serde_json::to_string(&rows).unwrap_or_else(|_| "[]".into())
    })
    .unwrap_or_else(|| "[]".into());
    to_c_string(json)
}

/// Clears all clipboard records from the local SQLite store.
///
/// # Safety
/// `data_dir` must be a valid NUL-terminated UTF-8 C string or null.
#[no_mangle]
pub unsafe extern "C" fn isle_clipboard_clear_all(data_dir: *const c_char) -> i64 {
    if data_dir.is_null() {
        return 0;
    }
    let dir = unsafe { CStr::from_ptr(data_dir) }.to_string_lossy();
    with_store(Path::new(dir.as_ref()), |store| {
        store.clear_all().unwrap_or(0) as i64
    })
    .unwrap_or(0)
}

/// Frees a string allocated by `isle-core` C-FFI functions.
///
/// # Safety
/// `ptr` must have been returned by an `isle_*` function and not freed previously.
#[no_mangle]
pub unsafe extern "C" fn isle_free_string(ptr: *mut c_char) {
    if !ptr.is_null() {
        drop(unsafe { CString::from_raw(ptr) });
    }
}
