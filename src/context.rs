use std::collections::{HashMap, HashSet};
use std::ffi::{OsStr, OsString};
use std::path::PathBuf;
use std::str::FromStr;

use crate::command::KeyValuePair;
use crate::error::VivaceError;

/// Trait for ergonomic, zero-macro typed extraction from a [`ParseContext`].
pub trait FromContext: Sized {
    fn from_context(ctx: &ParseContext) -> Result<Self, VivaceError>;
}

/// Stored value for a parsed command-line flag.
#[derive(Debug, Clone, PartialEq)]
pub enum FlagValue {
    Bool(bool),
    Count(u8),
    String(String),
    Int(i64),
    Float(f64),
    StringList(Vec<String>),
    KeyValueList(Vec<KeyValuePair>),
    EnumValue(String),
}

/// Parsed argument context passed to command hooks and returned by `App::parse_from`.
#[derive(Debug, Clone)]
pub struct ParseContext {
    /// Path of command names from root to the matched command (e.g. `["voila", "bundle"]`).
    pub command_path: Vec<String>,
    /// Resolved flag values (from argv, environment, or defaults).
    pub flags: HashMap<String, FlagValue>,
    /// Raw OS-native values for flags when supplied via `args_os` (preserves non-UTF-8 paths).
    pub os_flags: HashMap<String, OsString>,
    /// Flag names explicitly provided on argv (excluding defaults and environment values).
    pub provided_flags: HashSet<String>,
    /// Parsed positional arguments (UTF-8 lossy when coming from `args_os`).
    pub positionals: Vec<String>,
    /// Raw OS-native positional arguments (preserves non-UTF-8 paths).
    pub os_positionals: Vec<OsString>,
    /// Positional arguments that appeared after `--`.
    pub raw_positionals_after_terminator: Vec<String>,
    /// Set when `--help` or `help <cmd>` was requested.
    pub help_requested: bool,
    /// Set when `-h` was requested.
    pub short_help_requested: bool,
    /// Set when `--version` or `-V` was requested on the root command.
    pub version_requested: bool,
}

impl ParseContext {
    pub fn new(command_path: Vec<String>) -> Self {
        Self {
            command_path,
            flags: HashMap::new(),
            os_flags: HashMap::new(),
            provided_flags: HashSet::new(),
            positionals: Vec::new(),
            os_positionals: Vec::new(),
            raw_positionals_after_terminator: Vec::new(),
            help_requested: false,
            short_help_requested: false,
            version_requested: false,
        }
    }

    pub fn has_flag(&self, name: &str) -> bool {
        self.flags.contains_key(name)
    }

    pub fn was_flag_provided(&self, name: &str) -> bool {
        self.provided_flags.contains(name)
    }

    pub fn bool_flag(&self, name: &str) -> Option<bool> {
        match self.flags.get(name) {
            Some(FlagValue::Bool(v)) => Some(*v),
            _ => None,
        }
    }

    /// Returns the occurrence count of a `Flag::count` flag (0 if not provided).
    pub fn count_flag(&self, name: &str) -> u8 {
        match self.flags.get(name) {
            Some(FlagValue::Count(n)) => *n,
            _ => 0,
        }
    }

    pub fn string_flag(&self, name: &str) -> Option<&str> {
        match self.flags.get(name) {
            Some(FlagValue::String(v)) | Some(FlagValue::EnumValue(v)) => Some(v.as_str()),
            _ => None,
        }
    }

    /// Returns the OS-native value of a string flag (preserving non-UTF-8 sequences when present).
    pub fn os_flag(&self, name: &str) -> Option<&OsStr> {
        if let Some(os) = self.os_flags.get(name) {
            return Some(os.as_os_str());
        }
        self.string_flag(name).map(OsStr::new)
    }

    /// Returns a string flag as a [`PathBuf`], preserving OS-native bytes when available.
    pub fn path_flag(&self, name: &str) -> Option<PathBuf> {
        self.os_flag(name).map(PathBuf::from)
    }

    /// Parses a string/enum flag into any [`FromStr`] type (e.g. `PathBuf`, `IpAddr`, custom enums).
    pub fn flag_as<T: FromStr>(&self, name: &str) -> Option<Result<T, T::Err>> {
        self.string_flag(name).map(str::parse)
    }

    pub fn int_flag(&self, name: &str) -> Option<i64> {
        match self.flags.get(name) {
            Some(FlagValue::Int(v)) => Some(*v),
            _ => None,
        }
    }

    pub fn float_flag(&self, name: &str) -> Option<f64> {
        match self.flags.get(name) {
            Some(FlagValue::Float(v)) => Some(*v),
            _ => None,
        }
    }

    pub fn string_list_flag(&self, name: &str) -> Option<&[String]> {
        match self.flags.get(name) {
            Some(FlagValue::StringList(v)) => Some(v.as_slice()),
            _ => None,
        }
    }

    pub fn key_value_flag(&self, name: &str) -> Option<&[KeyValuePair]> {
        match self.flags.get(name) {
            Some(FlagValue::KeyValueList(v)) => Some(v.as_slice()),
            _ => None,
        }
    }

    pub fn positional(&self, index: usize) -> Option<&str> {
        self.positionals.get(index).map(String::as_str)
    }

    /// Returns the OS-native positional at `index` (preserving non-UTF-8 sequences when present).
    pub fn os_positional(&self, index: usize) -> Option<&OsStr> {
        if let Some(os) = self.os_positionals.get(index) {
            return Some(os.as_os_str());
        }
        self.positional(index).map(OsStr::new)
    }

    /// Returns the positional at `index` as a [`PathBuf`].
    pub fn path_positional(&self, index: usize) -> Option<PathBuf> {
        self.os_positional(index).map(PathBuf::from)
    }

    /// Parses the positional at `index` into any [`FromStr`] type.
    pub fn positional_as<T: FromStr>(&self, index: usize) -> Option<Result<T, T::Err>> {
        self.positional(index).map(str::parse)
    }

    /// Extracts a typed struct implementing [`FromContext`].
    pub fn extract<T: FromContext>(&self) -> Result<T, VivaceError> {
        T::from_context(self)
    }

    pub fn require_flag(&self, name: &str) -> Result<&FlagValue, VivaceError> {
        self.flags
            .get(name)
            .ok_or_else(|| VivaceError::MissingRequiredFlag(name.to_string()))
    }
}
