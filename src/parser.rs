use std::collections::HashMap;

use crate::command::{Command, DefaultValue, Flag, FlagType, KeyValuePair};
use crate::context::{FlagValue, ParseContext};
use crate::error::VivaceError;
use crate::suggest;
use crate::tokenizer::{TokenKind, Tokenizer};

/// Diagnostic produced for a parse error, with an optional user-facing hint.
#[derive(Debug, Clone, PartialEq, Eq)]
pub struct Diagnostic {
    pub message: String,
    pub hint: Option<String>,
}

/// Parses `argv` (excluding argv[0]) against `root` and an optional environment map.
pub fn parse(
    root: &Command,
    argv: &[String],
    environment: Option<&HashMap<String, String>>,
) -> Result<ParseContext, VivaceError> {
    root.validate()?;

    let mut tokenizer = Tokenizer::new(argv.to_vec());
    let mut chain: Vec<&Command> = vec![root];
    let mut command_path = vec![root.name.clone()];
    let mut ctx = ParseContext::new(command_path.clone());

    let mut help_command_mode = false;

    while let Some(token) = tokenizer.next_token() {
        match token.kind {
            TokenKind::Terminator => {
                for raw in tokenizer.remaining() {
                    ctx.positionals.push(raw.clone());
                    ctx.raw_positionals_after_terminator.push(raw.clone());
                }
                break;
            }
            TokenKind::LongFlag => {
                let current = *chain.last().unwrap();
                let flag_body = &token.raw[2..];

                if flag_body == "help" {
                    ctx.help_requested = true;
                    ctx.command_path = command_path;
                    return Ok(ctx);
                }
                if flag_body == "version"
                    && chain.len() == 1
                    && has_version_info(root)
                    && find_flag_in_chain(&chain, "version").is_none()
                {
                    ctx.version_requested = true;
                    ctx.command_path = command_path;
                    return Ok(ctx);
                }

                let (raw_name, attached_value) = match flag_body.split_once('=') {
                    Some((name, val)) => (name, Some(val.to_string())),
                    None => (flag_body, None),
                };

                // Support `--no-<flag>` for negatable boolean flags.
                if let Some(positive_name) = raw_name.strip_prefix("no-") {
                    if let Some(flag) = find_flag_in_chain(&chain, positive_name) {
                        if flag.negatable && flag.value_type == FlagType::Bool {
                            if let Some(val) = attached_value {
                                return Err(VivaceError::UnexpectedValueForBool {
                                    flag: raw_name.to_string(),
                                    value: val,
                                });
                            }
                            ctx.flags.insert(flag.name.clone(), FlagValue::Bool(false));
                            ctx.provided_flags.insert(flag.name.clone());
                            continue;
                        }
                    }
                }

                let Some(flag) = find_flag_in_chain(&chain, raw_name) else {
                    // Check if user passed a flag belonging to the current command vs unknown.
                    let _ = current;
                    return Err(VivaceError::UnknownFlag(token.raw));
                };

                apply_flag_token(flag, attached_value, &mut tokenizer, &mut ctx)?;
            }
            TokenKind::ShortFlag => {
                let chars_str = &token.raw[1..];

                // Treat negative numbers (e.g. `-1`, `-3.14`) as positionals when not matching a short flag.
                if is_negative_number(&token.raw) {
                    let first_char = chars_str.chars().next().unwrap();
                    if find_short_flag_in_chain(&chain, first_char).is_none() {
                        ctx.positionals.push(token.raw);
                        continue;
                    }
                }

                if chars_str == "h" {
                    ctx.short_help_requested = true;
                    ctx.command_path = command_path;
                    return Ok(ctx);
                }
                if chars_str == "V"
                    && chain.len() == 1
                    && has_version_info(root)
                    && find_short_flag_in_chain(&chain, 'V').is_none()
                {
                    ctx.version_requested = true;
                    ctx.command_path = command_path;
                    return Ok(ctx);
                }

                // Check `-f=value`
                let chars: Vec<char> = chars_str.chars().collect();
                let mut i = 0;
                while i < chars.len() {
                    let ch = chars[i];
                    if ch == 'h' {
                        ctx.short_help_requested = true;
                        ctx.command_path = command_path;
                        return Ok(ctx);
                    }
                    let Some(flag) = find_short_flag_in_chain(&chain, ch) else {
                        return Err(VivaceError::UnknownFlag(format!("-{ch}")));
                    };

                    if flag.value_type == FlagType::Bool {
                        if i + 1 < chars.len() && chars[i + 1] == '=' {
                            let val: String = chars[i + 2..].iter().collect();
                            return Err(VivaceError::UnexpectedValueForBool {
                                flag: flag.name.clone(),
                                value: val,
                            });
                        }
                        ctx.flags.insert(flag.name.clone(), FlagValue::Bool(true));
                        ctx.provided_flags.insert(flag.name.clone());
                        i += 1;
                    } else {
                        let attached = if i + 1 < chars.len() {
                            if chars[i + 1] == '=' {
                                Some(chars[i + 2..].iter().collect())
                            } else {
                                Some(chars[i + 1..].iter().collect())
                            }
                        } else {
                            None
                        };
                        apply_flag_token(flag, attached, &mut tokenizer, &mut ctx)?;
                        break;
                    }
                }
            }
            TokenKind::Positional => {
                let current = *chain.last().unwrap();

                // Built-in `help [subcommand...]` dispatch.
                if !help_command_mode
                    && ctx.positionals.is_empty()
                    && token.raw == "help"
                    && current.find_subcommand("help").is_none()
                    && !current.subcommands.is_empty()
                {
                    help_command_mode = true;
                    continue;
                }

                if help_command_mode {
                    if let Some(sub) = current.find_subcommand(&token.raw) {
                        chain.push(sub);
                        command_path.push(sub.name.clone());
                        continue;
                    }
                    return Err(VivaceError::UnknownCommand(token.raw));
                }

                // Subcommand dispatch when no positionals have been consumed on the current command yet.
                if ctx.positionals.is_empty() {
                    if let Some(sub) = current.find_subcommand(&token.raw) {
                        chain.push(sub);
                        command_path.push(sub.name.clone());
                        continue;
                    }

                    // If this command expects subcommands and has no declared positionals, report unknown command.
                    if !current.subcommands.is_empty() && current.positionals.is_empty() {
                        return Err(VivaceError::UnknownCommand(token.raw));
                    }
                }

                ctx.positionals.push(token.raw);
            }
        }
    }

    ctx.command_path = command_path;

    if help_command_mode {
        ctx.help_requested = true;
        return Ok(ctx);
    }

    let target = *chain.last().unwrap();

    // If the matched subcommand requested help on empty args and received no positionals or flags.
    if target.help_on_empty_args
        && chain.len() > 1
        && ctx.positionals.is_empty()
        && ctx.provided_flags.is_empty()
    {
        ctx.help_requested = true;
        return Ok(ctx);
    }

    // Apply environment fallbacks and default values for all visible flags in the chain.
    let all_flags = visible_flags(&chain);
    for flag in &all_flags {
        if !ctx.flags.contains_key(&flag.name) {
            if let Some(env_map) = environment {
                if let Some(var_name) = flag.resolved_env_var(&root.env_prefix) {
                    if let Some(env_val) = env_map.get(&var_name) {
                        if !env_val.is_empty() {
                            parse_and_store_value(flag, env_val, &mut ctx)?;
                        }
                    }
                }
            }
        }
        if !ctx.flags.contains_key(&flag.name) {
            if let Some(default) = &flag.default_value {
                let val = match default {
                    DefaultValue::Bool(b) => FlagValue::Bool(*b),
                    DefaultValue::String(s) => FlagValue::String(s.clone()),
                    DefaultValue::Int(i) => FlagValue::Int(*i),
                    DefaultValue::Float(f) => FlagValue::Float(*f),
                    DefaultValue::StringList(l) => FlagValue::StringList(l.clone()),
                    DefaultValue::EnumValue(e) => FlagValue::EnumValue(e.clone()),
                };
                ctx.flags.insert(flag.name.clone(), val);
            }
        }
    }

    // Validate required flags.
    for flag in &all_flags {
        if flag.required && !ctx.flags.contains_key(&flag.name) {
            return Err(VivaceError::MissingRequiredFlag(flag.name.clone()));
        }
    }

    // Validate mutually exclusive flag groups (only explicitly provided flags conflict).
    for cmd in &chain {
        for group in &cmd.mutually_exclusive {
            let present: Vec<String> = group
                .iter()
                .filter(|name| ctx.provided_flags.contains(name.as_str()))
                .cloned()
                .collect();
            if present.len() > 1 {
                return Err(VivaceError::MutuallyExclusiveFlags(present));
            }
        }
    }

    // Validate positionals (required count, bounds, allowed values).
    let required_count = target.positionals.iter().filter(|p| p.required).count();
    let min_pos = target.min_positionals.unwrap_or(required_count);
    if ctx.positionals.len() < min_pos {
        let missing_name = target
            .positionals
            .get(ctx.positionals.len())
            .map(|p| p.name.clone())
            .unwrap_or_else(|| "argument".to_string());
        return Err(VivaceError::MissingRequiredPositional(missing_name));
    }

    let has_variadic = target.positionals.iter().any(|p| p.variadic);
    let max_pos = target.max_positionals.or(if has_variadic {
        None
    } else {
        Some(target.positionals.len())
    });
    if let Some(max) = max_pos {
        if ctx.positionals.len() > max {
            return Err(VivaceError::TooManyPositionals {
                max,
                got: ctx.positionals.len(),
            });
        }
    }

    for (idx, val) in ctx.positionals.iter().enumerate() {
        let pos_spec = target
            .positionals
            .get(idx)
            .or_else(|| target.positionals.last().filter(|p| p.variadic));
        if let Some(spec) = pos_spec {
            if let Some(allowed) = &spec.allowed_values {
                if !allowed.iter().any(|a| a == val) {
                    return Err(VivaceError::InvalidAllowedValue {
                        target: format!("<{}>", spec.name),
                        value: val.clone(),
                    });
                }
            }
        }
    }

    Ok(ctx)
}

/// Produces a user-friendly diagnostic message and optional suggestion hint for a parse error.
pub fn diagnose_error(root: &Command, argv: &[String], error: &VivaceError) -> Diagnostic {
    let message = error.to_string();
    let mut current = root;
    for arg in argv {
        if arg.starts_with('-') {
            continue;
        }
        if let Some(sub) = current.find_subcommand(arg) {
            current = sub;
        } else {
            break;
        }
    }

    let hint = match error {
        VivaceError::UnknownCommand(bad) => {
            let candidates: Vec<String> = current
                .subcommands
                .iter()
                .filter(|s| !s.is_hidden)
                .map(|s| s.name.clone())
                .collect();
            suggest::closest(bad, &candidates).map(|s| format!("did you mean '{s}'?"))
        }
        VivaceError::UnknownFlag(bad) => {
            let stripped = bad.trim_start_matches('-');
            let candidates: Vec<String> = current
                .flags
                .iter()
                .filter(|f| !f.is_hidden)
                .map(|f| f.name.clone())
                .collect();
            suggest::closest(stripped, &candidates).map(|s| format!("did you mean '--{s}'?"))
        }
        _ => Some(format!("run '{} --help' for usage.", root.name)),
    };

    Diagnostic { message, hint }
}

fn has_version_info(root: &Command) -> bool {
    root.version.as_ref().is_some_and(|v| !v.is_empty())
        || !root.git_commit.is_empty()
        || !root.git_branch.is_empty()
}

fn is_negative_number(raw: &str) -> bool {
    raw.len() > 1
        && raw.starts_with('-')
        && raw[1..]
            .chars()
            .next()
            .is_some_and(|c| c.is_ascii_digit() || c == '.')
}

fn visible_flags<'a>(chain: &[&'a Command]) -> Vec<&'a Flag> {
    let mut out = Vec::new();
    let last_idx = chain.len().saturating_sub(1);
    for (idx, cmd) in chain.iter().enumerate() {
        for flag in &cmd.flags {
            if idx == last_idx || flag.persistent {
                out.push(flag);
            }
        }
    }
    out
}

fn find_flag_in_chain<'a>(chain: &[&'a Command], name: &str) -> Option<&'a Flag> {
    let last_idx = chain.len().saturating_sub(1);
    for (idx, cmd) in chain.iter().enumerate().rev() {
        if let Some(flag) = cmd
            .flags
            .iter()
            .find(|f| f.name == name && (idx == last_idx || f.persistent))
        {
            return Some(flag);
        }
    }
    None
}

fn find_short_flag_in_chain<'a>(chain: &[&'a Command], ch: char) -> Option<&'a Flag> {
    let last_idx = chain.len().saturating_sub(1);
    for (idx, cmd) in chain.iter().enumerate().rev() {
        if let Some(flag) = cmd
            .flags
            .iter()
            .find(|f| f.short == Some(ch) && (idx == last_idx || f.persistent))
        {
            return Some(flag);
        }
    }
    None
}

fn apply_flag_token(
    flag: &Flag,
    attached_value: Option<String>,
    tokenizer: &mut Tokenizer,
    ctx: &mut ParseContext,
) -> Result<(), VivaceError> {
    if flag.value_type == FlagType::Bool {
        if let Some(val) = attached_value {
            return Err(VivaceError::UnexpectedValueForBool {
                flag: flag.name.clone(),
                value: val,
            });
        }
        ctx.flags.insert(flag.name.clone(), FlagValue::Bool(true));
        ctx.provided_flags.insert(flag.name.clone());
        return Ok(());
    }

    let raw_value = match attached_value {
        Some(v) => v,
        None => tokenizer
            .next_raw()
            .ok_or_else(|| VivaceError::MissingFlagValue(format!("--{}", flag.name)))?,
    };

    parse_and_store_value(flag, &raw_value, ctx)?;
    ctx.provided_flags.insert(flag.name.clone());
    Ok(())
}

fn parse_and_store_value(
    flag: &Flag,
    raw: &str,
    ctx: &mut ParseContext,
) -> Result<(), VivaceError> {
    match flag.value_type {
        FlagType::Bool => {
            let parsed = match raw.to_ascii_lowercase().as_str() {
                "1" | "true" | "yes" | "on" => true,
                "0" | "false" | "no" | "off" => false,
                _ => {
                    return Err(VivaceError::InvalidBool {
                        flag: flag.name.clone(),
                        value: raw.to_string(),
                    });
                }
            };
            ctx.flags.insert(flag.name.clone(), FlagValue::Bool(parsed));
        }
        FlagType::String => {
            if let Some(allowed) = &flag.allowed_values {
                if !allowed.iter().any(|a| a == raw) {
                    return Err(VivaceError::InvalidAllowedValue {
                        target: format!("--{}", flag.name),
                        value: raw.to_string(),
                    });
                }
            }
            ctx.flags
                .insert(flag.name.clone(), FlagValue::String(raw.to_string()));
        }
        FlagType::EnumValue => {
            if let Some(allowed) = &flag.allowed_values {
                if !allowed.iter().any(|a| a == raw) {
                    return Err(VivaceError::InvalidEnumValue {
                        flag: flag.name.clone(),
                        value: raw.to_string(),
                    });
                }
            }
            ctx.flags
                .insert(flag.name.clone(), FlagValue::EnumValue(raw.to_string()));
        }
        FlagType::Int => {
            let parsed = raw.parse::<i64>().map_err(|_| VivaceError::InvalidInt {
                flag: flag.name.clone(),
                value: raw.to_string(),
            })?;
            ctx.flags.insert(flag.name.clone(), FlagValue::Int(parsed));
        }
        FlagType::Float => {
            let parsed = raw.parse::<f64>().map_err(|_| VivaceError::InvalidFloat {
                flag: flag.name.clone(),
                value: raw.to_string(),
            })?;
            ctx.flags
                .insert(flag.name.clone(), FlagValue::Float(parsed));
        }
        FlagType::StringList => {
            if let Some(allowed) = &flag.allowed_values {
                if !allowed.iter().any(|a| a == raw) {
                    return Err(VivaceError::InvalidAllowedValue {
                        target: format!("--{}", flag.name),
                        value: raw.to_string(),
                    });
                }
            }
            match ctx.flags.get_mut(&flag.name) {
                Some(FlagValue::StringList(list)) => list.push(raw.to_string()),
                _ => {
                    ctx.flags.insert(
                        flag.name.clone(),
                        FlagValue::StringList(vec![raw.to_string()]),
                    );
                }
            }
        }
        FlagType::KeyValueList => {
            let Some((k, v)) = raw.split_once('=') else {
                return Err(VivaceError::KeyValueMissingEquals {
                    flag: flag.name.clone(),
                    value: raw.to_string(),
                });
            };
            if k.is_empty() {
                return Err(VivaceError::KeyValueEmptyKey {
                    flag: flag.name.clone(),
                });
            }
            if v.is_empty() {
                return Err(VivaceError::KeyValueEmptyValue {
                    flag: flag.name.clone(),
                    key: k.to_string(),
                });
            }
            if let Some(allowed_keys) = &flag.allowed_keys {
                if !allowed_keys.iter().any(|ak| ak == k) {
                    return Err(VivaceError::InvalidAllowedKey {
                        flag: flag.name.clone(),
                        key: k.to_string(),
                    });
                }
            }
            if let Some(allowed_vals) = &flag.allowed_values {
                if !allowed_vals.iter().any(|av| av == v) {
                    return Err(VivaceError::InvalidAllowedValue {
                        target: format!("--{} ({k})", flag.name),
                        value: v.to_string(),
                    });
                }
            }
            let pair = KeyValuePair::new(k, v);
            match ctx.flags.get_mut(&flag.name) {
                Some(FlagValue::KeyValueList(list)) => list.push(pair),
                _ => {
                    ctx.flags
                        .insert(flag.name.clone(), FlagValue::KeyValueList(vec![pair]));
                }
            }
        }
    }
    Ok(())
}
