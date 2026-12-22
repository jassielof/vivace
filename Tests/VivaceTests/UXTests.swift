import Foundation
import Testing
import Vivace
import Vivid

@Suite("UX and Parsing")
struct UXTests {
  @Test func replacingSubcommandsUpdatesDispatchAndParents() throws {
    let root = Command(name: "tool")
    let old = try root.addSubcommand(name: "old")
    old.aliases = ["previous"]
    try root.bindAliases()
    let child = Command(name: "build")
    root.subcommands = [child]
    #expect(old.parent == nil)
    #expect(root.findSubcommand("old") == nil)
    #expect(root.findSubcommand("previous") == nil)
    #expect(child.parent === root)
    let context = try Parser.parse(root: root, argv: ["build", "--help"])
    #expect(context.command === child && context.helpRequested)
  }

  private enum OutputMode: String, CaseIterable {
    case pretty, text, minimal, json
  }

  private enum FailFast: String, CaseIterable, Decodable {
    case none, error, warn, any
  }

  private func makeApp() -> App {
    App(AppOptions(name: "vivace", brief: "test app", version: "1.2.3"))
  }

  private func makeEnvApp() -> App {
    let app = App(AppOptions(name: "vivace", displayName: "Env Demo", envPrefix: "demo"))
    app.setCompletionsEnabled(false)
    app.setDocsEnabled(false)
    return app
  }

  // MARK: - Fixture workflows & help

  @Test func fixtureAcceptsRepresentativeWorkflows() throws {
    let workflows: [[String]] = [
      [],
      [
        "project", "init", "example", "--config", "forge.toml", "--label", "ci",
        "--define", "FEATURE=enabled", "--template", "service", "--no-git", "--module", "api",
        "--module", "web",
      ],
      ["projects", "inspect", "example", "--output", "yaml", "--resolved"],
      ["project", "list", "--tag", "internal", "--tag", "swift", "--limit", "3"],
      [
        "release", "staging", "api.tar", "worker.tar", "--strategy", "canary",
        "--parallelism", "2", "--timeout", "1.5", "--region", "us-east",
        "--no-wait", "--dry-run", "--variable", "telemetry=disabled", "--variable",
        "feature=enabled",
      ],
      ["publish", "release.toml", "--token", "test-token", "--no-signed"],
      [
        "logs", "api", "--level", "warn", "--tail", "20", "--follow", "--since",
        "2026-08-19T00:00:00Z",
      ],
      ["run", "test", "--offline", "--", "--filter", "slow"],
      ["cfg", "set", "output", "json"],
    ]

    for argv in workflows {
      let app = try FixtureApp.make()
      _ = try app.parseFrom(argv)
    }
  }

  @Test func nestedSubcommandAppearsInFullHelp() throws {
    let app = try FixtureApp.make()
    try app.root.freeze()
    let text = HelpRenderer.render(
      command: app.root, profile: .none, mode: .full, terminalWidth: 80)
    #expect(text.contains("project"))
    #expect(text.contains("Create, inspect, and list projects"))
    #expect(!text.contains("archive"))
  }

  @Test func shortHelpOmitsUnregisteredFlags() throws {
    let app = try FixtureApp.make()
    try app.root.freeze()
    let text = HelpRenderer.render(
      command: app.root, profile: .none, mode: .short, terminalWidth: 80)
    #expect(!text.contains("<RULE=LEVEL>"))
    #expect(!text.contains("--rule"))
    #expect(!text.contains("--all"))
  }

  @Test func fullHelpDocumentsOptionalPathFlag() throws {
    let app = try FixtureApp.make()
    try app.root.freeze()
    let text = HelpRenderer.render(
      command: app.root, profile: .none, mode: .full, terminalWidth: 80)
    #expect(text.contains("--config"))
    #expect(text.contains("PATH"))
  }

  @Test func parseErrorsOnUnknownFlag() throws {
    let app = try FixtureApp.make()
    try app.root.freeze()
    #expect(throws: VivaceError.unknownFlag) {
      try Parser.parse(root: app.root, argv: ["--rule", "alpha=deny"])
    }
  }

  @Test func generatedAsciiDocSynopsisOmitsAbsentKeyValueMetavar() throws {
    let app = try FixtureApp.make()
    try app.root.freeze()
    let content = DocGenerator.renderDocs(root: app.root)
    #expect(content.contains("== Synopsis"))
    #expect(!content.contains("RULE=LEVEL"))
    #expect(!content.contains("== Command Index"))
  }

  @Test func helpMetadataUsesDistinctVariadicAndRepeatableMarkers() throws {
    let app = try FixtureApp.make()
    try app.root.addPositional(
      Positional(name: "paths", brief: "Files or directories to analyze.", variadic: true))
    try app.root.addFlag(
      Bool.self, name: "bins", brief: "Analyze all binary targets", default: false)
    try app.root.addFlag(
      [String].self, name: "bin", brief: "Analyze specific binary by name", valueHint: "STRING")
    try app.root.freeze()

    let text = HelpRenderer.render(
      command: app.root, profile: .none, mode: .full, terminalWidth: 80)
    #expect(text.contains("<paths>*"))
    #expect(text.contains("Accepts multiple values"))
    #expect(!text.contains("--bin <STRING>..."))
    #expect(text.contains("Repeatable"))
    #expect(!text.contains("[variadic]"))
    #expect(!text.contains("[default:"))
  }

  @Test func shortHelpOmitsMetadataAnnotations() throws {
    let app = try FixtureApp.make()
    try app.root.addPositional(
      Positional(name: "paths", brief: "Files or directories to analyze.", variadic: true))
    try app.root.addFlag(
      [String].self, name: "bin", brief: "Analyze specific binary by name", valueHint: "STRING")
    try app.root.addFlag(
      OutputMode.self,
      name: "format",
      short: "f",
      brief: "Output format",
      default: .pretty,
      valueHint: "FORMAT",
      allowedValuesStyle: .comma
    )
    try app.root.freeze()

    let text = HelpRenderer.render(
      command: app.root, profile: .none, mode: .short, terminalWidth: 80)
    #expect(!text.contains("Accepts multiple values"))
    #expect(!text.contains("Repeatable"))
    #expect(!text.contains("Allowed"))
    #expect(!text.contains("(default)"))
    #expect(!text.contains("Default:"))
    #expect(text.contains("<paths>*"))
    #expect(text.contains("--bin"))
  }

  @Test func helpEnumDefaultsAreMarkedOnAllowedValues() throws {
    let app = try FixtureApp.make()
    try app.root.addFlag(
      OutputMode.self,
      name: "format",
      short: "f",
      brief: "Output format",
      default: .pretty,
      valueHint: "FORMAT",
      allowedValuesStyle: .comma
    )
    try app.root.addFlag(
      FailFast.self,
      name: "fail-fast",
      short: "F",
      brief: "Stop after the first matching severity",
      default: FailFast.none,
      valueHint: "WHEN"
    )
    try app.root.freeze()

    let text = HelpRenderer.render(
      command: app.root, profile: .none, mode: .full, terminalWidth: 80)
    #expect(text.contains("Allowed:"))
    #expect(text.contains("pretty (default)"))
    #expect(!text.contains("[possible:"))
    #expect(text.contains("none (default)"))
  }

  @Test func fullHelpWrapsProseWithoutBreakingURLs() throws {
    let app = try FixtureApp.make()
    let docs = try app.root.addSubcommand(
      name: "docs",
      brief: "Open documentation",
      description:
        "Read the guide at https://example.com/docs/guide before editing ./config/app.toml."
    )
    try docs.addFlag(Bool.self, name: "verbose", brief: "Verbose output")
    try app.root.freeze()

    let text = HelpRenderer.render(command: docs, profile: .none, mode: .full, terminalWidth: 80)
    #expect(text.contains("https://example.com/docs/guide"))
    #expect(text.contains("./config/app.toml"))
    #expect(!text.contains("https://example.com/docs/\n"))
  }

  @Test func helpStartsWithBriefInsteadOfCommandPath() throws {
    let app = App(AppOptions(name: "vivace", brief: "Root brief."))
    let sync = try app.root.addSubcommand(name: "sync", brief: "Sync things.")
    let quiet = try app.root.addSubcommand(name: "quiet")
    try app.root.freeze()

    #expect(
      HelpRenderer.render(command: app.root, profile: .none, mode: .short, terminalWidth: 80)
        .hasPrefix("Root brief.\n"))
    let syncHelp = HelpRenderer.render(
      command: sync, profile: .none, mode: .full, terminalWidth: 80)
    #expect(syncHelp.hasPrefix("Sync things.\n"))
    #expect(syncHelp.contains("Usage: "))
    #expect(
      HelpRenderer.render(command: quiet, profile: .none, mode: .short, terminalWidth: 80)
        .hasPrefix("Usage: "))
  }

  private let longBrief =
    "Build a package from its manifest so it can be published or installed, validating the name, the version, and the declared compiler requirement first."

  private func expectHangingRow(
    help: String, rowPrefix: String, descriptionStart: String, maxWidth: Int
  ) {
    let lines = help.split(separator: "\n", omittingEmptySubsequences: false).map(String.init)
    guard let rowIndex = lines.firstIndex(where: { $0.hasPrefix(rowPrefix) }) else {
      Issue.record("Row with prefix '\(rowPrefix)' not found")
      return
    }
    let row = lines[rowIndex]
    guard let descRange = row.range(of: descriptionStart) else {
      Issue.record("Description '\(descriptionStart)' not found in '\(row)'")
      return
    }
    let column = row.distance(from: row.startIndex, to: descRange.lowerBound)
    var wrappedLines = 0
    for line in lines[(rowIndex + 1)...] {
      if line.isEmpty || !line.hasPrefix(" ") || line.count <= column { break }
      let prefix = line.prefix(column + 2)
      if prefix.contains(where: { $0 != " " }) { break }
      #expect(line[line.index(line.startIndex, offsetBy: column + 2)] != " ")
      #expect(line.count <= maxWidth)
      wrappedLines += 1
    }
    #expect(wrappedLines >= 1)
  }

  @Test func wrappedCommandDescriptionsHangTwoColumnsPastColumn() throws {
    let app = App(AppOptions(name: "vivace", brief: "test app"))
    try app.root.addSubcommand(name: "a", brief: "Short.")
    try app.root.addSubcommand(name: "bundle", brief: longBrief)
    try app.root.freeze()

    let text = HelpRenderer.render(
      command: app.root, profile: .none, mode: .short, terminalWidth: 80)
    expectHangingRow(help: text, rowPrefix: "  bundle ", descriptionStart: "Build", maxWidth: 80)
    #expect(text.contains("  a       Short.\n"))
  }

  @Test func wrappedOptionDescriptionsHangTwoColumnsPastColumn() throws {
    let app = App(AppOptions(name: "vivace", brief: "test app"))
    let sub = try app.root.addSubcommand(name: "run")
    try sub.addFlag(String.self, name: "output-dir", brief: longBrief)
    try app.root.freeze()

    let text = HelpRenderer.render(command: sub, profile: .none, mode: .short, terminalWidth: 80)
    expectHangingRow(
      help: text, rowPrefix: "  --output-dir", descriptionStart: "Build", maxWidth: 80)
  }

  @Test func positionalDefaultIsListedLikeFlagDefault() throws {
    let app = App(AppOptions(name: "vivace", brief: "test app"))
    let open = try app.root.addSubcommand(name: "open")
    try open.addPositional(
      Positional(
        name: "target",
        brief: "What to open.",
        allowedValues: ["file", "dir"],
        defaultHint: "the current directory"
      )
    )
    try open.addPositional(Positional(name: "extra", brief: "Nothing special."))
    try app.root.freeze()

    let full = HelpRenderer.render(command: open, profile: .none, mode: .full, terminalWidth: 80)
    #expect(full.contains("Default: the current directory\n"))
    #expect(full.components(separatedBy: "Default: ").count - 1 == 1)

    let short = HelpRenderer.render(command: open, profile: .none, mode: .short, terminalWidth: 80)
    #expect(!short.contains("Default:"))
  }

  @Test func parentCommandListShowsAliases() throws {
    let app = App(AppOptions(name: "vivace", brief: "test app"))
    let bundle = try app.root.addSubcommand(name: "bundle", brief: "Build it.")
    bundle.addAlias("build")
    bundle.addAlias("pack")
    let sync = try app.root.addSubcommand(name: "sync", brief: "Sync it.")
    sync.addAlias("pull")
    let bare = try app.root.addSubcommand(name: "bare")
    bare.addAlias("naked")
    try app.root.addSubcommand(name: "plain", brief: "No aliases.")
    try app.root.freeze()

    let text = HelpRenderer.render(
      command: app.root, profile: .none, mode: .short, terminalWidth: 80)
    #expect(text.contains("Build it. (aliases: build, pack)\n"))
    #expect(text.contains("Sync it. (alias: pull)\n"))
    #expect(text.contains("(alias: naked)\n"))
    #expect(text.contains("No aliases.\n"))
  }

  private func isItalicBefore(_ text: String, note: String) -> Bool {
    guard let range = text.range(of: note) else {
      Issue.record("Note '\(note)' not found")
      return false
    }
    var end = range.lowerBound
    while end > text.startIndex {
      let prev = text.index(before: end)
      guard text[prev] == "m" else { break }
      guard let escRange = text[..<end].range(of: "\u{1B}[", options: .backwards) else {
        return false
      }
      let codes = text[escRange.upperBound..<prev]
      if codes.contains(where: { !$0.isNumber && $0 != ";" }) { return false }
      if codes.split(separator: ";").contains("3") { return true }
      end = escRange.lowerBound
    }
    return false
  }

  @Test func aliasNotesAreItalicWhenStyled() throws {
    let app = App(AppOptions(name: "vivace", brief: "test app"))
    let bundle = try app.root.addSubcommand(name: "bundle", brief: "Build it.")
    bundle.addAlias("build")
    bundle.addAlias("pack")
    let pick = try app.root.addSubcommand(name: "pick")
    try pick.addPositional(
      Positional(
        name: "shell",
        brief: "Which shell.",
        allowedValues: ["powershell", "bash"],
        allowedValuesStyle: .bulletList,
        allowedValueAliases: [AllowedValueAlias(name: "pwsh", of: "powershell")]
      )
    )
    try app.root.freeze()

    let listHelp = HelpRenderer.render(
      command: app.root, profile: .ansi16, mode: .short, terminalWidth: 80)
    #expect(isItalicBefore(listHelp, note: "(aliases: build, pack)"))

    let valueHelp = HelpRenderer.render(
      command: pick, profile: .ansi16, mode: .full, terminalWidth: 80)
    #expect(isItalicBefore(valueHelp, note: "(alias: pwsh)"))

    let sectionHelp = HelpRenderer.render(
      command: bundle, profile: .ansi16, mode: .short, terminalWidth: 80)
    let afterHeading = String(sectionHelp[sectionHelp.range(of: "Aliases:")!.lowerBound...])
    #expect(isItalicBefore(afterHeading, note: "build"))
    #expect(isItalicBefore(afterHeading, note: "pack"))

    let plainHelp = HelpRenderer.render(
      command: pick, profile: .none, mode: .full, terminalWidth: 80)
    #expect(plainHelp.contains("powershell (alias: pwsh)"))
    #expect(!plainHelp.contains("\u{1B}["))
  }

  @Test func helpRendersInlineMarkupWhenStyled() throws {
    let app = App(
      AppOptions(
        name: "vivace",
        brief: "Copies into `<dir>` and keeps Print`help and Print_text as they are."
      )
    )
    try app.root.freeze()

    let styled = HelpRenderer.render(
      command: app.root, profile: .ansi16, mode: .short, terminalWidth: 80)
    #expect(styled.contains("\u{1B}["))
    #expect(!styled.contains("`<dir>`"))
    #expect(styled.contains("<dir>"))
    #expect(styled.contains("Print`help"))
    #expect(styled.contains("Print_text"))

    let plain = HelpRenderer.render(
      command: app.root, profile: .none, mode: .short, terminalWidth: 80)
    #expect(!plain.contains("\u{1B}["))
    #expect(plain.contains("`<dir>`"))
  }

  // MARK: - InlineMarkup unit tests

  private func expectInlineVisible(
    _ profile: ColorProfile,
    _ input: String,
    _ expectedVisible: String,
    expectStyled: Bool
  ) {
    let rendered = InlineMarkup.render(input, profile: profile)
    #expect(stripANSI(rendered) == expectedVisible)
    #expect(rendered.contains("\u{1B}") == expectStyled)
  }

  @Test func inlineMarkupSpansRenderWithoutMarkers() {
    expectInlineVisible(.ansi16, "run `typm list` now", "run typm list now", expectStyled: true)
    expectInlineVisible(.ansi16, "a *bold* word", "a bold word", expectStyled: true)
    expectInlineVisible(.ansi16, "an _italic_ word", "an italic word", expectStyled: true)
    expectInlineVisible(
      .ansi16, "`code`, *bold*, and _italic_.", "code, bold, and italic.", expectStyled: true)
    expectInlineVisible(.ansi16, "(`--force`)", "(--force)", expectStyled: true)
    expectInlineVisible(
      .ansi16, "see `<output-dir>/<name>`, then stop", "see <output-dir>/<name>, then stop",
      expectStyled: true)
    expectInlineVisible(.ansi16, "Print`help", "Print`help", expectStyled: false)
    expectInlineVisible(.ansi16, "Print_text", "Print_text", expectStyled: false)
    expectInlineVisible(
      .ansi16, "use snake_case_names here", "use snake_case_names here", expectStyled: false)
    expectInlineVisible(.ansi16, "an `unclosed span", "an `unclosed span", expectStyled: false)
    expectInlineVisible(.ansi16, "2 * 3 * 4", "2 * 3 * 4", expectStyled: false)
    expectInlineVisible(
      .ansi16, "files like *.typ and *.toml", "files like *.typ and *.toml", expectStyled: false)
    expectInlineVisible(.ansi16, "trailing `", "trailing `", expectStyled: false)
    expectInlineVisible(.ansi16, "`a_b*c` end", "a_b*c end", expectStyled: true)
    expectInlineVisible(
      .none, "`code`, *bold*, and _italic_.", "`code`, *bold*, and _italic_.", expectStyled: false)
    expectInlineVisible(.ascii, "`code` and *bold*", "`code` and bold", expectStyled: true)
  }

  // MARK: - Subcommands, flags, validation

  @Test func dispatchesNestedSubcommandsWithAliases() throws {
    let app = makeApp()
    let remote = try app.root.addSubcommand(name: "remote", brief: "remote ops")
    let add = try remote.addSubcommand(name: "add", brief: "add remote")
    add.addAlias("a")

    let ctx = try app.parseFrom(["remote", "a"])
    #expect(ctx.command.name == "add")
  }

  @Test func helpOnEmptyArgsAppliesToSelectedSubcommand() throws {
    let app = makeApp()
    let info = try app.root.addSubcommand(name: "info", brief: "show info")
    info.setHelpOnEmptyArgs(true)

    let ctx = try app.parseFrom(["info"])
    #expect(ctx.command.name == "info")
    #expect(ctx.helpRequested)
  }

  @Test func helpSubcommandRequestsRootAndNestedHelp() throws {
    let app = makeApp()
    let remote = try app.root.addSubcommand(name: "remote", brief: "remote ops")
    try remote.addSubcommand(name: "add", brief: "add remote")

    let rootCtx = try app.parseFrom(["help"])
    #expect(rootCtx.helpRequested)
    #expect(rootCtx.command.name == "vivace")

    let nestedCtx = try app.parseFrom(["help", "remote", "add"])
    #expect(nestedCtx.helpRequested)
    #expect(nestedCtx.command.name == "add")
  }

  @Test func duplicateShortFlagErrors() throws {
    let app = makeApp()
    try app.root.addFlag(Bool.self, name: "verbose", short: "v")
    #expect(throws: VivaceError.duplicateShortFlag) {
      try app.root.addFlag(Bool.self, name: "version", short: "v")
    }
    let prior = app.root.resolveLocalFlag(byShort: "v")
    #expect(prior?.index == 0)
    #expect(prior?.flag.name == "verbose")
  }

  @Test func shortFlagBundlingParsesCharByChar() throws {
    let app = makeApp()
    try app.root.addFlag(Bool.self, name: "l", short: "l")
    try app.root.addFlag(Bool.self, name: "a", short: "a")
    try app.root.addFlag(String.self, name: "header", short: "H")

    let ctx = try app.parseFrom(["-laH", "token"])
    #expect(ctx.boolFlag("l") == true)
    #expect(ctx.boolFlag("a") == true)
    #expect(ctx.stringFlag("header") == "token")
  }

  @Test func typedFlagsIncludeDefaultsAndRequiredValidation() throws {
    let app = makeApp()
    try app.root.addFlag(Int64.self, name: "count", short: "c", required: true)
    try app.root.addFlag(Double.self, name: "ratio", default: 2.5)
    try app.root.addFlag(
      String.self, name: "format", default: "json", allowedValues: ["json", "table"])

    #expect(throws: VivaceError.missingRequiredFlag) {
      try app.parseFrom([])
    }

    let ctx = try app.parseFrom(["--count", "42"])
    #expect(ctx.intFlag("count") == 42)
    #expect(ctx.floatFlag("ratio") == 2.5)
    #expect(ctx.stringFlag("format") == "json")
  }

  @Test func extractReadsDecodableStructIncludingKebabCaseAndPositionals() throws {
    struct Options: Decodable {
      let token: String
      let dryRun: Bool
      let positionals: [String]
    }

    let app = makeApp()
    try app.root.addFlag(String.self, name: "token", required: true)
    try app.root.addFlag(Bool.self, name: "dry-run", default: false)
    try app.root.addPositional(Positional(name: "files", variadic: true))

    let ctx = try app.parseFrom(["--token", "secret", "--dry-run", "a.swift", "b.swift"])
    let options: Options = try ctx.extract()
    #expect(options.token == "secret")
    #expect(options.dryRun == true)
    #expect(options.positionals == ["a.swift", "b.swift"])
  }

  @Test func enumFlagParsesDefaultExplicitAndRejectsInvalid() throws {
    enum Output: String, CaseIterable {
      case json, table
    }

    let app = makeApp()
    try app.root.addFlag(
      Output.self, name: "output", short: "o", brief: "Output format", default: .json)

    let defaultCtx = try app.parseFrom([])
    #expect(defaultCtx.enumFlag(Output.self, "output") == .json)

    let explicitCtx = try app.parseFrom(["--output", "table"])
    #expect(explicitCtx.enumFlag(Output.self, "output") == .table)

    #expect(throws: VivaceError.invalidEnumValue) {
      try app.parseFrom(["--output", "yaml"])
    }
  }

  @Test func negatableBooleanFlagSetsFalseWithNoPrefix() throws {
    let app = makeApp()
    try app.root.addFlag(Bool.self, name: "verbose", short: "v", negatable: true, default: true)

    #expect(try app.parseFrom(["--verbose"]).boolFlag("verbose") == true)
    #expect(try app.parseFrom(["--no-verbose"]).boolFlag("verbose") == false)
  }

  @Test func helpFlagsSetShortAndFullSignals() throws {
    let app = makeApp()
    let shortCtx = try app.parseFrom(["-h"])
    #expect(shortCtx.shortHelpRequested)
    #expect(!shortCtx.helpRequested)

    let fullCtx = try app.parseFrom(["--help"])
    #expect(fullCtx.helpRequested)
    #expect(!fullCtx.shortHelpRequested)
  }

  @Test func versionFlagOnlyAvailableOnRoot() throws {
    let app = makeApp()
    try app.root.addSubcommand(name: "status", brief: "show status")

    #expect(try app.parseFrom(["--version"]).versionRequested)
    #expect(try app.parseFrom(["-V"]).versionRequested)

    #expect(throws: VivaceError.unknownFlag) { try app.parseFrom(["status", "--version"]) }
    #expect(throws: VivaceError.unknownFlag) { try app.parseFrom(["status", "-V"]) }
    #expect(throws: VivaceError.unknownFlag) { try app.parseFrom(["completion", "--version"]) }
    #expect(throws: VivaceError.unknownFlag) { try app.parseFrom(["completion", "-V"]) }
  }

  @Test func repeatableStringListFlagAccumulatesValues() throws {
    let app = makeApp()
    try app.root.addFlag([String].self, name: "header", short: "H")
    let ctx = try app.parseFrom(["--header", "A:B", "-H", "C:D"])
    #expect(ctx.stringListFlag("header") == ["A:B", "C:D"])
  }

  @Test func globalPersistentFlagPropagatesToSubcommands() throws {
    let app = makeApp()
    try app.root.addFlag(Bool.self, name: "verbose", short: "v", persistent: true)
    try app.root.addSubcommand(name: "status", brief: "status")

    let ctx = try app.parseFrom(["status", "-v"])
    #expect(ctx.command.name == "status")
    #expect(ctx.boolFlag("verbose") == true)
  }

  @Test func doubleDashTerminatorKeepsFollowingTokensPositional() throws {
    let app = makeApp()
    try app.root.addPositional(Positional(name: "first", required: true))
    try app.root.addPositional(Positional(name: "rest", variadic: true))
    let ctx = try app.parseFrom(["one", "--", "-not-flag", "--still-not"])
    #expect(ctx.positionals == ["one", "-not-flag", "--still-not"])
    #expect(ctx.rawPositionalsAfterTerminator == ["-not-flag", "--still-not"])
  }

  @Test func mutuallyExclusiveFlagsValidation() throws {
    let app = makeApp()
    try app.root.addFlag(Bool.self, name: "json")
    try app.root.addFlag(Bool.self, name: "yaml")
    app.root.addMutuallyExclusive(["json", "yaml"])

    #expect(throws: VivaceError.mutuallyExclusiveFlags) {
      try app.parseFrom(["--json", "--yaml"])
    }

    let single = try app.parseFrom(["--json"])
    #expect(single.wasFlagProvided("json"))
    #expect(!single.wasFlagProvided("yaml"))
    #expect(single.boolFlag("yaml") == false)
  }

  @Test func unknownCommandReturnsError() throws {
    let app = makeApp()
    try app.root.addSubcommand(name: "commit", brief: "commit changes")
    #expect(throws: VivaceError.unknownCommand) {
      try app.parseFrom(["comit"])
    }
    let diag = Parser.diagnoseError(root: app.root, argv: ["comit"], error: .unknownCommand)
    #expect(diag.message == "unknown command 'comit'")
    #expect(diag.hint == "did you mean 'commit'?")
  }

  @Test func optionsRequiringValueAcceptDashPrefixedValues() throws {
    let app = makeApp()
    try app.root.addFlag(Int64.self, name: "count")
    #expect(try app.parseFrom(["--count", "-1"]).intFlag("count") == -1)
  }

  @Test func bundleWithAttachedValueOnBoolFlagsErrors() throws {
    let app = makeApp()
    try app.root.addFlag(Bool.self, name: "a", short: "a")
    try app.root.addFlag(Bool.self, name: "b", short: "b")
    #expect(throws: VivaceError.unexpectedValueForBool) {
      try app.parseFrom(["-ab=foo"])
    }
  }

  @Test func keyValueListFlagAndDiagnostics() throws {
    let app = makeApp()
    try app.root.addFlag(
      [KeyValuePair].self,
      name: "rule",
      short: "r",
      allowedKeys: ["alpha", "beta"],
      allowedValues: ["allow", "deny"],
      keyMetavar: "RULE",
      valueMetavar: "LEVEL"
    )
    try app.root.freeze()

    let ctx = try Parser.parse(root: app.root, argv: ["--rule", "alpha=allow", "-r", "beta=deny"])
    #expect(
      ctx.keyValueFlag("rule") == [
        KeyValuePair(key: "alpha", value: "allow"),
        KeyValuePair(key: "beta", value: "deny"),
      ]
    )

    #expect(throws: VivaceError.keyValueMissingEquals) {
      try Parser.parse(root: app.root, argv: ["--rule", "onlykey"])
    }
    let missingEq = Parser.diagnoseError(
      root: app.root, argv: ["--rule", "onlykey"], error: .keyValueMissingEquals)
    #expect(missingEq.message.contains("invalid format"))
    #expect(missingEq.message.contains("RULE=LEVEL"))
    #expect(missingEq.message.contains("onlykey"))

    #expect(throws: VivaceError.invalidAllowedKey) {
      try Parser.parse(root: app.root, argv: ["--rule", "alph=allow"])
    }
    let badKey = Parser.diagnoseError(
      root: app.root, argv: ["--rule", "alph=allow"], error: .invalidAllowedKey)
    #expect(badKey.message.contains("invalid rule"))
    #expect(badKey.message.contains("alph"))
    #expect(badKey.hint?.contains("alpha") == true)

    #expect(throws: VivaceError.invalidAllowedValue) {
      try Parser.parse(root: app.root, argv: ["--rule", "alpha=nope"])
    }
    let badVal = Parser.diagnoseError(
      root: app.root, argv: ["--rule", "alpha=nope"], error: .invalidAllowedValue)
    #expect(badVal.message.contains("invalid level"))
    #expect(badVal.message.contains("nope"))
    #expect(badVal.message.contains("allow"))
    #expect(badVal.message.contains("deny"))
  }

  // MARK: - Environment variables

  @Test func environmentFillsUnsetFlags() throws {
    let app = makeEnvApp()
    try app.root.addFlag(String.self, name: "config-path", env: .derived)
    try app.root.addFlag(Int64.self, name: "jobs", env: .named("BUILD_JOBS"))
    try app.root.addFlag(Bool.self, name: "verbose", env: .derived)
    try app.root.addFlag([String].self, name: "tag", env: .derived)
    app.setEnvironment([
      "DEMO_CONFIG_PATH": "from-env.toml",
      "BUILD_JOBS": "8",
      "DEMO_VERBOSE": "Yes",
      "DEMO_TAG": "a,b,,c",
    ])

    let ctx = try app.parseFrom([])
    #expect(ctx.stringFlag("config-path") == "from-env.toml")
    #expect(ctx.intFlag("jobs") == 8)
    #expect(ctx.boolFlag("verbose") == true)
    #expect(ctx.stringListFlag("tag")?.count == 3)
    #expect(!ctx.wasFlagProvided("config-path"))
  }

  @Test func argvWinsOverEnvAndEnvWinsOverDefaults() throws {
    let app = makeEnvApp()
    try app.root.addFlag(String.self, name: "mode", env: .derived, default: "debug")
    try app.root.addFlag(String.self, name: "color", env: .derived, default: "auto")
    try app.root.addFlag(String.self, name: "shell", env: .derived, default: "sh")
    app.setEnvironment(["DEMO_MODE": "release", "DEMO_COLOR": "never"])

    let ctx = try app.parseFrom(["--mode", "fast"])
    #expect(ctx.stringFlag("mode") == "fast")
    #expect(ctx.stringFlag("color") == "never")
    #expect(ctx.stringFlag("shell") == "sh")
  }

  @Test func envSatisfiesRequiredFlagsAndEmptyCountsAsUnset() throws {
    let app = makeEnvApp()
    try app.root.addFlag(String.self, name: "token", required: true, env: .derived)
    app.setEnvironment([:])
    #expect(throws: VivaceError.missingRequiredFlag) { try app.parseFrom([]) }

    app.setEnvironment(["DEMO_TOKEN": ""])
    #expect(throws: VivaceError.missingRequiredFlag) { try app.parseFrom([]) }

    app.setEnvironment(["DEMO_TOKEN": "secret"])
    #expect(try app.parseFrom([]).stringFlag("token") == "secret")
  }

  @Test func invalidEnvValuesAreRejected() throws {
    let app = makeEnvApp()
    try app.root.addFlag(Int64.self, name: "jobs", env: .derived)
    try app.root.addFlag(Bool.self, name: "quiet", env: .derived)

    app.setEnvironment(["DEMO_JOBS": "many"])
    #expect(throws: VivaceError.invalidInt) { try app.parseFrom([]) }

    app.setEnvironment(["DEMO_JOBS": "2", "DEMO_QUIET": "maybe"])
    #expect(throws: VivaceError.invalidBool) { try app.parseFrom([]) }
  }

  @Test func flagsWithoutEnvIgnoreEnvAndHelpNamesVariable() throws {
    let app = makeEnvApp()
    try app.root.addFlag(String.self, name: "plain")
    try app.root.addFlag(String.self, name: "out-dir", env: .derived)
    app.setEnvironment(["DEMO_PLAIN": "ignored"])

    let ctx = try app.parseFrom([])
    #expect(ctx.stringFlag("plain") == nil)
    let help = HelpRenderer.render(
      command: app.root, profile: .none, mode: .full, terminalWidth: 80)
    #expect(help.contains("Env: DEMO_OUT_DIR"))
  }

  // MARK: - Built-in commands separation

  @Test func helpSeparatesBuiltInsFromGroupedApplicationCommands() throws {
    let app = App(AppOptions(name: "vivace"))
    app.root.addGroup(id: "fonts", title: "Fonts")
    try app.root.addSubcommand(name: "list", brief: "List fonts.", groupId: "fonts")
    try app.root.addSubcommand(name: "backup", brief: "Copy fonts.")
    _ = try app.parseFrom(["--help"])

    for mode in [HelpMode.short, .full] {
      let text = HelpRenderer.render(
        command: app.root, profile: .none, mode: mode, terminalWidth: 80)
      guard let boundary = text.range(of: "\nBuilt-in commands:\n") else {
        Issue.record("Missing Built-in commands section")
        return
      }
      let commands = String(text[..<boundary.lowerBound])
      let builtins = String(text[boundary.lowerBound...])
      #expect(commands.contains("\nCommands:\n  Fonts:\n"))
      #expect(commands.contains("List fonts."))
      #expect(commands.contains("Copy fonts."))
      #expect(!commands.contains("completion"))
      #expect(!commands.contains("docs"))
      #expect(builtins.contains("completion"))
      #expect(builtins.contains("(alias: completions)"))
      #expect(builtins.contains("docs"))
      #expect(builtins.contains("Print this message"))
    }
  }

  @Test func applicationDocsAndCompletionOverridesAreNotBuiltIn() throws {
    let app = App(AppOptions(name: "vivace"))
    try app.root.addSubcommand(name: "docs", brief: "Application documents.")
    try app.root.addSubcommand(name: "completion", brief: "Application completion.")
    _ = try app.parseFrom(["--help"])

    let text = HelpRenderer.render(
      command: app.root, profile: .none, mode: .full, terminalWidth: 80)
    guard let boundary = text.range(of: "\nBuilt-in commands:\n") else {
      Issue.record("Missing Built-in commands section")
      return
    }
    #expect(text[..<boundary.lowerBound].contains("Application documents."))
    #expect(text[..<boundary.lowerBound].contains("Application completion."))
    #expect(!text[boundary.lowerBound...].contains("Application"))
  }

  @Test func helpWithOnlyBuiltInsOmitsEmptyCommandsSection() throws {
    let app = App(AppOptions(name: "vivace"))
    _ = try app.parseFrom(["--help"])
    let text = HelpRenderer.render(
      command: app.root, profile: .none, mode: .short, terminalWidth: 80)
    #expect(!text.contains("\nCommands:\n"))
    #expect(text.contains("\nBuilt-in commands:\n"))
  }

  @Test func disabledUtilitiesStayAbsentWhileNestedHelpRemainsBuiltIn() throws {
    let app = App(AppOptions(name: "vivace"))
    app.setDocsEnabled(false)
    app.setCompletionsEnabled(false)
    let fonts = try app.root.addSubcommand(name: "fonts")
    try fonts.addSubcommand(name: "list", brief: "List fonts.")
    _ = try app.parseFrom(["--help"])

    for command in [app.root, fonts] {
      let text = HelpRenderer.render(
        command: command, profile: .none, mode: .full, terminalWidth: 80)
      #expect(text.contains("\nBuilt-in commands:\n"))
      #expect(text.contains("Print this message"))
      #expect(!text.contains("completion"))
      #expect(!text.contains("docs"))
    }
  }

  // MARK: - Hooks & Version formatting

  @Test func hooksRunInExpectedLifecycleOrder() throws {
    final class Log {
      var events: [String] = []
    }
    let log = Log()
    let app = makeApp()
    app.root.setHooks(
      Hooks(
        persistentPreRun: { _ in log.events.append("root.persistentPreRun") },
        persistentPostRun: { _ in log.events.append("root.persistentPostRun") }
      )
    )
    let sub = try app.root.addSubcommand(name: "build")
    sub.setHooks(
      Hooks(
        preRun: { _ in log.events.append("build.preRun") },
        run: { _ in log.events.append("build.run") },
        postRun: { _ in log.events.append("build.postRun") }
      )
    )

    try app.executeFrom(["build"])
    #expect(
      log.events == [
        "root.persistentPreRun",
        "build.preRun",
        "build.run",
        "build.postRun",
        "root.persistentPostRun",
      ]
    )
  }

  @Test func formattedVersionHandlesAllCombinations() {
    #expect(
      App(AppOptions(version: "0.1.0", commit: "abc1234", branch: "main")).formattedVersion()
        == "0.1.0 (main@abc1234)")
    #expect(
      App(AppOptions(version: "0.1.0", commit: "abc1234")).formattedVersion() == "0.1.0 (abc1234)")
    #expect(App(AppOptions(version: "0.1.0", branch: "main")).formattedVersion() == "0.1.0 (main)")
    #expect(App(AppOptions(version: "0.1.0")).formattedVersion() == "0.1.0")
    #expect(App(AppOptions(commit: "abc1234", branch: "main")).formattedVersion() == "main@abc1234")
    #expect(App(AppOptions()).formattedVersion() == nil)
  }

  // MARK: - Upgraded UX, Accessibility, DSL, and Async Execution

  @Test func helpRendersOptionsBeforeCommandsAndHidesHiddenItems() throws {
    let app = App(AppOptions(name: "vivace", brief: "test app"))
    try app.root.addFlag(Bool.self, name: "verbose", brief: "Verbose output")
    try app.root.addFlag(Bool.self, name: "secret-flag", brief: "Hidden flag", isHidden: true)
    try app.root.addSubcommand(name: "build", brief: "Build project")
    try app.root.addSubcommand(name: "internal", brief: "Hidden command", isHidden: true)
    _ = try app.parseFrom(["--help"])

    for mode in [HelpMode.short, .full] {
      let text = HelpRenderer.render(
        command: app.root, profile: .none, mode: mode, terminalWidth: 80)
      let optionsPos = try #require(text.range(of: "\nOptions:\n"))
      let commandsPos = try #require(text.range(of: "\nCommands:\n"))
      let builtinsPos = try #require(text.range(of: "\nBuilt-in commands:\n"))
      #expect(optionsPos.lowerBound < commandsPos.lowerBound)
      #expect(commandsPos.lowerBound < builtinsPos.lowerBound)
      #expect(!text.contains("secret-flag"))
      #expect(!text.contains("internal"))
    }
  }

  @Test func persistentFlagsBeforeSubcommandDispatchCorrectly() throws {
    let app = try FixtureApp.make()
    let ctx = try app.parseFrom([
      "--verbose", "project", "init", "api", "--template", "service",
    ])
    #expect(ctx.command.name == "init")
    #expect(ctx.boolFlag("verbose") == true)
    #expect(ctx.positional(0) == "api")
    #expect(ctx.enumFlag(FixtureApp.ProjectTemplate.self, "template") == .service)

    let listCtx = try app.parseFrom(["--config", "forge.toml", "project", "list"])
    #expect(listCtx.command.name == "list")
    #expect(listCtx.stringFlag("config") == "forge.toml")
  }

  @Test func negativeNumbersParseAsPositionalsWhenCommandAcceptsThem() throws {
    let app = makeApp()
    try app.root.addPositional(Positional(name: "offset", required: true))
    try app.root.addPositional(Positional(name: "scale"))
    let ctx = try app.parseFrom(["-42", "-3.5"])
    #expect(ctx.positionals == ["-42", "-3.5"])
  }

  @Test func diagnosticsNameSpecificFlagsPositionalsAndConflicts() throws {
    let app = makeEnvApp()
    try app.root.addFlag(String.self, name: "token", required: true, env: .derived)
    try app.root.addFlag(Int64.self, name: "jobs")
    try app.root.addFlag(Bool.self, name: "json")
    try app.root.addFlag(Bool.self, name: "yaml")
    app.root.addMutuallyExclusive(["json", "yaml"])
    try app.root.addPositional(Positional(name: "target", required: true))
    try app.root.freeze()

    let missingReq = Parser.diagnoseError(
      root: app.root, argv: ["app"], error: .missingRequiredFlag)
    #expect(missingReq.message.contains("--token"))
    #expect(missingReq.hint?.contains("DEMO_TOKEN") == true)

    let missingVal = Parser.diagnoseError(
      root: app.root, argv: ["--jobs"], error: .missingFlagValue)
    #expect(missingVal.message.contains("--jobs"))

    let badInt = Parser.diagnoseError(
      root: app.root, argv: ["--jobs", "many"], error: .invalidInt)
    #expect(badInt.message.contains("--jobs"))
    #expect(badInt.message.contains("many"))

    let missingPos = Parser.diagnoseError(
      root: app.root, argv: ["--token", "t"], error: .missingRequiredPositional)
    #expect(missingPos.message.contains("<target>"))

    let conflict = Parser.diagnoseError(
      root: app.root, argv: ["--token", "t", "--json", "--yaml", "app"],
      error: .mutuallyExclusiveFlags)
    #expect(conflict.message.contains("--json"))
    #expect(conflict.message.contains("--yaml"))
  }

  @Test func declarativeCommandBuilderNamedPositionalExtractAndAsyncRun() async throws {
    struct DeployConfig: Decodable {
      let targetEnv: String
      let failFast: FailFast
      let verbose: Bool
      let artifacts: [String]
    }

    final class Box: @unchecked Sendable {
      var captured: DeployConfig?
    }
    let box = Box()

    let app = try App("builder", brief: "DSL demo", version: "2.0.0") {
      Switch("verbose", short: "v", brief: "Verbose output", persistent: true)
      Subcommand("deploy", brief: "Deploy build outputs") {
        Option("fail-fast", of: FailFast.self, default: .none)
        Argument("target-env", required: true)
        Argument("artifacts", variadic: true)
        AsyncRun { ctx in
          await Task.yield()
          box.captured = try ctx.extract(DeployConfig.self)
        }
      }
    }

    try await app.executeAsync(from: ["-v", "deploy", "staging", "api.tar", "worker.tar"])
    let captured = try #require(box.captured)
    #expect(captured.targetEnv == "staging")
    #expect(captured.failFast == .none)
    #expect(captured.verbose == true)
    #expect(captured.artifacts == ["api.tar", "worker.tar"])
  }
}
