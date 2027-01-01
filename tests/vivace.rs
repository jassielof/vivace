use std::collections::HashMap;
use std::sync::{Arc, Mutex};

use vivace::{
    App, AppOptions, CliExample, ColorMode, Command, EnvSource, Flag, HelpMode, KeyValuePair,
    Positional, Shell, VivaceError,
};

fn make_fixture_app() -> App {
    let mut app = App::new(
        AppOptions::new("forge")
            .display_name("Vivace Forge")
            .brief("Manage projects and deployments.")
            .description("A sample CLI exercising Vivace parsing, help, completions, and docs.")
            .version("1.0.0")
            .env_prefix("FORGE"),
    );

    let root = app.root_mut();
    root.set_help_on_empty_args(true);
    root.add_group("delivery", "Delivery commands");
    root.add_flag(
        Flag::bool("verbose")
            .short('v')
            .brief("Enable verbose output.")
            .persistent(true)
            .default_bool(false),
    );
    root.add_flag(
        Flag::enum_flag("color", ["auto", "always", "never"])
            .brief("Control color output.")
            .persistent(true)
            .default_enum("auto")
            .env(EnvSource::Derived),
    );

    root.add_subcommand(
        Command::new("deploy")
            .brief("Deploy artifacts to an environment.")
            .group("delivery")
            .alias("release")
            .positional(
                Positional::new("environment")
                    .brief("Target environment.")
                    .required(true)
                    .allowed_values(["dev", "staging", "prod"]),
            )
            .positional(
                Positional::new("artifacts")
                    .brief("Artifacts to deploy.")
                    .variadic(true),
            )
            .flag(
                Flag::int("parallelism")
                    .short('p')
                    .default_int(1)
                    .brief("Worker count."),
            )
            .flag(
                Flag::bool("wait")
                    .negatable(true)
                    .default_bool(true)
                    .brief("Wait for rollout."),
            )
            .flag(Flag::bool("dry-run").brief("Plan without applying."))
            .flag(Flag::bool("force").short('f').brief("Force deployment."))
            .flag(
                Flag::key_value_list("var")
                    .short('E')
                    .allowed_keys(["feature", "telemetry"])
                    .allowed_values(["on", "off"])
                    .brief("Deployment variables."),
            )
            .mutually_exclusive(["dry-run", "force"])
            .example(
                CliExample::new("forge deploy staging app.tar --dry-run")
                    .description("Perform a dry-run deployment."),
            ),
    );

    app
}

#[test]
fn parses_persistent_flags_before_subcommand_aliases_and_positionals() {
    let mut app = make_fixture_app();
    let ctx = app
        .parse_from(&[
            "--verbose",
            "release",
            "staging",
            "api.tar",
            "worker.tar",
            "-p",
            "4",
            "--no-wait",
            "-E",
            "feature=on",
        ])
        .unwrap();

    assert_eq!(ctx.command_path, vec!["forge", "deploy"]);
    assert_eq!(ctx.bool_flag("verbose"), Some(true));
    assert_eq!(ctx.string_flag("color"), Some("auto"));
    assert_eq!(ctx.int_flag("parallelism"), Some(4));
    assert_eq!(ctx.bool_flag("wait"), Some(false));
    assert_eq!(ctx.positional(0), Some("staging"));
    assert_eq!(ctx.positionals, vec!["staging", "api.tar", "worker.tar"]);
    assert_eq!(
        ctx.key_value_flag("var"),
        Some(&[KeyValuePair::new("feature", "on")][..])
    );
}

#[test]
fn enforces_mutually_exclusive_flags_and_allowed_values() {
    let mut app = make_fixture_app();
    let err = app
        .parse_from(&["deploy", "staging", "--dry-run", "--force"])
        .unwrap_err();
    assert!(matches!(err, VivaceError::MutuallyExclusiveFlags(_)));

    let err = app.parse_from(&["deploy", "invalid-env"]).unwrap_err();
    assert!(matches!(err, VivaceError::InvalidAllowedValue { .. }));
}

#[test]
fn env_fallback_precedence_argv_over_env_over_default() {
    let mut app = make_fixture_app();
    let mut env = HashMap::new();
    env.insert("FORGE_COLOR".to_string(), "never".to_string());
    app.set_environment(Some(env));

    let from_env = app.parse_from(&["deploy", "dev"]).unwrap();
    assert_eq!(from_env.string_flag("color"), Some("never"));

    let from_argv = app
        .parse_from(&["deploy", "dev", "--color", "always"])
        .unwrap();
    assert_eq!(from_argv.string_flag("color"), Some("always"));
}

#[test]
fn short_flag_bundling_and_terminator() {
    let mut app = make_fixture_app();
    let ctx = app
        .parse_from(&["deploy", "-vf", "prod", "--", "--not-a-flag"])
        .unwrap();
    assert_eq!(ctx.bool_flag("verbose"), Some(true));
    assert_eq!(ctx.bool_flag("force"), Some(true));
    assert_eq!(ctx.positionals, vec!["prod", "--not-a-flag"]);
    assert_eq!(ctx.raw_positionals_after_terminator, vec!["--not-a-flag"]);
}

#[test]
fn suggests_closest_command_and_flag_on_typos() {
    let app = make_fixture_app();
    let argv = vec!["deploi".to_string()];
    let err = vivace::parser::parse(app.root(), &argv, None).unwrap_err();
    let diag = vivace::parser::diagnose_error(app.root(), &argv, &err);
    assert_eq!(diag.hint.as_deref(), Some("did you mean 'deploy'?"));

    let argv = vec!["deploy".to_string(), "--forse".to_string()];
    let err = vivace::parser::parse(app.root(), &argv, None).unwrap_err();
    let diag = vivace::parser::diagnose_error(app.root(), &argv, &err);
    assert_eq!(diag.hint.as_deref(), Some("did you mean '--force'?"));
}

#[test]
fn help_renders_options_before_commands_and_built_ins() {
    let mut app = make_fixture_app();
    let _ = app.parse_from(&["--help"]).unwrap();
    let chain = app.root().resolve_chain(&["forge".to_string()]);
    let rendered = vivace::help::render(&chain, ColorMode::Plain, HelpMode::Full, Some(80));

    let opt_idx = rendered.find("Options:").expect("Options section missing");
    let del_idx = rendered
        .find("Delivery commands:")
        .expect("Grouped commands missing");
    let builtin_idx = rendered
        .find("Built-in commands:")
        .expect("Built-in commands missing");

    assert!(opt_idx < del_idx);
    assert!(del_idx < builtin_idx);
    assert!(rendered.contains("completion"));
    assert!(rendered.contains("docs"));
    assert!(rendered.contains("help"));
}

#[test]
fn inline_markup_strips_markers_when_notty() {
    let plain = vivace::markup::render("Use `forge` with *bold* and _italic_.", ColorMode::Plain);
    assert_eq!(plain, "Use forge with bold and italic.");
}

#[test]
fn executes_hooks_in_lifecycle_order() {
    let log = Arc::new(Mutex::new(Vec::<&'static str>::new()));
    let mut app = App::new(AppOptions::new("demo"));

    let l1 = log.clone();
    let l2 = log.clone();
    let l3 = log.clone();
    app.root_mut().add_subcommand(
        Command::new("run")
            .pre_run(move |_| {
                l1.lock().unwrap().push("pre");
                Ok(())
            })
            .run(move |_| {
                l2.lock().unwrap().push("run");
                Ok(())
            })
            .post_run(move |_| {
                l3.lock().unwrap().push("post");
                Ok(())
            }),
    );

    app.execute_from(&["run".to_string()]).unwrap();
    assert_eq!(*log.lock().unwrap(), vec!["pre", "run", "post"]);
}

#[test]
fn generates_completions_and_asciidoc() {
    let mut app = make_fixture_app();
    for shell in [Shell::Bash, Shell::Zsh, Shell::Fish, Shell::PowerShell] {
        let script = app.generate_completions(shell);
        assert!(script.contains("forge"));
        assert!(script.contains("__complete"));
    }

    let nu = app.generate_completions(Shell::Nushell);
    assert!(nu.contains("export extern \"forge\""));
    assert!(nu.contains("export extern \"forge deploy\""));
    assert!(nu.contains("nu-complete forge deploy environment"));

    let adoc = app.generate_docs();
    assert!(adoc.contains("= Vivace Forge"));
    assert!(adoc.contains("== `forge deploy`"));
}

#[test]
fn supports_count_flags_validators_requires_conflicts_and_from_context() {
    use std::path::PathBuf;
    use vivace::{FromContext, ParseContext, ValueHint};

    struct BuildArgs {
        verbosity: u8,
        port: u16,
        output: PathBuf,
    }

    impl FromContext for BuildArgs {
        fn from_context(ctx: &ParseContext) -> Result<Self, VivaceError> {
            Ok(Self {
                verbosity: ctx.count_flag("verbose"),
                port: ctx
                    .flag_as::<u16>("port")
                    .transpose()
                    .map_err(|_| VivaceError::InvalidInt {
                        flag: "port".into(),
                        value: ctx.string_flag("port").unwrap_or_default().into(),
                    })?
                    .unwrap_or(8080),
                output: ctx
                    .path_flag("output")
                    .unwrap_or_else(|| PathBuf::from("out")),
            })
        }
    }

    let mut app = App::new(AppOptions::new("tool"));
    app.root_mut().add_flag(
        Flag::count("verbose")
            .short('v')
            .persistent(true)
            .brief("Increase verbosity."),
    );
    app.root_mut().add_subcommand(
        Command::new("build")
            .flag(
                Flag::string("port")
                    .validator(|v| {
                        let n: u16 = v.parse().map_err(|_| "must be a valid port".to_string())?;
                        if n == 0 {
                            Err("port must be >= 1".to_string())
                        } else {
                            Ok(())
                        }
                    })
                    .brief("Port number."),
            )
            .flag(
                Flag::string("output")
                    .short('o')
                    .completion_hint(ValueHint::DirPath)
                    .brief("Output directory."),
            )
            .flag(Flag::bool("sign").requires("key").brief("Sign build."))
            .flag(Flag::string("key").brief("Signing key."))
            .flag(
                Flag::bool("quiet")
                    .conflicts_with("verbose")
                    .brief("Silence output."),
            ),
    );

    let ctx = app
        .parse_from(&["build", "-vvv", "--port", "3000", "-o", "dist"])
        .unwrap();
    let args: BuildArgs = ctx.extract().unwrap();
    assert_eq!(args.verbosity, 3);
    assert_eq!(args.port, 3000);
    assert_eq!(args.output, PathBuf::from("dist"));

    // Validator error
    let err = app.parse_from(&["build", "--port", "0"]).unwrap_err();
    assert!(matches!(err, VivaceError::ValidationFailed { .. }));

    // Requires error
    let err = app.parse_from(&["build", "--sign"]).unwrap_err();
    assert!(matches!(err, VivaceError::MissingDependentFlag { .. }));

    // Conflicts error
    let err = app.parse_from(&["build", "-v", "--quiet"]).unwrap_err();
    assert!(matches!(err, VivaceError::ConflictingFlags { .. }));

    // Dynamic completions: persistent flag, DirPath hint
    let flag_sugg =
        vivace::completions::dynamic_suggestions(app.root(), &["build".into(), "--ver".into()]);
    assert!(flag_sugg.contains("--verbose"));

    let dir_sugg = vivace::completions::dynamic_suggestions(
        app.root(),
        &["build".into(), "-o".into(), "".into()],
    );
    assert_eq!(dir_sugg, "__vivace_dir__\n");
}

#[test]
fn diagnostics_include_contextual_usage_and_allowed_value_suggestions() {
    let app = make_fixture_app();
    let argv = vec!["deploy".to_string(), "stagng".to_string()];
    let err = vivace::parser::parse(app.root(), &argv, None).unwrap_err();
    let diag = vivace::parser::diagnose_error(app.root(), &argv, &err);

    assert_eq!(
        diag.usage.as_deref(),
        Some("forge deploy [OPTIONS] <environment> [artifacts]...")
    );
    let hint = diag.hint.unwrap();
    assert!(hint.contains("did you mean 'staging'?"));
    assert!(hint.contains("allowed values: dev, staging, prod"));
}

#[test]
fn shell_detection_matches_names_and_ignores_windows_psmodulepath() {
    use vivace::shell_detect::{detect_from_env, match_shell_name};

    assert_eq!(match_shell_name("nu.exe"), Some(Shell::Nushell));
    assert_eq!(match_shell_name("/usr/bin/nu"), Some(Shell::Nushell));
    assert_eq!(match_shell_name("pwsh.exe"), Some(Shell::PowerShell));
    assert_eq!(match_shell_name("powershell.exe"), Some(Shell::PowerShell));
    assert_eq!(match_shell_name("-zsh"), Some(Shell::Zsh));
    assert_eq!(match_shell_name("/bin/bash"), Some(Shell::Bash));
    assert_eq!(match_shell_name("fish"), Some(Shell::Fish));
    assert_eq!(match_shell_name("cargo.exe"), None);

    // Windows always sets PSModulePath globally; it must not force PowerShell detection.
    let mut env = HashMap::new();
    env.insert(
        "PSModulePath".to_string(),
        "C:\\Program Files\\WindowsPowerShell\\Modules".to_string(),
    );
    assert_eq!(detect_from_env(&env), None);

    env.insert("NU_VERSION".to_string(), "0.100.0".to_string());
    assert_eq!(detect_from_env(&env), Some(Shell::Nushell));
}
