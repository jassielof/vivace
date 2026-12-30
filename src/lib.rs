//! Vivace — a CLI parsing, help, completion, and documentation framework for Rust,
//! styled with [`lipgloss`].

pub mod app;
pub mod command;
pub mod completions;
pub mod context;
pub mod docs;
pub mod error;
pub mod help;
pub mod markup;
pub mod parser;
pub mod shell_detect;
pub mod suggest;
pub mod tokenizer;

pub use app::{App, AppOptions, AuthorSource};
pub use command::{
    AllowedValuesStyle, CliExample, Command, CommandGroup, DefaultValue, EnvSource, Flag, FlagType,
    Hooks, KeyValuePair, Positional, ValidatorFn, ValueHint,
};
pub use completions::Shell;
pub use context::{FlagValue, FromContext, ParseContext};
pub use error::VivaceError;
pub use help::HelpMode;
pub use lipgloss;
pub use markup::ColorMode;
