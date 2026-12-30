use crate::command::Command;

/// Renders AsciiDoc CLI reference documentation for a command tree.
pub fn render_asciidoc(root: &Command) -> String {
    let mut out = String::new();
    let title = if root.display_name.is_empty() {
        &root.name
    } else {
        &root.display_name
    };
    out.push_str(&format!("= {title}\n\n"));
    if !root.brief.is_empty() {
        out.push_str(&format!("{}\n\n", root.brief));
    }
    if !root.description.is_empty() {
        out.push_str(&format!("{}\n\n", root.description));
    }

    render_command_section(root, &[root.name.as_str()], &mut out);
    out
}

fn render_command_section(cmd: &Command, path: &[&str], out: &mut String) {
    let full_path = path.join(" ");
    if path.len() > 1 {
        out.push_str(&format!("== `{full_path}`\n\n"));
        if !cmd.brief.is_empty() {
            out.push_str(&format!("{}\n\n", cmd.brief));
        }
        if !cmd.description.is_empty() {
            out.push_str(&format!("{}\n\n", cmd.description));
        }
    }

    if !cmd.flags.is_empty() {
        out.push_str("=== Options\n\n");
        for flag in &cmd.flags {
            if flag.is_hidden {
                continue;
            }
            let spec = match flag.short {
                Some(ch) => format!("`-{ch}`, `--{}`", flag.name),
                None => format!("`--{}`", flag.name),
            };
            out.push_str(&format!("{spec}:: {}\n", flag.brief));
        }
        out.push('\n');
    }

    for sub in &cmd.subcommands {
        if sub.is_hidden || sub.is_built_in {
            continue;
        }
        let mut next_path = path.to_vec();
        next_path.push(sub.name.as_str());
        render_command_section(sub, &next_path, out);
    }
}

/// Builds the built-in `docs` subcommand descriptor.
pub fn built_in_command(root_snapshot: Command) -> Command {
    let mut cmd = Command::new("docs")
        .brief("Print AsciiDoc documentation for this CLI to standard output")
        .run(move |_ctx| {
            print!("{}", render_asciidoc(&root_snapshot));
            Ok(())
        });
    cmd.is_built_in = true;
    cmd
}
