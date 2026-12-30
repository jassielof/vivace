use crate::command::{Command, Flag, Positional};

/// Supported shells for completion script generation.
#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum Shell {
    Bash,
    Zsh,
    Fish,
    PowerShell,
    Nushell,
}

impl Shell {
    pub fn parse(name: &str) -> Option<Self> {
        match name.to_ascii_lowercase().as_str() {
            "bash" => Some(Self::Bash),
            "zsh" => Some(Self::Zsh),
            "fish" => Some(Self::Fish),
            "powershell" | "pwsh" | "ps1" => Some(Self::PowerShell),
            "nu" | "nushell" => Some(Self::Nushell),
            _ => None,
        }
    }

    pub fn detect() -> Option<Self> {
        if let Ok(shell) = std::env::var("SHELL") {
            let lower = shell.to_ascii_lowercase();
            if lower.contains("zsh") {
                return Some(Self::Zsh);
            }
            if lower.contains("fish") {
                return Some(Self::Fish);
            }
            if lower.contains("bash") {
                return Some(Self::Bash);
            }
            if lower.contains("nu") {
                return Some(Self::Nushell);
            }
        }
        if std::env::var("PSModulePath").is_ok() {
            return Some(Self::PowerShell);
        }
        None
    }
}

/// Renders a completion script for `root` targeting `shell`.
pub fn render(root: &Command, shell: Shell) -> String {
    let bin = &root.name;
    match shell {
        Shell::Bash => format!(
            r#"_{bin}_completions() {{
  local cur="${{COMP_WORDS[COMP_CWORD]}}"
  local suggestions
  suggestions="$({bin} __complete "${{COMP_WORDS[@]:1}}" 2>/dev/null | cut -f1)"
  COMPREPLY=($(compgen -W "$suggestions" -- "$cur"))
}}
complete -F _{bin}_completions {bin}
"#
        ),
        Shell::Zsh => format!(
            r#"#compdef {bin}
_{bin}() {{
  local -a completions
  completions=("${{(@f)$({bin} __complete "${{words[@]:2}}" 2>/dev/null)}}")
  _describe 'command' completions
}}
compdef _{bin} {bin}
"#
        ),
        Shell::Fish => format!(
            r#"complete -c {bin} -f -a '({bin} __complete (commandline -opc)[2..-1] (commandline -ct) 2>/dev/null)'
"#
        ),
        Shell::PowerShell => format!(
            r#"Register-ArgumentCompleter -Native -CommandName '{bin}' -ScriptBlock {{
  param($wordToComplete, $commandAst, $cursorPosition)
  $tokens = @($commandAst.CommandElements | Select-Object -Skip 1 | ForEach-Object {{ $_.Extent.Text }})
  & '{bin}' __complete @tokens | ForEach-Object {{
    $parts = $_ -split "`t", 2
    [System.Management.Automation.CompletionResult]::new($parts[0], $parts[0], 'ParameterValue', $(if ($parts.Length -gt 1) {{ $parts[1] }} else {{ $parts[0] }}))
  }}
}}
"#
        ),
        Shell::Nushell => format!(
            r#"let external_completer = {{|spans|
  ^{bin} __complete ...($spans | skip 1) | lines | each {{|line|
    let parts = ($line | split row "\t")
    {{ value: ($parts | get 0), description: ($parts | get -i 1 | default "") }}
  }}
}}
"#
        ),
    }
}

/// Computes dynamic tab-completion suggestions (`value\tdescription` lines) for `__complete`.
pub fn dynamic_suggestions(root: &Command, args: &[String]) -> String {
    let mut current = root;
    let mut prefix = "";

    for (idx, arg) in args.iter().enumerate() {
        let is_last = idx + 1 == args.len();
        if is_last {
            prefix = arg.as_str();
            break;
        }
        if !arg.starts_with('-') {
            if let Some(sub) = current.find_subcommand(arg) {
                current = sub;
            }
        }
    }

    let mut lines = Vec::new();
    if prefix.starts_with('-') {
        for flag in &current.flags {
            if flag.is_hidden {
                continue;
            }
            let long = format!("--{}", flag.name);
            if long.starts_with(prefix) {
                lines.push(format!("{long}\t{}", flag.brief));
            }
        }
        if "--help".starts_with(prefix) {
            lines.push("--help\tPrint help".to_string());
        }
    } else {
        for sub in &current.subcommands {
            if sub.is_hidden {
                continue;
            }
            if sub.name.starts_with(prefix) {
                lines.push(format!("{}\t{}", sub.name, sub.brief));
            }
        }
    }

    if lines.is_empty() {
        String::new()
    } else {
        lines.join("\n") + "\n"
    }
}

/// Builds the built-in `completion` subcommand descriptor.
pub fn built_in_command(root_snapshot: Command) -> Command {
    let mut cmd = Command::new("completion")
        .brief("Generate shell completion scripts")
        .alias("completions")
        .positional(
            Positional::new("shell")
                .brief("Target shell (bash, zsh, fish, powershell, nushell). Auto-detected if omitted.")
                .allowed_values(["bash", "zsh", "fish", "powershell", "nushell"]),
        )
        .flag(Flag::bool("help-shell").hidden(true))
        .run(move |ctx| {
            let shell = match ctx.positional(0) {
                Some(name) => Shell::parse(name).ok_or_else(|| {
                    crate::error::VivaceError::InvalidAllowedValue {
                        target: "<shell>".to_string(),
                        value: name.to_string(),
                    }
                })?,
                None => Shell::detect().unwrap_or(Shell::Bash),
            };
            print!("{}", render(&root_snapshot, shell));
            Ok(())
        });
    cmd.is_built_in = true;
    cmd
}
