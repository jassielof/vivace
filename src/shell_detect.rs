use std::collections::HashMap;

use crate::completions::Shell;

/// Detects the active invoking shell by walking parent process ancestry first,
/// then falling back to shell-specific environment variables.
pub fn detect_shell() -> Option<Shell> {
    if let Some(shell) = detect_from_ancestry() {
        return Some(shell);
    }
    let env: HashMap<String, String> = std::env::vars().collect();
    detect_from_env(&env)
}

/// Maps a process executable name or path (e.g. `nu.exe`, `/usr/bin/zsh`, `-bash`) to a [`Shell`].
pub fn match_shell_name(raw: &str) -> Option<Shell> {
    let trimmed = raw.trim().trim_start_matches('-');
    let base = trimmed
        .rsplit(['/', '\\'])
        .next()
        .unwrap_or(trimmed)
        .to_ascii_lowercase();
    let stem = base.strip_suffix(".exe").unwrap_or(&base);

    match stem {
        "nu" | "nushell" => Some(Shell::Nushell),
        "pwsh" | "powershell" => Some(Shell::PowerShell),
        "zsh" => Some(Shell::Zsh),
        "fish" => Some(Shell::Fish),
        "bash" => Some(Shell::Bash),
        _ => None,
    }
}

/// Detects a shell from environment variables without false-positiving on Windows's
/// system-wide `PSModulePath`.
pub fn detect_from_env(env: &HashMap<String, String>) -> Option<Shell> {
    if env.get("NU_VERSION").is_some_and(|v| !v.is_empty()) {
        return Some(Shell::Nushell);
    }
    if env.get("FISH_VERSION").is_some_and(|v| !v.is_empty()) {
        return Some(Shell::Fish);
    }
    if env.get("ZSH_VERSION").is_some_and(|v| !v.is_empty()) {
        return Some(Shell::Zsh);
    }
    if env.get("BASH_VERSION").is_some_and(|v| !v.is_empty()) {
        return Some(Shell::Bash);
    }
    if let Some(shell_var) = env.get("SHELL").filter(|v| !v.is_empty())
        && let Some(shell) = match_shell_name(shell_var)
    {
        return Some(shell);
    }
    if env
        .get("POWERSHELL_DISTRIBUTION_CHANNEL")
        .is_some_and(|v| !v.is_empty())
    {
        return Some(Shell::PowerShell);
    }
    None
}

fn detect_from_ancestry() -> Option<Shell> {
    #[cfg(target_os = "windows")]
    {
        detect_windows_ancestry()
    }
    #[cfg(target_os = "linux")]
    {
        detect_linux_ancestry()
    }
    #[cfg(target_os = "macos")]
    {
        detect_macos_ancestry()
    }
    #[cfg(not(any(target_os = "windows", target_os = "linux", target_os = "macos")))]
    {
        None
    }
}

#[cfg(target_os = "windows")]
fn detect_windows_ancestry() -> Option<Shell> {
    use std::mem::size_of;
    use windows_sys::Win32::Foundation::{CloseHandle, INVALID_HANDLE_VALUE};
    use windows_sys::Win32::System::Diagnostics::ToolHelp::{
        CreateToolhelp32Snapshot, PROCESSENTRY32W, Process32FirstW, Process32NextW,
        TH32CS_SNAPPROCESS,
    };

    let snapshot = unsafe { CreateToolhelp32Snapshot(TH32CS_SNAPPROCESS, 0) };
    if snapshot == INVALID_HANDLE_VALUE || snapshot.is_null() {
        return None;
    }

    let mut parents: HashMap<u32, (u32, String)> = HashMap::new();
    let mut entry: PROCESSENTRY32W = unsafe { std::mem::zeroed() };
    entry.dwSize = size_of::<PROCESSENTRY32W>() as u32;

    if unsafe { Process32FirstW(snapshot, &mut entry) } != 0 {
        loop {
            let end = entry
                .szExeFile
                .iter()
                .position(|&c| c == 0)
                .unwrap_or(entry.szExeFile.len());
            let name = String::from_utf16_lossy(&entry.szExeFile[..end]);
            parents.insert(entry.th32ProcessID, (entry.th32ParentProcessID, name));

            if unsafe { Process32NextW(snapshot, &mut entry) } == 0 {
                break;
            }
        }
    }
    unsafe { CloseHandle(snapshot) };

    let mut pid = std::process::id();
    for _ in 0..16 {
        let Some((ppid, _)) = parents.get(&pid) else {
            break;
        };
        if *ppid == 0 || *ppid == pid {
            break;
        }
        pid = *ppid;
        if let Some((_, parent_name)) = parents.get(&pid)
            && let Some(shell) = match_shell_name(parent_name)
        {
            return Some(shell);
        }
    }
    None
}

#[cfg(target_os = "linux")]
fn detect_linux_ancestry() -> Option<Shell> {
    let mut pid = std::process::id();
    for _ in 0..16 {
        let stat = std::fs::read_to_string(format!("/proc/{pid}/stat")).ok()?;
        let close_paren = stat.rfind(')')?;
        let open_paren = stat.find('(')?;
        let comm = &stat[open_paren + 1..close_paren];
        let after = stat[close_paren + 1..].trim();
        let ppid: u32 = after.split_whitespace().nth(1)?.parse().ok()?;

        if pid != std::process::id()
            && let Some(shell) = match_shell_name(comm)
        {
            return Some(shell);
        }
        if ppid == 0 || ppid == pid {
            break;
        }
        pid = ppid;
    }
    None
}

#[cfg(target_os = "macos")]
fn detect_macos_ancestry() -> Option<Shell> {
    let mut pid = std::process::id();
    for _ in 0..16 {
        let out = std::process::Command::new("ps")
            .args(["-o", "ppid=,comm=", "-p", &pid.to_string()])
            .output()
            .ok()?;
        if !out.status.success() {
            break;
        }
        let line = String::from_utf8_lossy(&out.stdout);
        let mut parts = line.trim().splitn(2, char::is_whitespace);
        let ppid: u32 = parts.next()?.trim().parse().ok()?;
        let comm = parts.next().unwrap_or("").trim();

        if pid != std::process::id()
            && let Some(shell) = match_shell_name(comm)
        {
            return Some(shell);
        }
        if ppid == 0 || ppid == pid {
            break;
        }
        pid = ppid;
    }
    None
}
