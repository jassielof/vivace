use std::collections::{HashMap, HashSet};

use crate::command::KeyValuePair;
use crate::error::VivaceError;

/// Stored value for a parsed command-line flag.
#[derive(Debug, Clone, PartialEq)]
pub enum FlagValue {
    Bool(bool),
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
    /// Flag names explicitly provided on argv (excluding defaults and environment values).
    pub provided_flags: HashSet<String>,
    /// Parsed positional arguments.
    pub positionals: Vec<String>,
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
            provided_flags: HashSet::new(),
            positionals: Vec::new(),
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

    pub fn string_flag(&self, name: &str) -> Option<&str> {
        match self.flags.get(name) {
            Some(FlagValue::String(v)) | Some(FlagValue::EnumValue(v)) => Some(v.as_str()),
            _ => None,
        }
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

    pub fn require_flag(&self, name: &str) -> Result<&FlagValue, VivaceError> {
        self.flags
            .get(name)
            .ok_or_else(|| VivaceError::MissingRequiredFlag(name.to_string()))
    }
}
