use crate::command::{Command, Flag, FlagType, Positional, ValueHint};
use crate::parser::{find_flag_in_chain, find_short_flag_in_chain, visible_flags};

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
        crate::shell_detect::detect_shell()
    }
}

/// Renders a completion script for `root` targeting `shell`, with native file/directory
/// completion fallback when `__complete` emits `__vivace_file__` or `__vivace_dir__`.
pub fn render(root: &Command, shell: Shell) -> String {
    let bin = &root.name;
    match shell {
        Shell::Bash => format!(
            r#"_{bin}_completions() {{
  local cur="${{COMP_WORDS[COMP_CWORD]}}"
  local raw
  raw="$({bin} __complete "${{COMP_WORDS[@]:1}}" 2>/dev/null)"
  if [[ "$raw" == "__vivace_file__" ]]; then
    COMPREPLY=($(compgen -f -- "$cur"))
    return
  fi
  if [[ "$raw" == "__vivace_dir__" ]]; then
    COMPREPLY=($(compgen -d -- "$cur"))
    return
  fi
  local suggestions
  suggestions="$(printf '%s\n' "$raw" | cut -f1)"
  COMPREPLY=($(compgen -W "$suggestions" -- "$cur"))
}}
complete -F _{bin}_completions {bin}
"#
        ),
        Shell::Zsh => format!(
            r#"#compdef {bin}
_{bin}() {{
  local raw
  raw="$({bin} __complete "${{words[@]:2}}" 2>/dev/null)"
  if [[ "$raw" == "__vivace_file__" ]]; then
    _files
    return
  fi
  if [[ "$raw" == "__vivace_dir__" ]]; then
    _files -/
    return
  fi
  local -a completions
  completions=("${{(@f)raw}}")
  _describe 'command' completions
}}
compdef _{bin} {bin}
"#
        ),
        Shell::Fish => format!(
            r#"function __{bin}_complete
  set -l raw ({bin} __complete (commandline -opc)[2..-1] (commandline -ct) 2>/dev/null)
  if test "$raw" = "__vivace_file__"
    __fish_complete_path (commandline -ct)
  else if test "$raw" = "__vivace_dir__"
    __fish_complete_directories (commandline -ct)
  else
    printf '%s\n' $raw
  end
end
complete -c {bin} -f -a '(__{bin}_complete)'
"#
        ),
        Shell::PowerShell => format!(
            r#"Register-ArgumentCompleter -Native -CommandName '{bin}' -ScriptBlock {{
  param($wordToComplete, $commandAst, $cursorPosition)
  $tokens = @($commandAst.CommandElements | Select-Object -Skip 1 | ForEach-Object {{ $_.Extent.Text }})
  $raw = & '{bin}' __complete @tokens 2>$null
  if ($raw -eq '__vivace_file__' -or $raw -eq '__vivace_dir__') {{
    $items = if ($raw -eq '__vivace_dir__') {{ Get-ChildItem -Directory -Path "$wordToComplete*" -ErrorAction SilentlyContinue }} else {{ Get-ChildItem -Path "$wordToComplete*" -ErrorAction SilentlyContinue }}
    $items | ForEach-Object {{ [System.Management.Automation.CompletionResult]::new($_.Name, $_.Name, 'ProviderItem', $_.FullName) }}
    return
  }}
  $raw | ForEach-Object {{
    $parts = $_ -split "`t", 2
    [System.Management.Automation.CompletionResult]::new($parts[0], $parts[0], 'ParameterValue', $(if ($parts.Length -gt 1) {{ $parts[1] }} else {{ $parts[0] }}))
  }}
}}
"#
        ),
        Shell::Nushell => render_nushell(root),
    }
}

fn render_nushell(root: &Command) -> String {
    let mut completers = String::new();
    let mut externs = String::new();
    let mut path = vec![root.name.as_str()];
    render_nushell_command(root, &mut path, &[], &mut completers, &mut externs);

    let mut out = String::new();
    if !completers.is_empty() {
        out.push_str(&completers);
        out.push('\n');
    }
    out.push_str(&externs);
    out
}

fn render_nushell_command<'a>(
    cmd: &'a Command,
    path: &mut Vec<&'a str>,
    inherited_flags: &[&'a Flag],
    completers: &mut String,
    externs: &mut String,
) {
    let full_cmd = path.join(" ");

    // Collect completer helpers for any allowed_values on this command's flags or positionals.
    for pos in &cmd.positionals {
        if let Some(allowed) = &pos.allowed_values {
            let fn_name = format!("nu-complete {full_cmd} {}", pos.name);
            write_nu_completer(completers, &fn_name, allowed);
        }
    }
    for flag in &cmd.flags {
        if !flag.is_hidden
            && let Some(allowed) = &flag.allowed_values
        {
            let fn_name = format!("nu-complete {full_cmd} {}", flag.name);
            write_nu_completer(completers, &fn_name, allowed);
        }
    }

    write_nu_extern(externs, &full_cmd, &full_cmd, cmd, inherited_flags);

    // Emit aliases at the same level so e.g. `voila amalg` completes identically.
    if path.len() > 1 {
        let parent_prefix = path[..path.len() - 1].join(" ");
        for alias in &cmd.aliases {
            let alias_cmd = format!("{parent_prefix} {alias}");
            write_nu_extern(externs, &alias_cmd, &full_cmd, cmd, inherited_flags);
        }
    }

    // Recurse into visible subcommands with persistent flags inherited.
    let mut next_inherited: Vec<&'a Flag> = inherited_flags.to_vec();
    for flag in &cmd.flags {
        if flag.persistent && !flag.is_hidden {
            next_inherited.push(flag);
        }
    }

    for sub in &cmd.subcommands {
        if sub.is_hidden {
            continue;
        }
        path.push(sub.name.as_str());
        render_nushell_command(sub, path, &next_inherited, completers, externs);
        path.pop();
    }
}

fn write_nu_completer(out: &mut String, fn_name: &str, allowed: &[String]) {
    out.push_str(&format!("def \"{fn_name}\" [] {{\n  [\n"));
    for val in allowed {
        let escaped = val.replace('\\', "\\\\").replace('"', "\\\"");
        out.push_str(&format!("    \"{escaped}\"\n"));
    }
    out.push_str("  ]\n}\n\n");
}

fn write_nu_extern(
    out: &mut String,
    cmd_name: &str,
    canonical_cmd: &str,
    cmd: &Command,
    inherited_flags: &[&Flag],
) {
    if !cmd.brief.is_empty() {
        out.push_str(&format!("# {}\n", single_line(&cmd.brief)));
    }
    out.push_str(&format!("export extern \"{cmd_name}\" [\n"));

    // Positionals
    for pos in &cmd.positionals {
        let nu_type = if pos.allowed_values.is_some() {
            format!("string@\"nu-complete {canonical_cmd} {}\"", pos.name)
        } else {
            nu_type_for_hint(pos.value_hint_kind).to_string()
        };
        let param = if pos.variadic {
            format!("...{}: {nu_type}", nu_ident(&pos.name))
        } else if pos.required {
            format!("{}: {nu_type}", nu_ident(&pos.name))
        } else {
            format!("{}?: {nu_type}", nu_ident(&pos.name))
        };
        if pos.brief.is_empty() {
            out.push_str(&format!("  {param}\n"));
        } else {
            out.push_str(&format!("  {param} # {}\n", single_line(&pos.brief)));
        }
    }

    // Own + inherited persistent flags
    let all_flags = inherited_flags
        .iter()
        .copied()
        .chain(cmd.flags.iter().filter(|f| !f.is_hidden));

    for flag in all_flags {
        let name_spec = match flag.short {
            Some(ch) => format!("--{}(-{ch})", flag.name),
            None => format!("--{}", flag.name),
        };
        let type_suffix = match flag.value_type {
            FlagType::Bool | FlagType::Count => String::new(),
            FlagType::Int => ": int".to_string(),
            FlagType::Float => ": number".to_string(),
            _ => {
                if flag.allowed_values.is_some() {
                    format!(": string@\"nu-complete {canonical_cmd} {}\"", flag.name)
                } else {
                    format!(": {}", nu_type_for_hint(flag.value_hint_kind))
                }
            }
        };
        if flag.brief.is_empty() {
            out.push_str(&format!("  {name_spec}{type_suffix}\n"));
        } else {
            out.push_str(&format!(
                "  {name_spec}{type_suffix} # {}\n",
                single_line(&flag.brief)
            ));
        }

        if flag.negatable && flag.value_type == FlagType::Bool {
            out.push_str(&format!("  --no-{} # Disable {}\n", flag.name, flag.name));
        }
    }

    out.push_str("  --help(-h) # Print help\n");
    out.push_str("]\n\n");
}

fn nu_type_for_hint(hint: ValueHint) -> &'static str {
    match hint {
        ValueHint::FilePath | ValueHint::ExecutablePath => "path",
        ValueHint::DirPath => "directory",
        _ => "string",
    }
}

fn nu_ident(name: &str) -> String {
    name.chars()
        .map(|c| {
            if c.is_ascii_alphanumeric() || c == '_' {
                c
            } else {
                '_'
            }
        })
        .collect()
}

fn single_line(s: &str) -> String {
    s.split_whitespace().collect::<Vec<_>>().join(" ")
}

/// Computes context-aware dynamic tab-completion suggestions for `__complete`.
///
/// Supports subcommands, inherited persistent flags, flag allowed values, positional
/// allowed values, and `ValueHint::FilePath` / `ValueHint::DirPath` directives.
pub fn dynamic_suggestions(root: &Command, args: &[String]) -> String {
    let mut chain = vec![root];
    let mut prefix = "";
    let mut positional_index = 0usize;
    let mut expecting_flag_value: Option<&Flag> = None;

    for (idx, arg) in args.iter().enumerate() {
        let is_last = idx + 1 == args.len();
        if is_last {
            prefix = arg.as_str();
            break;
        }

        if expecting_flag_value.is_some() {
            expecting_flag_value = None;
            continue;
        }

        if let Some(long) = arg.strip_prefix("--") {
            if !long.contains('=')
                && let Some(flag) = find_flag_in_chain(&chain, long)
                && !matches!(flag.value_type, FlagType::Bool | FlagType::Count)
            {
                expecting_flag_value = Some(flag);
            }
            continue;
        }

        if let Some(short) = arg.strip_prefix('-') {
            if short.len() == 1
                && let Some(ch) = short.chars().next()
                && let Some(flag) = find_short_flag_in_chain(&chain, ch)
                && !matches!(flag.value_type, FlagType::Bool | FlagType::Count)
            {
                expecting_flag_value = Some(flag);
            }
            continue;
        }

        let current = *chain.last().unwrap();
        if positional_index == 0
            && let Some(sub) = current.find_subcommand(arg)
        {
            chain.push(sub);
            continue;
        }
        positional_index += 1;
    }

    // 1. Completing the value of a preceding flag (e.g. `--format <TAB>` or `-o <TAB>`).
    if let Some(flag) = expecting_flag_value {
        if let Some(allowed) = &flag.allowed_values {
            return format_matching_values(allowed, prefix);
        }
        return format_hint_directive(flag.value_hint_kind);
    }

    // 2. Completing `--flag=value`.
    if let Some(body) = prefix.strip_prefix("--")
        && let Some((flag_name, val_prefix)) = body.split_once('=')
        && let Some(flag) = find_flag_in_chain(&chain, flag_name)
    {
        if let Some(allowed) = &flag.allowed_values {
            let lines: Vec<String> = allowed
                .iter()
                .filter(|v| v.starts_with(val_prefix))
                .map(|v| format!("--{flag_name}={v}"))
                .collect();
            return join_lines(&lines);
        }
        return format_hint_directive(flag.value_hint_kind);
    }

    // 3. Completing a flag name (including inherited persistent flags!).
    if prefix.starts_with('-') {
        let mut lines = Vec::new();
        for flag in visible_flags(&chain) {
            if flag.is_hidden {
                continue;
            }
            let long = format!("--{}", flag.name);
            if long.starts_with(prefix) {
                lines.push(format!("{long}\t{}", flag.brief));
            }
            if flag.negatable && flag.value_type == FlagType::Bool {
                let neg = format!("--no-{}", flag.name);
                if neg.starts_with(prefix) {
                    lines.push(format!("{neg}\tDisable {}", flag.name));
                }
            }
        }
        if "--help".starts_with(prefix) {
            lines.push("--help\tPrint help".to_string());
        }
        return join_lines(&lines);
    }

    // 4. Completing subcommands when at positional 0.
    let current = *chain.last().unwrap();
    let mut lines = Vec::new();
    if positional_index == 0 {
        for sub in &current.subcommands {
            if sub.is_hidden {
                continue;
            }
            if sub.name.starts_with(prefix) {
                lines.push(format!("{}\t{}", sub.name, sub.brief));
            }
        }
    }

    // 5. Completing active positional's allowed values or path hint.
    let pos_spec = current
        .positionals
        .get(positional_index)
        .or_else(|| current.positionals.last().filter(|p| p.variadic));
    if let Some(pos) = pos_spec {
        if let Some(allowed) = &pos.allowed_values {
            for val in allowed {
                if val.starts_with(prefix) {
                    lines.push(format!("{val}\t{}", pos.brief));
                }
            }
        } else if lines.is_empty() {
            return format_hint_directive(pos.value_hint_kind);
        }
    }

    join_lines(&lines)
}

fn format_matching_values(allowed: &[String], prefix: &str) -> String {
    let lines: Vec<String> = allowed
        .iter()
        .filter(|v| v.starts_with(prefix))
        .cloned()
        .collect();
    join_lines(&lines)
}

fn format_hint_directive(hint: ValueHint) -> String {
    match hint {
        ValueHint::FilePath | ValueHint::ExecutablePath => "__vivace_file__\n".to_string(),
        ValueHint::DirPath => "__vivace_dir__\n".to_string(),
        _ => String::new(),
    }
}

fn join_lines(lines: &[String]) -> String {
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
                .brief(
                    "Target shell (bash, zsh, fish, powershell, nushell). Auto-detected if omitted.",
                )
                .allowed_values(["bash", "zsh", "fish", "powershell", "nushell"]),
        )
        .flag(Flag::bool("help-shell").hidden(true))
        .run(move |ctx| {
            let shell = match ctx.positional(0) {
                Some(name) => Shell::parse(name).ok_or_else(|| {
                    crate::error::VivaceError::InvalidAllowedValue {
                        target: "<shell>".to_string(),
                        value: name.to_string(),
                        allowed: vec![
                            "bash".into(),
                            "zsh".into(),
                            "fish".into(),
                            "powershell".into(),
                            "nushell".into(),
                        ],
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
