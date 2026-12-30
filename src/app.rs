use std::collections::HashMap;
use std::ffi::OsString;
use std::io::{IsTerminal, Write};

use lipgloss::{Color, Style};

use crate::command::Command;
use crate::completions::{self, Shell};
use crate::context::ParseContext;
use crate::docs;
use crate::error::VivaceError;
use crate::help::{self, HelpMode};
use crate::markup::ColorMode;
use crate::parser;

/// Selects where an author field's value comes from.
#[derive(Debug, Clone, PartialEq, Eq, Default)]
pub enum AuthorSource {
    Custom(String),
    #[default]
    None,
}

/// Configuration options for initializing a `Vivace` [`App`].
#[derive(Debug, Clone, Default)]
pub struct AppOptions {
    pub name: String,
    pub display_name: Option<String>,
    pub tagline: String,
    pub brief: String,
    pub description: String,
    pub version: Option<String>,
    pub author_name: AuthorSource,
    pub author_email: AuthorSource,
    pub source_date: String,
    pub env_prefix: String,
    pub commit: String,
    pub branch: String,
}

impl AppOptions {
    pub fn new(name: impl Into<String>) -> Self {
        Self {
            name: name.into(),
            ..Self::default()
        }
    }

    pub fn display_name(mut self, value: impl Into<String>) -> Self {
        self.display_name = Some(value.into());
        self
    }

    pub fn tagline(mut self, value: impl Into<String>) -> Self {
        self.tagline = value.into();
        self
    }

    pub fn brief(mut self, value: impl Into<String>) -> Self {
        self.brief = value.into();
        self
    }

    pub fn description(mut self, value: impl Into<String>) -> Self {
        self.description = value.into();
        self
    }

    pub fn version(mut self, value: impl Into<String>) -> Self {
        self.version = Some(value.into());
        self
    }

    pub fn env_prefix(mut self, value: impl Into<String>) -> Self {
        self.env_prefix = value.into();
        self
    }
}

/// High-level application orchestrator for Vivace.
pub struct App {
    root: Command,
    environment: Option<HashMap<String, String>>,
    completions_enabled: bool,
    docs_enabled: bool,
    built_ins_registered: bool,
}

impl App {
    pub fn new(options: AppOptions) -> Self {
        let mut root = Command::new(&options.name);
        root.display_name = options.display_name.unwrap_or(options.name);
        root.tagline = options.tagline;
        root.brief = options.brief;
        root.description = options.description;
        root.version = options.version.filter(|v| !v.is_empty());
        root.author_name = match options.author_name {
            AuthorSource::Custom(v) => v,
            AuthorSource::None => String::new(),
        };
        root.author_email = match options.author_email {
            AuthorSource::Custom(v) => v,
            AuthorSource::None => String::new(),
        };
        root.source_date = options.source_date;
        root.env_prefix = options.env_prefix;
        root.git_commit = options.commit;
        root.git_branch = options.branch;

        Self {
            root,
            environment: None,
            completions_enabled: true,
            docs_enabled: true,
            built_ins_registered: false,
        }
    }

    pub fn root(&self) -> &Command {
        &self.root
    }

    pub fn root_mut(&mut self) -> &mut Command {
        &mut self.root
    }

    pub fn set_environment(&mut self, env: Option<HashMap<String, String>>) {
        self.environment = env;
    }

    pub fn set_completions_enabled(&mut self, enabled: bool) {
        self.completions_enabled = enabled;
    }

    pub fn set_docs_enabled(&mut self, enabled: bool) {
        self.docs_enabled = enabled;
    }

    /// Parses explicit argv tokens (excluding argv[0]) and returns the resulting [`ParseContext`].
    pub fn parse_from(&mut self, argv: &[&str]) -> Result<ParseContext, VivaceError> {
        self.ensure_built_ins();
        let owned: Vec<String> = argv.iter().map(|s| (*s).to_string()).collect();
        let env_map = self
            .environment
            .clone()
            .unwrap_or_else(|| std::env::vars().collect());
        parser::parse(&self.root, &owned, Some(&env_map))
    }

    /// Parses and executes command hooks for explicit argv input (excluding argv[0]).
    pub fn execute_from(
        &mut self,
        argv: &[String],
    ) -> Result<(), Box<dyn std::error::Error + Send + Sync>> {
        let os_argv: Vec<OsString> = argv.iter().map(OsString::from).collect();
        self.execute_from_os(&os_argv)
    }

    /// Parses and executes command hooks for OS-native argv input (preserving non-UTF-8 paths).
    pub fn execute_from_os(
        &mut self,
        argv: &[OsString],
    ) -> Result<(), Box<dyn std::error::Error + Send + Sync>> {
        self.ensure_built_ins();

        let utf8_argv: Vec<String> = argv
            .iter()
            .map(|s| s.to_string_lossy().into_owned())
            .collect();

        if self.completions_enabled && utf8_argv.first().map(String::as_str) == Some("__complete") {
            let output = completions::dynamic_suggestions(&self.root, &utf8_argv[1..]);
            print!("{output}");
            return Ok(());
        }

        if argv.is_empty() && self.root.help_on_empty_args {
            let root_name = self.root.name.clone();
            self.print_help(std::slice::from_ref(&root_name));
            return Ok(());
        }

        let env_map = self
            .environment
            .clone()
            .unwrap_or_else(|| std::env::vars().collect());

        let ctx = match parser::parse_os(&self.root, argv, Some(&env_map)) {
            Ok(ctx) => ctx,
            Err(err) => {
                if err.is_parse_error() {
                    let diag = parser::diagnose_error(&self.root, &utf8_argv, &err);
                    self.print_diagnostic(&diag);
                }
                return Err(Box::new(err));
            }
        };

        if ctx.help_requested {
            self.print_help(&ctx.command_path);
            return Ok(());
        }
        if ctx.short_help_requested {
            self.print_short_help(&ctx.command_path);
            return Ok(());
        }
        if ctx.version_requested {
            self.print_version();
            return Ok(());
        }

        let chain = self.root.resolve_chain(&ctx.command_path);
        for cmd in &chain {
            if let Some(hook) = &cmd.hooks.persistent_pre_run {
                hook(&ctx)?;
            }
        }
        if let Some(leaf) = chain.last() {
            if let Some(hook) = &leaf.hooks.pre_run {
                hook(&ctx)?;
            }
            if let Some(hook) = &leaf.hooks.run {
                hook(&ctx)?;
            }
            if let Some(hook) = &leaf.hooks.post_run {
                hook(&ctx)?;
            }
        }
        for cmd in chain.iter().rev() {
            if let Some(hook) = &cmd.hooks.persistent_post_run {
                hook(&ctx)?;
            }
        }

        Ok(())
    }

    /// Parses and executes command hooks using `std::env::args_os()`.
    pub fn execute_process(&mut self) -> Result<(), Box<dyn std::error::Error + Send + Sync>> {
        let argv: Vec<OsString> = std::env::args_os().skip(1).collect();
        self.execute_from_os(&argv)
    }

    pub fn render_help(&mut self, command_path: &[String], mode: HelpMode) -> String {
        self.ensure_built_ins();
        let chain = self.root.resolve_chain(command_path);
        let color_mode = ColorMode::detect(std::io::stdout().is_terminal());
        help::render(&chain, color_mode, mode, None)
    }

    pub fn print_help(&mut self, command_path: &[String]) {
        let text = self.render_help(command_path, HelpMode::Full);
        let _ = std::io::stdout().write_all(text.as_bytes());
    }

    pub fn print_short_help(&mut self, command_path: &[String]) {
        let text = self.render_help(command_path, HelpMode::Short);
        let _ = std::io::stdout().write_all(text.as_bytes());
    }

    pub fn print_diagnostic(&self, diag: &parser::Diagnostic) {
        let color_mode = ColorMode::detect(std::io::stderr().is_terminal());
        let err_prefix = match color_mode {
            ColorMode::Plain => "error:".to_string(),
            ColorMode::Styled => Style::new()
                .bold(true)
                .foreground(Color::from("1"))
                .render("error:"),
        };
        eprintln!("{err_prefix} {}", diag.message);
        if let Some(usage) = &diag.usage {
            let usage_prefix = match color_mode {
                ColorMode::Plain => "usage:".to_string(),
                ColorMode::Styled => Style::new()
                    .bold(true)
                    .foreground(Color::from("6"))
                    .render("usage:"),
            };
            eprintln!("{usage_prefix} {usage}");
        }
        if let Some(hint) = &diag.hint {
            let hint_prefix = match color_mode {
                ColorMode::Plain => "hint:".to_string(),
                ColorMode::Styled => Style::new().foreground(Color::from("3")).render("hint:"),
            };
            eprintln!("{hint_prefix} {hint}");
        }
    }

    pub fn print_error(&self, message: &str, hint: Option<&str>) {
        self.print_diagnostic(&parser::Diagnostic {
            message: message.to_string(),
            usage: None,
            hint: hint.map(str::to_string),
        });
    }

    pub fn formatted_version(&self) -> Option<String> {
        let has_commit = !self.root.git_commit.is_empty();
        let has_branch = !self.root.git_branch.is_empty();
        match &self.root.version {
            Some(v) => {
                if has_branch && has_commit {
                    Some(format!(
                        "{v} ({}@{})",
                        self.root.git_branch, self.root.git_commit
                    ))
                } else if has_branch {
                    Some(format!("{v} ({})", self.root.git_branch))
                } else if has_commit {
                    Some(format!("{v} ({})", self.root.git_commit))
                } else {
                    Some(v.clone())
                }
            }
            None => {
                if has_branch && has_commit {
                    Some(format!("{}@{}", self.root.git_branch, self.root.git_commit))
                } else if has_branch {
                    Some(self.root.git_branch.clone())
                } else if has_commit {
                    Some(self.root.git_commit.clone())
                } else {
                    None
                }
            }
        }
    }

    pub fn print_version(&self) {
        if let Some(v) = self.formatted_version() {
            println!("{v}");
        }
    }

    pub fn generate_completions(&mut self, shell: Shell) -> String {
        self.ensure_built_ins();
        completions::render(&self.root, shell)
    }

    pub fn generate_docs(&mut self) -> String {
        self.ensure_built_ins();
        docs::render_asciidoc(&self.root)
    }

    fn ensure_built_ins(&mut self) {
        if self.built_ins_registered {
            return;
        }
        self.built_ins_registered = true;

        if self.docs_enabled && self.root.find_subcommand("docs").is_none() {
            let snapshot = self.root.clone();
            self.root.add_subcommand(docs::built_in_command(snapshot));
        }
        if self.completions_enabled && self.root.find_subcommand("completion").is_none() {
            let snapshot = self.root.clone();
            self.root
                .add_subcommand(completions::built_in_command(snapshot));
        }
    }
}
