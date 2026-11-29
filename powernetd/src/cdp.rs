/// CDP helpers — URL validation, CDP probe, screenshot proxy stub.

pub fn is_valid_url(url: &str) -> bool {
    let u = url.trim();
    if u.is_empty() {
        return false;
    }
    // allow about:blank and about:*
    if u.starts_with("about:") {
        return true;
    }
    // require scheme
    if let Some(pos) = u.find("://") {
        let scheme = &u[..pos];
        if scheme.is_empty() {
            return false;
        }
        // scheme must be http/https/ws/wss/file etc, but at least contains alpha
        if !scheme.chars().all(|c| c.is_ascii_alphanumeric() || c == '+' || c == '-' || c == '.') {
            return false;
        }
        let rest = &u[pos + 3..];
        if rest.is_empty() {
            return false;
        }
        return true;
    }
    false
}

/// Probe CDP port: GET http://127.0.0.1:{port}/json/version with timeout.
/// Returns Ok(true) if reachable, Err(msg) if timeout/unreachable.
pub async fn probe_cdp(port: u16, timeout_ms: u64) -> Result<bool, String> {
    let client = reqwest::Client::builder()
        .timeout(std::time::Duration::from_millis(timeout_ms))
        .build()
        .map_err(|e| e.to_string())?;
    let url = format!("http://127.0.0.1:{}/json/version", port);
    match client.get(&url).send().await {
        Ok(resp) => Ok(resp.status().is_success()),
        Err(e) => {
            if e.is_timeout() {
                Err(format!("CDP timeout on port {}: {}", port, e))
            } else {
                Err(format!("CDP unreachable on port {}: {}", port, e))
            }
        }
    }
}

/// Fetch page targets for screenshot proxy.
pub async fn fetch_targets(port: u16) -> Result<serde_json::Value, String> {
    let client = reqwest::Client::builder()
        .timeout(std::time::Duration::from_secs(5))
        .build()
        .map_err(|e| e.to_string())?;
    let url = format!("http://127.0.0.1:{}/json", port);
    let resp = client
        .get(&url)
        .send()
        .await
        .map_err(|e| {
            if e.is_timeout() {
                format!("CDP timeout on port {}: {}", port, e)
            } else {
                format!("CDP unreachable on port {}: {}", port, e)
            }
        })?;
    let json: serde_json::Value = resp.json().await.map_err(|e| e.to_string())?;
    Ok(json)
}
