const TRACKING_EXACT_KEYS: &[&str] = &[
    "fbclid", "gclid", "dclid", "yclid", "msclkid", "igsh", "igshid", "si", "mc_cid", "mc_eid",
    "ref_src", "ref_url", "spm", "_hsenc", "_hsmi", "mkt_tok",
];

fn is_tracking_param(key: &str) -> bool {
    let lower = key.to_ascii_lowercase();
    lower.starts_with("utm_") || TRACKING_EXACT_KEYS.contains(&lower.as_str())
}

/// Strips known tracking query parameters from `http://` or `https://` URLs while preserving
/// valid query parameters and `#fragment` anchors. Returns non-URL input unchanged.
pub fn clean_url(input: &str) -> String {
    let trimmed = input.trim();
    if !(trimmed.starts_with("http://") || trimmed.starts_with("https://")) {
        return input.to_string();
    }

    let (before_frag, fragment) = match trimmed.split_once('#') {
        Some((b, f)) => (b, Some(f)),
        None => (trimmed, None),
    };

    let Some((base, query)) = before_frag.split_once('?') else {
        return input.to_string();
    };

    let kept: Vec<&str> = query
        .split('&')
        .filter(|pair| {
            if pair.is_empty() {
                return false;
            }
            let key = pair.split_once('=').map_or(*pair, |(k, _)| k);
            !is_tracking_param(key)
        })
        .collect();

    let mut out = String::with_capacity(trimmed.len());
    out.push_str(base);
    if !kept.is_empty() {
        out.push('?');
        out.push_str(&kept.join("&"));
    }
    if let Some(frag) = fragment {
        out.push('#');
        out.push_str(frag);
    }
    out
}

#[cfg(test)]
mod tests {
    use super::clean_url;

    #[test]
    fn strips_tracking_params_and_preserves_valid_query_and_fragment() {
        let raw = "https://www.youtube.com/watch?v=dQw4w9WgXcQ&si=abc123&utm_source=twitter#t=42s";
        assert_eq!(
            clean_url(raw),
            "https://www.youtube.com/watch?v=dQw4w9WgXcQ#t=42s"
        );
    }

    #[test]
    fn removes_query_delimiter_when_all_params_are_tracking() {
        let raw = "https://example.com/blog?utm_medium=email&fbclid=xyz999";
        assert_eq!(clean_url(raw), "https://example.com/blog");
    }

    #[test]
    fn leaves_non_url_text_untouched() {
        let text = "cargo test --workspace?utm_source=nope";
        assert_eq!(clean_url(text), text);
    }
}
