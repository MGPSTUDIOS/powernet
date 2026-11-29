/// Browser launch — minimal port of Find-BrowserExecutable + Start-PowerNetEdge.
/// For now: locate Edge/Chrome and spawn with --remote-debugging-port; if not found or fails,
/// return error but do NOT block session allocation (session recorded, browser may be started lazily).

use std::path::PathBuf;
use std::process::{Child, Command};

pub fn find_browser(preferred: &str) -> Option<PathBuf> {
    let mut candidates: Vec<PathBuf> = Vec::new();
    if preferred == "auto" || preferred == "edge" {
        // Windows registry would be ideal, but check common paths without winreg crate
        if let Some(pf86) = std::env::var_os("ProgramFiles(x86)") {
            candidates.push(PathBuf::from(pf86).join("Microsoft/Edge/Application/msedge.exe"));
        }
        if let Some(pf) = std::env::var_os("ProgramFiles") {
            candidates.push(PathBuf::from(pf).join("Microsoft/Edge/Application/msedge.exe"));
        }
        if let Some(local) = std::env::var_os("LOCALAPPDATA") {
            candidates.push(PathBuf::from(local).join("Microsoft/Edge/Application/msedge.exe"));
        }
    }
    if preferred == "auto" || preferred == "chrome" {
        if let Some(pf86) = std::env::var_os("ProgramFiles(x86)") {
            candidates.push(PathBuf::from(pf86).join("Google/Chrome/Application/chrome.exe"));
        }
        if let Some(pf) = std::env::var_os("ProgramFiles") {
            candidates.push(PathBuf::from(pf).join("Google/Chrome/Application/chrome.exe"));
        }
        if let Some(local) = std::env::var_os("LOCALAPPDATA") {
            candidates.push(PathBuf::from(local).join("Google/Chrome/Application/chrome.exe"));
        }
    }
    for c in &candidates {
        if c.exists() {
            return Some(c.clone());
        }
    }
    // PATH lookup
    for name in &["msedge.exe", "chrome.exe"] {
        if preferred == "auto"
            || (preferred == "edge" && *name == "msedge.exe")
            || (preferred == "chrome" && *name == "chrome.exe")
        {
            if let Some(p) = which(name) {
                return Some(p);
            }
        }
    }
    None
}

fn which(name: &str) -> Option<PathBuf> {
    let path = std::env::var_os("PATH")?;
    for dir in std::env::split_paths(&path) {
        let cand = dir.join(name);
        if cand.exists() {
            return Some(cand);
        }
    }
    None
}

pub fn launch_browser(
    url: &str,
    port: u16,
    profile_dir: &PathBuf,
    headless: bool,
) -> Result<Child, String> {
    let browser = find_browser("auto").ok_or_else(|| {
        "Browser not found. Install Edge or Chrome".to_string()
    })?;

    let url = if url.trim().is_empty() { "about:blank" } else { url.trim() };
    let _ = std::fs::create_dir_all(profile_dir.join("Default"));

    let mut args: Vec<String> = vec![
        format!("--remote-debugging-port={}", port),
        format!("--user-data-dir={}", profile_dir.to_string_lossy()),
        "--profile-directory=Default".to_string(),
        "--no-first-run".to_string(),
        "--no-default-browser-check".to_string(),
        "--disable-background-networking".to_string(),
        "--disable-sync".to_string(),
        "--window-size=1280,800".to_string(),
        "--new-window".to_string(),
        "--disable-breakpad".to_string(),
        "--disable-features=TranslateUI".to_string(),
        "--disable-extensions".to_string(),
        "--disable-component-extensions-with-background-pages".to_string(),
        "--disable-default-apps".to_string(),
    ];
    if headless {
        args.push("--headless=new".to_string());
        args.push("--hide-scrollbars".to_string());
        args.push("--mute-audio".to_string());
        args.push("--disable-blink-features=AutomationControlled".to_string());
    }
    args.push(url.to_string());

    Command::new(&browser)
        .args(&args)
        .spawn()
        .map_err(|e| format!("Failed to start browser {:?}: {}", browser, e))
}

pub fn is_browser_running(port: u16) -> bool {
    // sync probe with short timeout via blocking client not available in async context,
    // caller should use cdp::probe_cdp; this is sync fallback
    let _url = format!("http://127.0.0.1:{}/json/version", port);
    // use ureq-like minimal: try TcpStream connect
    std::net::TcpStream::connect(format!("127.0.0.1:{}", port)).is_ok()
    && {
        // try http get via reqwest blocking would need feature; just assume connect == running
        // we do a tiny http via std
        use std::io::{Read, Write};
        use std::time::Duration;
        if let Ok(mut s) = std::net::TcpStream::connect(format!("127.0.0.1:{}", port)) {
            let _ = s.set_read_timeout(Some(Duration::from_millis(800)));
            let _ = s.set_write_timeout(Some(Duration::from_millis(800)));
            let req = format!("GET /json/version HTTP/1.0\r\nHost: 127.0.0.1:{}\r\n\r\n", port);
            if s.write_all(req.as_bytes()).is_ok() {
                let mut buf = [0u8; 512];
                if let Ok(n) = s.read(&mut buf) {
                    return n > 0 && String::from_utf8_lossy(&buf[..n]).contains("200");
                }
            }
        }
        false
    }
}
