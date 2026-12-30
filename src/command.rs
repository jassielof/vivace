use std::fmt;
use std::sync::Arc;

use crate::context::ParseContext;
use crate::error::VivaceError;

/// Hook callback type executed for command lifecycle events.
pub type HookFn = Arc<
    dyn Fn(&ParseContext) -> Result<(), Box<dyn std::error::Error + Send + Sync>> + Send + Sync,
>;

/// Custom value validation callback returning `Ok(())` or a human-readable error reason.
pub type ValidatorFn = Arc<dyn Fn(&str) -> Result<(), String> + Send + Sync>;

/// Semantic hint for shell completions (files, directories, URLs, etc.).
#[derive(Debug, Clone, Copy, PartialEq, Eq, Default)]
pub enum ValueHint {
    #[default]
    Any,
    FilePath,
    DirPath,
    ExecutablePath,
    CommandName,
    Url,
    Email,
    Hostname,
}

/// Flag value storage category.
#[derive(Debug, Clone, Copy, PartialEq, Eq, Hash)]
pub enum FlagType {
    Bool,
    Count,
    String,
    Int,
    Float,
    StringList,
    KeyValueList,
    EnumValue,
}

/// A parsed `KEY=VALUE` flag entry.
#[derive(Debug, Clone, PartialEq, Eq, Hash)]
pub struct KeyValuePair {
    pub key: String,
    pub value: String,
}

impl KeyValuePair {
    pub fn new(key: impl Into<String>, value: impl Into<String>) -> Self {
        Self {
            key: key.into(),
            value: value.into(),
        }
    }
}

/// Example shown in long help and generated documentation.
#[derive(Debug, Clone, PartialEq, Eq, Default)]
pub struct CliExample {
    pub description: String,
    pub command: String,
    pub content: String,
}

impl CliExample {
    pub fn new(command: impl Into<String>) -> Self {
        Self {
            command: command.into(),
            ..Self::default()
        }
    }

    pub fn description(mut self, description: impl Into<String>) -> Self {
        self.description = description.into();
        self
    }

    pub fn content(mut self, content: impl Into<String>) -> Self {
        self.content = content.into();
        self
    }
}

/// Default value associated with a registered flag.
#[derive(Debug, Clone, PartialEq)]
pub enum DefaultValue {
    Bool(bool),
    String(String),
    Int(i64),
    Float(f64),
    StringList(Vec<String>),
    EnumValue(String),
}

impl DefaultValue {
    pub fn display_string(&self) -> String {
        match self {
            Self::Bool(b) => b.to_string(),
            Self::String(s) | Self::EnumValue(s) => s.clone(),
            Self::Int(i) => i.to_string(),
            Self::Float(f) => f.to_string(),
            Self::StringList(list) => list.join(", "),
        }
    }
}

/// Where a flag reads its value from when argv does not set it.
#[derive(Debug, Clone, PartialEq, Eq, Default)]
pub enum EnvSource {
    #[default]
    None,
    Derived,
    Named(String),
}

/// Controls how `allowed_values` are rendered in help output.
#[derive(Debug, Clone, Copy, PartialEq, Eq, Default)]
pub enum AllowedValuesStyle {
    #[default]
    Auto,
    Comma,
    BulletList,
}

/// Descriptor for a command-line flag.
#[derive(Clone)]
pub struct Flag {
    pub name: String,
    pub short: Option<char>,
    pub brief: String,
    pub description: String,
    pub value_type: FlagType,
    pub required: bool,
    pub persistent: bool,
    pub negatable: bool,
    pub env: EnvSource,
    pub default_value: Option<DefaultValue>,
    pub allowed_values: Option<Vec<String>>,
    pub allowed_keys: Option<Vec<String>>,
    pub value_hint: Option<String>,
    pub value_hint_kind: ValueHint,
    pub key_metavar: Option<String>,
    pub value_metavar: Option<String>,
    pub allowed_values_style: AllowedValuesStyle,
    pub allowed_value_labels: Option<Vec<String>>,
    pub requires: Vec<String>,
    pub conflicts_with: Vec<String>,
    pub validator: Option<ValidatorFn>,
    pub is_hidden: bool,
}

impl fmt::Debug for Flag {
    fn fmt(&self, f: &mut fmt::Formatter<'_>) -> fmt::Result {
        f.debug_struct("Flag")
            .field("name", &self.name)
            .field("short", &self.short)
            .field("value_type", &self.value_type)
            .field("required", &self.required)
            .field("persistent", &self.persistent)
            .finish()
    }
}

impl Flag {
    fn with_type(name: impl Into<String>, value_type: FlagType) -> Self {
        Self {
            name: name.into(),
            short: None,
            brief: String::new(),
            description: String::new(),
            value_type,
            required: false,
            persistent: false,
            negatable: false,
            env: EnvSource::None,
            default_value: None,
            allowed_values: None,
            allowed_keys: None,
            value_hint: None,
            value_hint_kind: ValueHint::Any,
            key_metavar: None,
            value_metavar: None,
            allowed_values_style: AllowedValuesStyle::Auto,
            allowed_value_labels: None,
            requires: Vec::new(),
            conflicts_with: Vec::new(),
            validator: None,
            is_hidden: false,
        }
    }

    pub fn bool(name: impl Into<String>) -> Self {
        Self::with_type(name, FlagType::Bool)
    }

    /// Creates a repeatable count flag (e.g. `-v`, `-vv`, `-vvv`).
    pub fn count(name: impl Into<String>) -> Self {
        Self::with_type(name, FlagType::Count)
    }

    pub fn string(name: impl Into<String>) -> Self {
        Self::with_type(name, FlagType::String)
    }

    pub fn int(name: impl Into<String>) -> Self {
        Self::with_type(name, FlagType::Int)
    }

    pub fn float(name: impl Into<String>) -> Self {
        Self::with_type(name, FlagType::Float)
    }

    pub fn string_list(name: impl Into<String>) -> Self {
        Self::with_type(name, FlagType::StringList)
    }

    pub fn key_value_list(name: impl Into<String>) -> Self {
        Self::with_type(name, FlagType::KeyValueList)
    }

    pub fn enum_flag(
        name: impl Into<String>,
        allowed: impl IntoIterator<Item = impl Into<String>>,
    ) -> Self {
        let mut flag = Self::with_type(name, FlagType::EnumValue);
        flag.allowed_values = Some(allowed.into_iter().map(Into::into).collect());
        flag
    }

    pub fn short(mut self, ch: char) -> Self {
        self.short = Some(ch);
        self
    }

    pub fn brief(mut self, brief: impl Into<String>) -> Self {
        self.brief = brief.into();
        self
    }

    pub fn description(mut self, description: impl Into<String>) -> Self {
        self.description = description.into();
        self
    }

    pub fn required(mut self, required: bool) -> Self {
        self.required = required;
        self
    }

    pub fn persistent(mut self, persistent: bool) -> Self {
        self.persistent = persistent;
        self
    }

    pub fn negatable(mut self, negatable: bool) -> Self {
        self.negatable = negatable;
        self
    }

    pub fn env(mut self, env: EnvSource) -> Self {
        self.env = env;
        self
    }

    pub fn default_bool(mut self, value: bool) -> Self {
        self.default_value = Some(DefaultValue::Bool(value));
        self
    }

    pub fn default_string(mut self, value: impl Into<String>) -> Self {
        self.default_value = Some(DefaultValue::String(value.into()));
        self
    }

    pub fn default_int(mut self, value: i64) -> Self {
        self.default_value = Some(DefaultValue::Int(value));
        self
    }

    pub fn default_float(mut self, value: f64) -> Self {
        self.default_value = Some(DefaultValue::Float(value));
        self
    }

    pub fn default_enum(mut self, value: impl Into<String>) -> Self {
        self.default_value = Some(DefaultValue::EnumValue(value.into()));
        self
    }

    pub fn value_hint(mut self, hint: impl Into<String>) -> Self {
        self.value_hint = Some(hint.into());
        self
    }

    pub fn completion_hint(mut self, hint: ValueHint) -> Self {
        self.value_hint_kind = hint;
        self
    }

    pub fn requires(mut self, flag_name: impl Into<String>) -> Self {
        self.requires.push(flag_name.into());
        self
    }

    pub fn conflicts_with(mut self, flag_name: impl Into<String>) -> Self {
        self.conflicts_with.push(flag_name.into());
        self
    }

    pub fn validator<F>(mut self, f: F) -> Self
    where
        F: Fn(&str) -> Result<(), String> + Send + Sync + 'static,
    {
        self.validator = Some(Arc::new(f));
        self
    }

    pub fn allowed_values(mut self, values: impl IntoIterator<Item = impl Into<String>>) -> Self {
        self.allowed_values = Some(values.into_iter().map(Into::into).collect());
        self
    }

    pub fn allowed_keys(mut self, keys: impl IntoIterator<Item = impl Into<String>>) -> Self {
        self.allowed_keys = Some(keys.into_iter().map(Into::into).collect());
        self
    }

    pub fn hidden(mut self, hidden: bool) -> Self {
        self.is_hidden = hidden;
        self
    }

    /// Resolves the environment variable name for this flag given an optional app `env_prefix`.
    pub fn resolved_env_var(&self, env_prefix: &str) -> Option<String> {
        match &self.env {
            EnvSource::None => None,
            EnvSource::Named(name) => Some(name.clone()),
            EnvSource::Derived => {
                let normalized = self.name.replace('-', "_").to_ascii_uppercase();
                if env_prefix.is_empty() {
                    Some(normalized)
                } else {
                    Some(format!(
                        "{}_{}",
                        env_prefix.to_ascii_uppercase(),
                        normalized
                    ))
                }
            }
        }
    }

    pub fn metavar(&self) -> String {
        if let Some(hint) = &self.value_hint {
            return hint.clone();
        }
        match self.value_type {
            FlagType::Bool | FlagType::Count => String::new(),
            FlagType::String => "STRING".to_string(),
            FlagType::Int => "INT".to_string(),
            FlagType::Float => "FLOAT".to_string(),
            FlagType::StringList => "STRING...".to_string(),
            FlagType::KeyValueList => {
                let k = self.key_metavar.as_deref().unwrap_or("KEY");
                let v = self.value_metavar.as_deref().unwrap_or("VALUE");
                format!("{k}={v}")
            }
            FlagType::EnumValue => "VALUE".to_string(),
        }
    }
}

/// Descriptor for a positional command-line argument.
#[derive(Clone)]
pub struct Positional {
    pub name: String,
    pub brief: String,
    pub description: String,
    pub required: bool,
    pub variadic: bool,
    pub allowed_values: Option<Vec<String>>,
    pub allowed_values_style: AllowedValuesStyle,
    pub allowed_value_labels: Option<Vec<String>>,
    pub value_hint_kind: ValueHint,
    pub validator: Option<ValidatorFn>,
    pub default_hint: String,
}

impl fmt::Debug for Positional {
    fn fmt(&self, f: &mut fmt::Formatter<'_>) -> fmt::Result {
        f.debug_struct("Positional")
            .field("name", &self.name)
            .field("required", &self.required)
            .field("variadic", &self.variadic)
            .finish()
    }
}

impl Positional {
    pub fn new(name: impl Into<String>) -> Self {
        Self {
            name: name.into(),
            brief: String::new(),
            description: String::new(),
            required: false,
            variadic: false,
            allowed_values: None,
            allowed_values_style: AllowedValuesStyle::Auto,
            allowed_value_labels: None,
            value_hint_kind: ValueHint::Any,
            validator: None,
            default_hint: String::new(),
        }
    }

    pub fn brief(mut self, brief: impl Into<String>) -> Self {
        self.brief = brief.into();
        self
    }

    pub fn description(mut self, description: impl Into<String>) -> Self {
        self.description = description.into();
        self
    }

    pub fn required(mut self, required: bool) -> Self {
        self.required = required;
        self
    }

    pub fn variadic(mut self, variadic: bool) -> Self {
        self.variadic = variadic;
        self
    }

    pub fn allowed_values(mut self, values: impl IntoIterator<Item = impl Into<String>>) -> Self {
        self.allowed_values = Some(values.into_iter().map(Into::into).collect());
        self
    }

    pub fn completion_hint(mut self, hint: ValueHint) -> Self {
        self.value_hint_kind = hint;
        self
    }

    pub fn validator<F>(mut self, f: F) -> Self
    where
        F: Fn(&str) -> Result<(), String> + Send + Sync + 'static,
    {
        self.validator = Some(Arc::new(f));
        self
    }

    pub fn default_hint(mut self, hint: impl Into<String>) -> Self {
        self.default_hint = hint.into();
        self
    }
}

/// Help output subcommand grouping bucket.
#[derive(Debug, Clone, PartialEq, Eq)]
pub struct CommandGroup {
    pub id: String,
    pub title: String,
}

/// Lifecycle hooks attached to a `Command`.
#[derive(Default, Clone)]
pub struct Hooks {
    pub persistent_pre_run: Option<HookFn>,
    pub pre_run: Option<HookFn>,
    pub run: Option<HookFn>,
    pub post_run: Option<HookFn>,
    pub persistent_post_run: Option<HookFn>,
}

impl fmt::Debug for Hooks {
    fn fmt(&self, f: &mut fmt::Formatter<'_>) -> fmt::Result {
        f.debug_struct("Hooks")
            .field("persistent_pre_run", &self.persistent_pre_run.is_some())
            .field("pre_run", &self.pre_run.is_some())
            .field("run", &self.run.is_some())
            .field("post_run", &self.post_run.is_some())
            .field("persistent_post_run", &self.persistent_post_run.is_some())
            .finish()
    }
}

/// A node in a Vivace command tree.
#[derive(Debug, Clone)]
pub struct Command {
    pub name: String,
    pub display_name: String,
    pub tagline: String,
    pub brief: String,
    pub description: String,
    pub version: Option<String>,
    pub author_name: String,
    pub author_email: String,
    pub git_branch: String,
    pub git_commit: String,
    pub source_date: String,
    pub env_prefix: String,
    pub usage_override: Option<String>,
    pub group_id: Option<String>,
    pub is_hidden: bool,
    pub is_built_in: bool,
    pub help_on_empty_args: bool,
    pub aliases: Vec<String>,
    pub flags: Vec<Flag>,
    pub positionals: Vec<Positional>,
    pub min_positionals: Option<usize>,
    pub max_positionals: Option<usize>,
    pub mutually_exclusive: Vec<Vec<String>>,
    pub groups: Vec<CommandGroup>,
    pub examples: Vec<CliExample>,
    pub subcommands: Vec<Command>,
    pub hooks: Hooks,
}

impl Command {
    pub fn new(name: impl Into<String>) -> Self {
        let name = name.into();
        Self {
            display_name: name.clone(),
            name,
            tagline: String::new(),
            brief: String::new(),
            description: String::new(),
            version: None,
            author_name: String::new(),
            author_email: String::new(),
            git_branch: String::new(),
            git_commit: String::new(),
            source_date: String::new(),
            env_prefix: String::new(),
            usage_override: None,
            group_id: None,
            is_hidden: false,
            is_built_in: false,
            help_on_empty_args: false,
            aliases: Vec::new(),
            flags: Vec::new(),
            positionals: Vec::new(),
            min_positionals: None,
            max_positionals: None,
            mutually_exclusive: Vec::new(),
            groups: Vec::new(),
            examples: Vec::new(),
            subcommands: Vec::new(),
            hooks: Hooks::default(),
        }
    }

    pub fn brief(mut self, brief: impl Into<String>) -> Self {
        self.brief = brief.into();
        self
    }

    pub fn description(mut self, description: impl Into<String>) -> Self {
        self.description = description.into();
        self
    }

    pub fn group(mut self, group_id: impl Into<String>) -> Self {
        self.group_id = Some(group_id.into());
        self
    }

    pub fn hidden(mut self, hidden: bool) -> Self {
        self.is_hidden = hidden;
        self
    }

    pub fn help_on_empty_args(mut self, enabled: bool) -> Self {
        self.help_on_empty_args = enabled;
        self
    }

    pub fn set_help_on_empty_args(&mut self, enabled: bool) {
        self.help_on_empty_args = enabled;
    }

    pub fn alias(mut self, alias: impl Into<String>) -> Self {
        self.aliases.push(alias.into());
        self
    }

    pub fn aliases(mut self, aliases: impl IntoIterator<Item = impl Into<String>>) -> Self {
        self.aliases.extend(aliases.into_iter().map(Into::into));
        self
    }

    pub fn flag(mut self, flag: Flag) -> Self {
        self.flags.push(flag);
        self
    }

    pub fn add_flag(&mut self, flag: Flag) {
        self.flags.push(flag);
    }

    pub fn positional(mut self, positional: Positional) -> Self {
        self.positionals.push(positional);
        self
    }

    pub fn add_positional(&mut self, positional: Positional) {
        self.positionals.push(positional);
    }

    pub fn positional_bounds(mut self, min: Option<usize>, max: Option<usize>) -> Self {
        self.min_positionals = min;
        self.max_positionals = max;
        self
    }

    pub fn mutually_exclusive(
        mut self,
        group: impl IntoIterator<Item = impl Into<String>>,
    ) -> Self {
        self.mutually_exclusive
            .push(group.into_iter().map(Into::into).collect());
        self
    }

    pub fn add_group(&mut self, id: impl Into<String>, title: impl Into<String>) {
        self.groups.push(CommandGroup {
            id: id.into(),
            title: title.into(),
        });
    }

    pub fn example(mut self, example: CliExample) -> Self {
        self.examples.push(example);
        self
    }

    pub fn subcommand(mut self, sub: Command) -> Self {
        self.subcommands.push(sub);
        self
    }

    pub fn add_subcommand(&mut self, sub: Command) {
        self.subcommands.push(sub);
    }

    pub fn run<F>(mut self, handler: F) -> Self
    where
        F: Fn(&ParseContext) -> Result<(), Box<dyn std::error::Error + Send + Sync>>
            + Send
            + Sync
            + 'static,
    {
        self.hooks.run = Some(Arc::new(handler));
        self
    }

    pub fn pre_run<F>(mut self, handler: F) -> Self
    where
        F: Fn(&ParseContext) -> Result<(), Box<dyn std::error::Error + Send + Sync>>
            + Send
            + Sync
            + 'static,
    {
        self.hooks.pre_run = Some(Arc::new(handler));
        self
    }

    pub fn post_run<F>(mut self, handler: F) -> Self
    where
        F: Fn(&ParseContext) -> Result<(), Box<dyn std::error::Error + Send + Sync>>
            + Send
            + Sync
            + 'static,
    {
        self.hooks.post_run = Some(Arc::new(handler));
        self
    }

    /// Validates command configuration recursively (duplicate flags, variadic rules, etc.).
    pub fn validate(&self) -> Result<(), VivaceError> {
        let mut seen_names = std::collections::HashSet::new();
        let mut seen_shorts = std::collections::HashSet::new();
        for flag in &self.flags {
            if !seen_names.insert(flag.name.as_str()) {
                return Err(VivaceError::DuplicateFlag(flag.name.clone()));
            }
            if let Some(ch) = flag.short {
                if !seen_shorts.insert(ch) {
                    return Err(VivaceError::DuplicateShortFlag(ch));
                }
            }
            if flag.negatable && flag.value_type != FlagType::Bool {
                return Err(VivaceError::InvalidFlagConfiguration(format!(
                    "only boolean flags can be negatable: --{}",
                    flag.name
                )));
            }
        }

        let mut saw_variadic = false;
        for (idx, pos) in self.positionals.iter().enumerate() {
            if pos.variadic {
                if saw_variadic {
                    return Err(VivaceError::MultipleVariadicPositionals);
                }
                if idx + 1 != self.positionals.len() {
                    return Err(VivaceError::VariadicMustBeLast);
                }
                saw_variadic = true;
            }
        }

        let mut seen_sub_names = std::collections::HashSet::new();
        for sub in &self.subcommands {
            if !seen_sub_names.insert(sub.name.as_str()) {
                return Err(VivaceError::DuplicateAlias(sub.name.clone()));
            }
            for alias in &sub.aliases {
                if !seen_sub_names.insert(alias.as_str()) {
                    return Err(VivaceError::DuplicateAlias(alias.clone()));
                }
            }
            sub.validate()?;
        }

        Ok(())
    }

    /// Finds a direct subcommand matching `name` (by canonical name or alias).
    pub fn find_subcommand(&self, name: &str) -> Option<&Command> {
        self.subcommands
            .iter()
            .find(|sub| sub.name == name || sub.aliases.iter().any(|a| a == name))
    }

    pub fn find_subcommand_mut(&mut self, name: &str) -> Option<&mut Command> {
        self.subcommands
            .iter_mut()
            .find(|sub| sub.name == name || sub.aliases.iter().any(|a| a == name))
    }

    /// Walks a command path (starting after root) and returns the chain of commands from root to leaf.
    pub fn resolve_chain<'a>(&'a self, path: &[String]) -> Vec<&'a Command> {
        let mut chain = vec![self];
        let mut current = self;
        for segment in path.iter().skip(1) {
            if let Some(sub) = current.find_subcommand(segment) {
                chain.push(sub);
                current = sub;
            } else {
                break;
            }
        }
        chain
    }
}
