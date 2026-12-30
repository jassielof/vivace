use std::fmt;

/// Errors returned by Vivace configuration, parsing, and execution APIs.
#[derive(Debug, Clone, PartialEq, Eq)]
pub enum VivaceError {
    // Parse errors
    UnknownFlag(String),
    UnknownCommand(String),
    MissingFlagValue(String),
    MissingRequiredFlag(String),
    MissingRequiredPositional(String),
    TooManyPositionals {
        max: usize,
        got: usize,
    },
    InvalidInt {
        flag: String,
        value: String,
    },
    InvalidFloat {
        flag: String,
        value: String,
    },
    InvalidBool {
        flag: String,
        value: String,
    },
    InvalidEnumValue {
        flag: String,
        value: String,
    },
    KeyValueMissingEquals {
        flag: String,
        value: String,
    },
    KeyValueEmptyKey {
        flag: String,
    },
    KeyValueEmptyValue {
        flag: String,
        key: String,
    },
    InvalidAllowedKey {
        flag: String,
        key: String,
    },
    InvalidAllowedValue {
        target: String,
        value: String,
        allowed: Vec<String>,
    },
    UnexpectedValueForBool {
        flag: String,
        value: String,
    },
    MutuallyExclusiveFlags(Vec<String>),
    MissingDependentFlag {
        flag: String,
        requires: String,
    },
    ConflictingFlags {
        flag: String,
        conflicts_with: String,
    },
    ValidationFailed {
        target: String,
        value: String,
        reason: String,
    },

    // Configuration & runtime errors
    DuplicateFlag(String),
    DuplicateShortFlag(char),
    DuplicateAlias(String),
    MultipleVariadicPositionals,
    VariadicMustBeLast,
    InvalidFlagConfiguration(String),
    HookFailed(String),
    Io(String),
}

impl VivaceError {
    /// Returns `true` when this error is a user-facing CLI parse error.
    pub fn is_parse_error(&self) -> bool {
        matches!(
            self,
            Self::UnknownFlag(_)
                | Self::UnknownCommand(_)
                | Self::MissingFlagValue(_)
                | Self::MissingRequiredFlag(_)
                | Self::MissingRequiredPositional(_)
                | Self::TooManyPositionals { .. }
                | Self::InvalidInt { .. }
                | Self::InvalidFloat { .. }
                | Self::InvalidBool { .. }
                | Self::InvalidEnumValue { .. }
                | Self::KeyValueMissingEquals { .. }
                | Self::KeyValueEmptyKey { .. }
                | Self::KeyValueEmptyValue { .. }
                | Self::InvalidAllowedKey { .. }
                | Self::InvalidAllowedValue { .. }
                | Self::UnexpectedValueForBool { .. }
                | Self::MutuallyExclusiveFlags(_)
                | Self::MissingDependentFlag { .. }
                | Self::ConflictingFlags { .. }
                | Self::ValidationFailed { .. }
        )
    }
}

impl fmt::Display for VivaceError {
    fn fmt(&self, f: &mut fmt::Formatter<'_>) -> fmt::Result {
        match self {
            Self::UnknownFlag(flag) => write!(f, "unknown flag: {flag}"),
            Self::UnknownCommand(cmd) => write!(f, "unknown command: {cmd}"),
            Self::MissingFlagValue(flag) => write!(f, "flag '{flag}' requires a value"),
            Self::MissingRequiredFlag(flag) => write!(f, "missing required flag: --{flag}"),
            Self::MissingRequiredPositional(name) => {
                write!(f, "missing required argument: <{name}>")
            }
            Self::TooManyPositionals { max, got } => {
                write!(f, "too many arguments: expected at most {max}, got {got}")
            }
            Self::InvalidInt { flag, value } => {
                write!(f, "invalid integer value '{value}' for flag --{flag}")
            }
            Self::InvalidFloat { flag, value } => {
                write!(f, "invalid float value '{value}' for flag --{flag}")
            }
            Self::InvalidBool { flag, value } => {
                write!(f, "invalid boolean value '{value}' for flag --{flag}")
            }
            Self::InvalidEnumValue { flag, value } => {
                write!(f, "invalid value '{value}' for flag --{flag}")
            }
            Self::KeyValueMissingEquals { flag, value } => {
                write!(f, "expected KEY=VALUE for flag --{flag}, got '{value}'")
            }
            Self::KeyValueEmptyKey { flag } => {
                write!(f, "empty key in KEY=VALUE for flag --{flag}")
            }
            Self::KeyValueEmptyValue { flag, key } => {
                write!(f, "empty value for key '{key}' in flag --{flag}")
            }
            Self::InvalidAllowedKey { flag, key } => {
                write!(f, "unsupported key '{key}' for flag --{flag}")
            }
            Self::InvalidAllowedValue { target, value, .. } => {
                write!(f, "invalid value '{value}' for {target}")
            }
            Self::UnexpectedValueForBool { flag, value } => {
                write!(f, "boolean flag --{flag} does not accept value '{value}'")
            }
            Self::MutuallyExclusiveFlags(flags) => {
                let names: Vec<String> = flags.iter().map(|n| format!("--{n}")).collect();
                write!(
                    f,
                    "mutually exclusive flags used together: {}",
                    names.join(", ")
                )
            }
            Self::MissingDependentFlag { flag, requires } => {
                write!(f, "flag --{flag} requires --{requires} to also be provided")
            }
            Self::ConflictingFlags {
                flag,
                conflicts_with,
            } => {
                write!(f, "flag --{flag} cannot be used with --{conflicts_with}")
            }
            Self::ValidationFailed {
                target,
                value,
                reason,
            } => {
                write!(f, "invalid value '{value}' for {target}: {reason}")
            }
            Self::DuplicateFlag(name) => write!(f, "duplicate flag: --{name}"),
            Self::DuplicateShortFlag(ch) => write!(f, "duplicate short flag: -{ch}"),
            Self::DuplicateAlias(alias) => write!(f, "duplicate alias: {alias}"),
            Self::MultipleVariadicPositionals => {
                write!(f, "command cannot declare multiple variadic positionals")
            }
            Self::VariadicMustBeLast => {
                write!(
                    f,
                    "variadic positional argument must be the last positional"
                )
            }
            Self::InvalidFlagConfiguration(msg) => write!(f, "invalid flag configuration: {msg}"),
            Self::HookFailed(msg) => write!(f, "{msg}"),
            Self::Io(msg) => write!(f, "I/O error: {msg}"),
        }
    }
}

impl std::error::Error for VivaceError {}
