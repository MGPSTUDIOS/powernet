use chrono::Utc;
use serde::{Deserialize, Serialize};
use std::path::PathBuf;

pub const BASE_PORT: u16 = 9224;
pub const MAX_PORT: u16 = 9323;
pub const DEFAULT_PORT: u16 = 9223;

#[derive(Debug, Clone, Serialize, Deserialize)]
pub struct Session {
    pub id: String,
    pub port: u16,
    pub profile: String,
    pub url: String,
    pub created: String,
    pub touched: String,
    #[serde(default)]
    pub headless: bool,
}

pub fn sessions_file() -> PathBuf {
    if let Ok(appdata) = std::env::var("APPDATA") {
        if !appdata.is_empty() {
            return PathBuf::from(appdata).join("POWERNET").join("sessions.json");
        }
    }
    // fallback for non-Windows / tests: TEMP
    let tmp = std::env::var("TEMP")
        .or_else(|_| std::env::var("TMP"))
        .unwrap_or_else(|_| "/tmp".to_string());
    PathBuf::from(tmp).join("powernet_sessions.json")
}

pub fn profile_dir(session_id: &str) -> PathBuf {
    let tmp = std::env::var("TEMP")
        .or_else(|_| std::env::var("TMP"))
        .unwrap_or_else(|_| "/tmp".to_string());
    PathBuf::from(tmp).join(format!("powernet_sess_{}", session_id))
}

pub fn load_sessions() -> Vec<Session> {
    let path = sessions_file();
    if !path.exists() {
        return Vec::new();
    }
    let raw = match std::fs::read_to_string(&path) {
        Ok(s) => s,
        Err(_) => return Vec::new(),
    };
    if raw.trim().is_empty() {
        return Vec::new();
    }
    match serde_json::from_str::<Vec<Session>>(&raw) {
        Ok(v) => v,
        Err(_) => {
            // try single object compat
            if let Ok(single) = serde_json::from_str::<Session>(&raw) {
                vec![single]
            } else {
                Vec::new()
            }
        }
    }
}

/// atomic write: tmp unique + rename, UTF-8
pub fn save_sessions(sessions: &[Session]) -> std::io::Result<()> {
    let path = sessions_file();
    if let Some(dir) = path.parent() {
        std::fs::create_dir_all(dir)?;
    }
    let json = serde_json::to_string(sessions).unwrap_or_else(|_| "[]".to_string());
    let tmp = path.with_extension(format!(
        "{}.{}.tmp",
        std::process::id(),
        &uuid_simple()[..8]
    ));
    std::fs::write(&tmp, json.as_bytes())?;
    // retry 5 times like PS version
    for _ in 0..5 {
        match std::fs::rename(&tmp, &path) {
            Ok(_) => return Ok(()),
            Err(e) if e.kind() == std::io::ErrorKind::AlreadyExists => {
                std::thread::sleep(std::time::Duration::from_millis(150));
                let _ = std::fs::remove_file(&path);
            }
            Err(_) => {
                std::thread::sleep(std::time::Duration::from_millis(150));
            }
        }
        if !tmp.exists() {
            return Ok(());
        }
        if std::fs::rename(&tmp, &path).is_ok() {
            return Ok(());
        }
    }
    // last attempt
    if tmp.exists() {
        let _ = std::fs::rename(&tmp, &path);
    }
    Ok(())
}

fn uuid_simple() -> String {
    // cheap pseudo-uuid without extra crate: timestamp + pid
    use std::collections::hash_map::DefaultHasher;
    use std::hash::{Hash, Hasher};
    let mut h = DefaultHasher::new();
    (Utc::now().timestamp_nanos_opt().unwrap_or(0), std::process::id()).hash(&mut h);
    format!("{:016x}", h.finish())
}

pub fn get_session_port(session_id: &str) -> Option<u16> {
    if session_id.is_empty() || session_id == "default" {
        return Some(DEFAULT_PORT);
    }
    let sessions = load_sessions();
    sessions
        .iter()
        .find(|s| s.id == session_id)
        .map(|s| s.port)
}

pub fn allocate_session(session_id: &str, url: &str, headless: bool) -> Result<Session, String> {
    let mut sid = session_id.trim().to_string();
    if sid.is_empty() {
        sid = format!("agent-{}", Utc::now().format("%H%M%S"));
    }
    if sid == "default" {
        return Err("Session id 'default' is reserved.".to_string());
    }
    let mut sessions = load_sessions();
    if let Some(existing) = sessions.iter().find(|s| s.id == sid).cloned() {
        return Ok(existing);
    }
    let used: Vec<u16> = sessions.iter().map(|s| s.port).collect();
    let mut port = BASE_PORT;
    while used.contains(&port) && port <= MAX_PORT {
        port += 1;
    }
    if port > MAX_PORT {
        return Err("No free session ports.".to_string());
    }
    let profile = profile_dir(&sid);
    let _ = std::fs::create_dir_all(&profile);
    // ensure profile/Default exists like PS
    let _ = std::fs::create_dir_all(profile.join("Default"));
    let now = Utc::now().to_rfc3339();
    let entry = Session {
        id: sid.clone(),
        port,
        profile: profile.to_string_lossy().to_string(),
        url: url.to_string(),
        created: now.clone(),
        touched: now,
        headless,
    };
    sessions.push(entry.clone());
    save_sessions(&sessions).map_err(|e| e.to_string())?;
    Ok(entry)
}

pub fn touch_session(session_id: &str) {
    if session_id.is_empty() || session_id == "default" {
        return;
    }
    let mut sessions = load_sessions();
    let mut dirty = false;
    let now = Utc::now().to_rfc3339();
    for s in &mut sessions {
        if s.id == session_id {
            s.touched = now.clone();
            dirty = true;
        }
    }
    if dirty {
        let _ = save_sessions(&sessions);
    }
}

pub fn sessions_file_path() -> String {
    sessions_file().to_string_lossy().to_string()
}
