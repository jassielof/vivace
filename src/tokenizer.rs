/// Lightweight argv tokenizer classifying raw tokens into terminator, long flag,
/// short flag, and positional tokens while tracking `--` terminator state.
#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum TokenKind {
    Terminator,
    LongFlag,
    ShortFlag,
    Positional,
}

#[derive(Debug, Clone, PartialEq, Eq)]
pub struct Token {
    pub kind: TokenKind,
    pub raw: String,
}

#[derive(Debug, Clone)]
pub struct Tokenizer {
    argv: Vec<String>,
    cursor: usize,
    after_terminator: bool,
}

impl Tokenizer {
    pub fn new(argv: Vec<String>) -> Self {
        Self {
            argv,
            cursor: 0,
            after_terminator: false,
        }
    }

    pub fn next_token(&mut self) -> Option<Token> {
        if self.cursor >= self.argv.len() {
            return None;
        }
        let raw = self.argv[self.cursor].clone();
        self.cursor += 1;

        if self.after_terminator {
            return Some(Token {
                kind: TokenKind::Positional,
                raw,
            });
        }
        if raw == "--" {
            self.after_terminator = true;
            return Some(Token {
                kind: TokenKind::Terminator,
                raw,
            });
        }
        if raw.starts_with("--") && raw.len() > 2 {
            return Some(Token {
                kind: TokenKind::LongFlag,
                raw,
            });
        }
        if raw.starts_with('-') && raw.len() > 1 {
            return Some(Token {
                kind: TokenKind::ShortFlag,
                raw,
            });
        }
        Some(Token {
            kind: TokenKind::Positional,
            raw,
        })
    }

    pub fn next_raw(&mut self) -> Option<String> {
        if self.cursor >= self.argv.len() {
            return None;
        }
        let raw = self.argv[self.cursor].clone();
        self.cursor += 1;
        Some(raw)
    }

    pub fn is_after_terminator(&self) -> bool {
        self.after_terminator
    }

    pub fn remaining(&self) -> &[String] {
        &self.argv[self.cursor..]
    }
}
