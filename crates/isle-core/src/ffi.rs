use std::ffi::{CStr, CString};
use std::os::raw::c_char;
use std::path::Path;

use crate::clean_url::clean_url;
use crate::cleaner::scan_app_leftovers;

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
