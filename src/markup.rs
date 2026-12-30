use lipgloss::{Color, Style};

/// Controls whether ANSI terminal styling is emitted.
#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum ColorMode {
    Plain,
    Styled,
}

impl ColorMode {
    /// Detects whether stdout/stderr should emit ANSI styles, honoring `NO_COLOR`,
    /// `FORCE_COLOR`, `CLICOLOR_FORCE`, and TTY status.
    pub fn detect(is_tty: bool) -> Self {
        if std::env::var("NO_COLOR").is_ok_and(|v| !v.is_empty()) {
            return Self::Plain;
        }
        if std::env::var("FORCE_COLOR").is_ok_and(|v| !v.is_empty() && v != "0")
            || std::env::var("CLICOLOR_FORCE").is_ok_and(|v| !v.is_empty() && v != "0")
        {
            return Self::Styled;
        }
        if is_tty {
            Self::Styled
        } else {
            Self::Plain
        }
    }
}

/// Renders lightweight inline markup (`code`, *bold*, _italic_) using `lipgloss`.
pub fn render(text: &str, mode: ColorMode) -> String {
    let bytes = text.as_bytes();
    let mut out = String::with_capacity(text.len());
    let mut i = 0;

    while i < bytes.len() {
        let b = bytes[i];
        if matches!(b, b'`' | b'*' | b'_') && is_valid_opening(bytes, i) {
            if let Some(close) = find_closing(bytes, i + 1, b) {
                if close > i + 1 {
                    let inner = &text[i + 1..close];
                    match mode {
                        ColorMode::Plain => out.push_str(inner),
                        ColorMode::Styled => {
                            let style = match b {
                                b'`' => Style::new().foreground(Color::from("6")),
                                b'*' => Style::new().bold(true),
                                _ => Style::new().italic(true),
                            };
                            out.push_str(&style.render(inner));
                        }
                    }
                    i = close + 1;
                    continue;
                }
            }
        }

        let ch = text[i..].chars().next().unwrap();
        out.push(ch);
        i += ch.len_utf8();
    }

    out
}

fn is_valid_opening(bytes: &[u8], idx: usize) -> bool {
    if idx > 0 && bytes[idx - 1].is_ascii_alphanumeric() {
        return false;
    }
    idx + 1 < bytes.len() && !bytes[idx + 1].is_ascii_whitespace()
}

fn find_closing(bytes: &[u8], start: usize, delim: u8) -> Option<usize> {
    for idx in start..bytes.len() {
        if bytes[idx] == delim {
            if idx > start && bytes[idx - 1].is_ascii_whitespace() {
                continue;
            }
            if idx + 1 < bytes.len() && bytes[idx + 1].is_ascii_alphanumeric() {
                continue;
            }
            return Some(idx);
        }
    }
    None
}
