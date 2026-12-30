use lipgloss::{Color, Style};

use crate::command::{AllowedValuesStyle, Command, Flag, FlagType};
use crate::markup::{self, ColorMode};

/// Selects full (`--help`) or compact (`-h`) help output.
#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum HelpMode {
    Full,
    Short,
}

/// Detects the current terminal width, defaulting to 80 columns.
pub fn terminal_width() -> usize {
    if let Some((terminal_size::Width(w), _)) = terminal_size::terminal_size() {
        if w > 0 {
            return w as usize;
        }
    }
    if let Ok(cols) = std::env::var("COLUMNS") {
        if let Ok(w) = cols.parse::<usize>() {
            if w > 0 {
                return w;
            }
        }
    }
    80
}

fn styled(style: Style, text: &str, mode: ColorMode) -> String {
    match mode {
        ColorMode::Plain => text.to_string(),
        ColorMode::Styled => style.render(text),
    }
}

/// Renders help output for `command` (the last element in `chain`).
pub fn render(
    chain: &[&Command],
    color_mode: ColorMode,
    mode: HelpMode,
    width_override: Option<usize>,
) -> String {
    let command = *chain.last().expect("command chain must not be empty");
    let root = chain[0];
    let width = width_override.unwrap_or_else(terminal_width).max(40);
    let mut out = String::new();

    // Brief
    if !command.brief.is_empty() {
        let rendered = markup::render(&command.brief, color_mode);
        append_wrapped_prose(&mut out, &rendered, width, "");
        out.push('\n');
    }

    // Description (full mode only)
    if mode == HelpMode::Full && !command.description.is_empty() {
        if !out.is_empty() {
            out.push('\n');
        }
        let rendered = markup::render(&command.description, color_mode);
        append_wrapped_prose(&mut out, &rendered, width, "");
        out.push('\n');
    }

    // Aliases (full mode only)
    if mode == HelpMode::Full && !command.aliases.is_empty() {
        if !out.is_empty() {
            out.push('\n');
        }
        out.push_str(&styled(Style::new().bold(true), "Aliases:", color_mode));
        out.push('\n');
        for alias in &command.aliases {
            out.push_str("  ");
            out.push_str(&styled(
                Style::new().foreground(Color::from("6")).italic(true),
                alias,
                color_mode,
            ));
            out.push('\n');
        }
    }

    // Usage
    if !out.is_empty() {
        out.push('\n');
    }
    out.push_str(&styled(Style::new().bold(true), "Usage:", color_mode));
    out.push(' ');
    out.push_str(&format_usage(chain));
    out.push('\n');

    // Arguments
    if !command.positionals.is_empty() {
        out.push('\n');
        out.push_str(&styled(Style::new().bold(true), "Arguments:", color_mode));
        out.push('\n');
        let specs: Vec<String> = command
            .positionals
            .iter()
            .map(|p| {
                let mut s = if p.required {
                    format!("<{}>", p.name)
                } else {
                    format!("[{}]", p.name)
                };
                if p.variadic {
                    s.push_str("...");
                }
                s
            })
            .collect();
        let col_width = specs.iter().map(String::len).max().unwrap_or(0) + 2;

        for (pos, spec) in command.positionals.iter().zip(specs.iter()) {
            let styled_spec = styled(Style::new().foreground(Color::from("2")), spec, color_mode);
            let desc = markup::render(&pos.brief, color_mode);
            append_row(&mut out, &styled_spec, spec.len(), col_width, &desc, width);

            if mode == HelpMode::Full {
                if let Some(allowed) = &pos.allowed_values {
                    append_allowed_values(
                        &mut out,
                        allowed,
                        pos.allowed_values_style,
                        col_width + 2,
                        color_mode,
                    );
                }
            }
        }
    }

    // Options (always above Commands)
    out.push('\n');
    out.push_str(&styled(Style::new().bold(true), "Options:", color_mode));
    out.push('\n');

    let mut flag_rows: Vec<(String, String, Option<&Flag>)> = Vec::new();
    let last_idx = chain.len() - 1;
    for (idx, cmd) in chain.iter().enumerate() {
        for flag in &cmd.flags {
            if flag.is_hidden {
                continue;
            }
            if idx != last_idx && !flag.persistent {
                continue;
            }
            flag_rows.push((format_flag_spec(flag), flag.brief.clone(), Some(flag)));
        }
    }
    flag_rows.push(("-h, --help".to_string(), "Print help".to_string(), None));
    if chain.len() == 1
        && (root.version.as_ref().is_some_and(|v| !v.is_empty())
            || !root.git_commit.is_empty()
            || !root.git_branch.is_empty())
    {
        flag_rows.push((
            "-V, --version".to_string(),
            "Print version".to_string(),
            None,
        ));
    }

    let flag_col_width = flag_rows
        .iter()
        .map(|(spec, _, _)| spec.len())
        .max()
        .unwrap_or(0)
        + 2;

    for (spec, brief, flag_opt) in &flag_rows {
        let styled_spec = styled(Style::new().foreground(Color::from("2")), spec, color_mode);
        let mut desc = markup::render(brief, color_mode);
        if mode == HelpMode::Full {
            if let Some(flag) = flag_opt {
                let mut tags = Vec::new();
                if flag.required {
                    tags.push("required");
                }
                if matches!(
                    flag.value_type,
                    FlagType::Count | FlagType::StringList | FlagType::KeyValueList
                ) {
                    tags.push("repeatable");
                }
                if !tags.is_empty() {
                    let tag_text = format!("({})", tags.join(", "));
                    let styled_tag =
                        styled(Style::new().faint(true).italic(true), &tag_text, color_mode);
                    if !desc.is_empty() {
                        desc.push(' ');
                    }
                    desc.push_str(&styled_tag);
                }
            }
        }
        append_row(
            &mut out,
            &styled_spec,
            spec.len(),
            flag_col_width,
            &desc,
            width,
        );

        if mode == HelpMode::Full {
            if let Some(flag) = flag_opt {
                let indent = " ".repeat(flag_col_width + 2);
                if let Some(default) = &flag.default_value {
                    let label = styled(Style::new().faint(true), "Default:", color_mode);
                    let val = styled(
                        Style::new().foreground(Color::from("3")),
                        &default.display_string(),
                        color_mode,
                    );
                    out.push_str(&format!("{indent}{label} {val}\n"));
                }
                if let Some(env_var) = flag.resolved_env_var(&root.env_prefix) {
                    let label = styled(Style::new().faint(true), "Env:", color_mode);
                    let val = styled(
                        Style::new().foreground(Color::from("3")),
                        &env_var,
                        color_mode,
                    );
                    out.push_str(&format!("{indent}{label} {val}\n"));
                }
                if !flag.requires.is_empty() {
                    let label = styled(Style::new().faint(true), "Requires:", color_mode);
                    let reqs: Vec<String> = flag
                        .requires
                        .iter()
                        .map(|r| {
                            styled(
                                Style::new().foreground(Color::from("3")),
                                &format!("--{r}"),
                                color_mode,
                            )
                        })
                        .collect();
                    out.push_str(&format!("{indent}{label} {}\n", reqs.join(", ")));
                }
                if !flag.conflicts_with.is_empty() {
                    let label = styled(Style::new().faint(true), "Conflicts:", color_mode);
                    let confs: Vec<String> = flag
                        .conflicts_with
                        .iter()
                        .map(|c| {
                            styled(
                                Style::new().foreground(Color::from("3")),
                                &format!("--{c}"),
                                color_mode,
                            )
                        })
                        .collect();
                    out.push_str(&format!("{indent}{label} {}\n", confs.join(", ")));
                }
                if let Some(allowed) = &flag.allowed_values {
                    append_allowed_values(
                        &mut out,
                        allowed,
                        flag.allowed_values_style,
                        flag_col_width + 2,
                        color_mode,
                    );
                }
            }
        }
    }

    // Subcommands (grouped, ungrouped, then Built-in commands)
    let visible_subs: Vec<&Command> = command
        .subcommands
        .iter()
        .filter(|s| !s.is_hidden)
        .collect();

    if !visible_subs.is_empty() {
        let app_subs: Vec<&Command> = visible_subs
            .iter()
            .copied()
            .filter(|s| !s.is_built_in)
            .collect();
        let builtin_subs: Vec<&Command> = visible_subs
            .iter()
            .copied()
            .filter(|s| s.is_built_in)
            .collect();

        let cmd_col_width = visible_subs
            .iter()
            .map(|s| s.name.len())
            .max()
            .unwrap_or(0)
            .max(4)
            + 2;

        // Grouped application commands
        for group in &command.groups {
            let members: Vec<&Command> = app_subs
                .iter()
                .copied()
                .filter(|s| s.group_id.as_deref() == Some(group.id.as_str()))
                .collect();
            if members.is_empty() {
                continue;
            }
            out.push('\n');
            out.push_str(&styled(
                Style::new().bold(true),
                &format!("{}:", group.title),
                color_mode,
            ));
            out.push('\n');
            for sub in members {
                append_subcommand_row(&mut out, sub, cmd_col_width, width, color_mode);
            }
        }

        // Ungrouped application commands
        let ungrouped: Vec<&Command> = app_subs
            .iter()
            .copied()
            .filter(|s| s.group_id.is_none())
            .collect();
        if !ungrouped.is_empty() {
            out.push('\n');
            out.push_str(&styled(Style::new().bold(true), "Commands:", color_mode));
            out.push('\n');
            for sub in ungrouped {
                append_subcommand_row(&mut out, sub, cmd_col_width, width, color_mode);
            }
        }

        // Built-in commands + synthetic `help`
        out.push('\n');
        out.push_str(&styled(
            Style::new().bold(true),
            "Built-in commands:",
            color_mode,
        ));
        out.push('\n');
        for sub in builtin_subs {
            append_subcommand_row(&mut out, sub, cmd_col_width, width, color_mode);
        }
        if command.find_subcommand("help").is_none() {
            let styled_help = styled(
                Style::new().foreground(Color::from("6")),
                "help",
                color_mode,
            );
            append_row(
                &mut out,
                &styled_help,
                4,
                cmd_col_width,
                "Print this message or the help of the given subcommand(s)",
                width,
            );
        }
    }

    // Examples (full mode only)
    if mode == HelpMode::Full && !command.examples.is_empty() {
        out.push('\n');
        out.push_str(&styled(Style::new().bold(true), "Examples:", color_mode));
        out.push('\n');
        for ex in &command.examples {
            if !ex.description.is_empty() {
                out.push_str("  ");
                out.push_str(&styled(
                    Style::new().faint(true),
                    &ex.description,
                    color_mode,
                ));
                out.push('\n');
            }
            if !ex.command.is_empty() {
                out.push_str("    ");
                out.push_str(&ex.command);
                out.push('\n');
            }
        }
    }

    if !visible_subs.is_empty() {
        out.push('\n');
        let path_str = chain
            .iter()
            .map(|c| c.name.as_str())
            .collect::<Vec<_>>()
            .join(" ");
        out.push_str(&format!(
            "See '{path_str} help <subcommand>' for detailed help.\n"
        ));
    }

    out
}

pub fn format_usage(chain: &[&Command]) -> String {
    let command = *chain.last().unwrap();
    if let Some(custom) = &command.usage_override {
        return custom.clone();
    }
    let mut parts: Vec<String> = chain.iter().map(|c| c.name.clone()).collect();
    parts.push("[OPTIONS]".to_string());
    for pos in &command.positionals {
        let mut s = if pos.required {
            format!("<{}>", pos.name)
        } else {
            format!("[{}]", pos.name)
        };
        if pos.variadic {
            s.push_str("...");
        }
        parts.push(s);
    }
    if command.subcommands.iter().any(|s| !s.is_hidden) && command.positionals.is_empty() {
        parts.push("<COMMAND>".to_string());
    }
    parts.join(" ")
}

fn format_flag_spec(flag: &Flag) -> String {
    let long = if flag.negatable && flag.value_type == FlagType::Bool {
        format!("--[no-]{}", flag.name)
    } else {
        format!("--{}", flag.name)
    };
    let mut spec = match flag.short {
        Some(ch) => format!("-{ch}, {long}"),
        None => long,
    };
    let meta = flag.metavar();
    if !meta.is_empty() {
        spec.push_str(&format!(" <{meta}>"));
    }
    spec
}

fn append_subcommand_row(
    out: &mut String,
    sub: &Command,
    col_width: usize,
    width: usize,
    color_mode: ColorMode,
) {
    let styled_name = styled(
        Style::new().foreground(Color::from("6")),
        &sub.name,
        color_mode,
    );
    let mut desc = markup::render(&sub.brief, color_mode);
    if !sub.aliases.is_empty() {
        let label = if sub.aliases.len() == 1 {
            format!("(alias: {})", sub.aliases[0])
        } else {
            format!("(aliases: {})", sub.aliases.join(", "))
        };
        let note = styled(Style::new().faint(true).italic(true), &label, color_mode);
        if !desc.is_empty() {
            desc.push(' ');
        }
        desc.push_str(&note);
    }
    append_row(out, &styled_name, sub.name.len(), col_width, &desc, width);
}

fn append_row(
    out: &mut String,
    styled_key: &str,
    plain_key_len: usize,
    col_width: usize,
    desc: &str,
    width: usize,
) {
    let pad = col_width.saturating_sub(plain_key_len);
    out.push_str("  ");
    out.push_str(styled_key);
    if desc.is_empty() {
        out.push('\n');
        return;
    }
    let desc_width = width.saturating_sub(col_width + 2).max(20);
    let wrapped = wrap_words(desc, desc_width);
    let cont_indent = " ".repeat(col_width + 2);
    for (idx, line) in wrapped.iter().enumerate() {
        if idx == 0 {
            out.push_str(&" ".repeat(pad));
        } else {
            out.push_str(&cont_indent);
        }
        out.push_str(line);
        out.push('\n');
    }
}

fn append_allowed_values(
    out: &mut String,
    allowed: &[String],
    style: AllowedValuesStyle,
    indent_cols: usize,
    color_mode: ColorMode,
) {
    let indent = " ".repeat(indent_cols);
    let use_bullets = match style {
        AllowedValuesStyle::BulletList => true,
        AllowedValuesStyle::Comma => false,
        AllowedValuesStyle::Auto => allowed.len() >= 4,
    };

    if use_bullets {
        let label = styled(Style::new().faint(true), "Allowed:", color_mode);
        out.push_str(&format!("{indent}{label}\n"));
        for val in allowed {
            let bullet = styled(Style::new().faint(true), "•", color_mode);
            let styled_val = styled(Style::new().foreground(Color::from("3")), val, color_mode);
            out.push_str(&format!("{indent}  {bullet} {styled_val}\n"));
        }
    } else {
        let label = styled(Style::new().faint(true), "Allowed:", color_mode);
        let vals: Vec<String> = allowed
            .iter()
            .map(|v| styled(Style::new().foreground(Color::from("3")), v, color_mode))
            .collect();
        out.push_str(&format!("{indent}{label} {}\n", vals.join(", ")));
    }
}

fn append_wrapped_prose(out: &mut String, text: &str, width: usize, indent: &str) {
    let wrap_width = width.saturating_sub(indent.len()).max(20);
    for (para_idx, paragraph) in text.split("\n\n").enumerate() {
        if para_idx > 0 {
            out.push_str("\n\n");
        }
        let wrapped = wrap_words(paragraph.trim(), wrap_width);
        for (line_idx, line) in wrapped.iter().enumerate() {
            if line_idx > 0 {
                out.push('\n');
            }
            out.push_str(indent);
            out.push_str(line);
        }
    }
}

fn wrap_words(text: &str, width: usize) -> Vec<String> {
    let mut lines = Vec::new();
    let mut current = String::new();
    let mut current_len = 0usize;

    for word in text.split_whitespace() {
        let wlen = visible_len(word);
        if current.is_empty() {
            current.push_str(word);
            current_len = wlen;
        } else if current_len + 1 + wlen <= width {
            current.push(' ');
            current.push_str(word);
            current_len += 1 + wlen;
        } else {
            lines.push(std::mem::take(&mut current));
            current.push_str(word);
            current_len = wlen;
        }
    }
    if !current.is_empty() {
        lines.push(current);
    }
    lines
}

fn visible_len(s: &str) -> usize {
    lipgloss::width(s)
}
