import Foundation
import Testing

@testable import Vivace

@Suite("Shell Completions and Detection")
struct CompletionTests {
  private func makeApp() -> App {
    App(AppOptions(name: "vivace", brief: "test app", version: "1.2.3"))
  }

  private func loadSnapshot(_ name: String) throws -> String {
    let testFile = URL(fileURLWithPath: #filePath)
    let snapshotURL = testFile.deletingLastPathComponent()
      .appendingPathComponent("Snapshots")
      .appendingPathComponent(name)
    return try String(contentsOf: snapshotURL, encoding: .utf8)
      .replacingOccurrences(of: "\r\n", with: "\n")
  }

  private func findExecutable(_ name: String) -> String? {
    let env = ProcessInfo.processInfo.environment
    let pathValue = env["PATH"] ?? env["Path"] ?? ""
    #if os(Windows)
      let separator: Character = ";"
      let extensions = (env["PATHEXT"] ?? ".EXE;.CMD;.BAT;.COM")
        .split(separator: ";")
        .map(String.init)
    #else
      let separator: Character = ":"
      let extensions = [""]
    #endif

    let fm = FileManager.default
    for dir in pathValue.split(separator: separator) {
      let dirURL = URL(fileURLWithPath: String(dir))
      for ext in extensions {
        let candidate = dirURL.appendingPathComponent(name + ext).path
        if fm.fileExists(atPath: candidate) && fm.isExecutableFile(atPath: candidate) {
          return candidate
        }
      }
    }
    return nil
  }

  private func sourceSnapshot(name: String, contents: String, shell: Shell) throws {
    let dir = FileManager.default.temporaryDirectory
      .appendingPathComponent("vivace-comp-\(UUID().uuidString)")
    try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: dir) }

    let fileURL = dir.appendingPathComponent(name)
    try Data(contents.utf8).write(to: fileURL)
    let path = fileURL.path
    let escapedNuPath = path.replacingOccurrences(of: "\\", with: "\\\\")

    let exeName: String
    let args: [String]
    switch shell {
    case .bash:
      exeName = "bash"
      args = ["-c", "source \"$1\"", "bash", path]
    case .zsh:
      exeName = "zsh"
      args = ["-fc", "function compdef { :; }; source \"$1\"", "zsh", path]
    case .fish:
      exeName = "fish"
      args = ["-c", "source $argv[1]", path]
    case .nu:
      exeName = "nu"
      args = ["--no-config-file", "--commands", "source \"\(escapedNuPath)\""]
    case .pwsh:
      exeName = "pwsh"
      let escapedPSPath = path.replacingOccurrences(of: "'", with: "''")
      args = ["-NoLogo", "-NoProfile", "-NonInteractive", "-Command", ". '\(escapedPSPath)'"]
    }

    guard let exe = findExecutable(exeName) else {
      if ProcessInfo.processInfo.environment["VIVACE_REQUIRE_SHELLS"] == "1" {
        Issue.record("Missing \(exeName) on PATH while testing \(name)")
      }
      return
    }

    let process = Process()
    process.executableURL = URL(fileURLWithPath: exe)
    process.arguments = args
    process.standardOutput = FileHandle.nullDevice
    let errPipe = Pipe()
    process.standardError = errPipe

    try process.run()
    process.waitUntilExit()
    let stderr =
      String(data: errPipe.fileHandleForReading.readDataToEndOfFile(), encoding: .utf8) ?? ""
    #expect(process.terminationStatus == 0, "\(exeName) could not load \(name):\n\(stderr)")
  }

  @Test func sharedFixtureShellCompletionsMatchExpectedSnapshots() throws {
    let cases: [(Shell, String)] = [
      (.bash, "vivace.bash"),
      (.zsh, "vivace.zsh"),
      (.fish, "vivace.fish"),
      (.nu, "vivace.nu"),
      (.pwsh, "vivace.ps1"),
    ]

    for (shell, fileName) in cases {
      let app = try FixtureApp.make()
      _ = try app.parseFrom([])
      let current = app.generateCompletions(for: shell)
      let expected = try loadSnapshot(fileName)
      #expect(current == expected, "Snapshot mismatch for \(fileName)")
    }
  }

  @Test func completionSnapshotsLoadInTargetShells() throws {
    #if os(Windows)
      try sourceSnapshot(name: "vivace.ps1", contents: try loadSnapshot("vivace.ps1"), shell: .pwsh)
      try sourceSnapshot(name: "vivace.nu", contents: try loadSnapshot("vivace.nu"), shell: .nu)
    #else
      try sourceSnapshot(
        name: "vivace.bash", contents: try loadSnapshot("vivace.bash"), shell: .bash)
      try sourceSnapshot(name: "vivace.zsh", contents: try loadSnapshot("vivace.zsh"), shell: .zsh)
      try sourceSnapshot(
        name: "vivace.fish", contents: try loadSnapshot("vivace.fish"), shell: .fish)
      try sourceSnapshot(name: "vivace.nu", contents: try loadSnapshot("vivace.nu"), shell: .nu)
    #endif
  }

  @Test func completionCommandWithoutShellFallsBackToDetection() throws {
    let app = makeApp()
    let ctx = try app.parseFrom(["completion"])
    #expect(!ctx.helpRequested)
    #expect(ctx.command.name == "completion")
    #expect(ctx.positional(0) == nil)
  }

  @Test func completionHelpSaysShellIsOptionalAndDetected() throws {
    let app = makeApp()
    _ = try app.parseFrom([])
    let completion = app.root.findSubcommand("completion")!
    let text = HelpRenderer.render(
      command: completion, profile: .none, mode: .full, terminalWidth: 80)
    #expect(text.contains("[shell]"))
    #expect(text.contains("Default: the shell running this program"))
  }

  @Test func completionsAliasResolvesToCompletionCommand() throws {
    let app = makeApp()
    let ctx = try app.parseFrom(["completions", "bash"])
    #expect(!ctx.helpRequested)
    #expect(ctx.command.name == "completion")
    #expect(ctx.positional(0) == "bash")
  }

  @Test func dynamicSuggestionsPairSubcommandsWithBrief() throws {
    let app = try FixtureApp.make()
    _ = try app.parseFrom([])
    let output = Completions.dynamicSuggestions(root: app.root, args: [""])
    #expect(!app.root.subcommands.isEmpty)
    for sub in app.root.subcommands where !sub.isHidden {
      #expect(output.contains("\(sub.name)\t\(sub.brief)\n"))
    }
    #expect(!output.contains("debug\t"))
    #expect(output.contains("help\tPrint this message or the help of the given subcommand(s)\n"))
  }

  @Test func dynamicSuggestionsDescribeFlagsAndNormalizeDescriptions() throws {
    let app = makeApp()
    try app.root.addSubcommand(name: "sync", brief: "First line.\nSecond\tline.")
    try app.root.addSubcommand(name: "quiet")
    _ = try app.parseFrom([])

    let flags = Completions.dynamicSuggestions(root: app.root, args: ["-"])
    #expect(flags.contains("--help\tPrint help\n"))
    #expect(flags.contains("-V\tPrint version\n"))

    #expect(Completions.dynamicSuggestions(root: app.root, args: ["s"]) == "sync\tFirst line.\n")
    #expect(Completions.dynamicSuggestions(root: app.root, args: ["q"]) == "quiet\n")
  }

  @Test func shellAliasesResolveToCanonicalShell() {
    #expect(Shell.parse("pwsh") == .pwsh)
    #expect(Shell.parse("powershell") == .pwsh)
    #expect(Shell.parse("nu") == .nu)
    #expect(Shell.parse("nushell") == .nu)
    #expect(Shell.parse("sh") == nil)

    for spelling in Shell.allowedValues {
      #expect(Shell.parse(spelling) != nil)
    }
  }

  @Test func completionHelpListsEachShellOnceWithAliases() throws {
    let app = makeApp()
    _ = try app.parseFrom([])
    let completion = app.root.findSubcommand("completion")!
    let text = HelpRenderer.render(
      command: completion, profile: .none, mode: .full, terminalWidth: 80)
    #expect(text.contains("PowerShell (alias: pwsh)"))
    #expect(text.contains("Nushell (alias: nu)"))
    #expect(!text.contains("• pwsh"))
    #expect(!text.contains("• nu "))
    #expect(text.contains("• bash"))
  }

  @Test func completionCommandAcceptsShellAliasesAndRejectsUnknown() throws {
    let app = makeApp()
    for shell in ["powershell", "nushell", "pwsh", "nu", "bash"] {
      let ctx = try app.parseFrom(["completion", shell])
      #expect(ctx.command.name == "completion")
      #expect(ctx.positional(0) == shell)
    }
    #expect(throws: VivaceError.invalidEnumValue) {
      try app.parseFrom(["completion", "sh"])
    }
  }

  @Test func customCompletionRendererRegistrationAndOverride() throws {
    let app = makeApp()
    app.registerCompletionRenderer("elvish") { cmd, out in
      out.append("# elvish completions for \(cmd.name)\n")
    }
    let ctx = try app.parseFrom(["completion", "elvish"])
    #expect(ctx.positional(0) == "elvish")

    let rendered = try Completions.renderNamed(
      root: app.root, shell: "elvish", custom: app.customCompletions)
    #expect(rendered == "# elvish completions for \(app.root.name)\n")

    let overrideRegistry = Completions.CustomRenderers()
    overrideRegistry.register("bash") { cmd, out in
      out.append("# custom bash for \(cmd.name)\n")
    }
    let acme = Command(name: "acme")
    #expect(
      try Completions.renderNamed(root: acme, shell: "bash", custom: overrideRegistry)
        == "# custom bash for acme\n")
    #expect(throws: VivaceError.invalidEnumValue) {
      try Completions.renderNamed(root: acme, shell: "tcsh", custom: overrideRegistry)
    }
    #expect(
      try Completions.renderNamed(root: acme, shell: "bash", custom: nil).contains(
        "_acme_completion"))
    #expect(throws: VivaceError.invalidEnumValue) {
      try Completions.renderNamed(root: acme, shell: "elvish", custom: nil)
    }
  }

  @Test func customRendererMergesWithoutDuplicatingBuiltIns() throws {
    let root = Command(name: "acme")
    let custom = Completions.CustomRenderers()
    custom.register("elvish") { cmd, out in out.append("# elvish for \(cmd.name)\n") }
    custom.register("bash") { cmd, out in out.append("# bash for \(cmd.name)\n") }

    try Completions.registerCompletionCommand(on: root, custom: custom)
    let allowed = root.findSubcommand("completion")?.positionals.first?.allowedValues ?? []
    #expect(allowed.contains("elvish"))
    #expect(allowed.count == Shell.allowedValues.count + 1)

    let extra = Completions.buildExtraShells(custom: custom)
    #expect(extra.contains(ShellDetect.ExtraShell(process: "elvish", spelling: "elvish")))
    #expect(Completions.buildExtraShells(custom: nil).isEmpty)
    #expect(Completions.buildExtraShells(custom: Completions.CustomRenderers()).isEmpty)
  }

  @Test func detectionFailureMessageNamesProgramAndShells() {
    let unknown = Completions.describeDetectionFailure(
      program: "typm",
      detection: .unknown,
      allowed: Shell.allowedValues
    )
    #expect(
      unknown
        == "error: could not tell which shell is running typm.\nName the one you want: typm completion <bash|zsh|fish|powershell|nushell>\n"
    )

    let unsupported = Completions.describeDetectionFailure(
      program: "typm",
      detection: .unsupported("tcsh"),
      allowed: Shell.allowedValues
    )
    #expect(
      unsupported.hasPrefix("error: the shell running typm (tcsh) has no completion script.\n"))
    #expect(unsupported.contains("<bash|zsh|fish|powershell|nushell>"))

    let withCustom = Completions.describeDetectionFailure(
      program: "typm",
      detection: .unknown,
      allowed: ["bash", "elvish"]
    )
    #expect(withCustom.contains("<bash|elvish>"))
  }

  @Test func setCompletionsEnabledToggle() throws {
    let disabled = makeApp()
    disabled.setCompletionsEnabled(false)
    _ = try disabled.parseFrom([])
    #expect(disabled.root.findSubcommand("completion") == nil)
    #expect(disabled.root.findSubcommand("completions") == nil)

    let enabled = makeApp()
    _ = try enabled.parseFrom([])
    #expect(enabled.root.findSubcommand("completion") != nil)
  }

  // MARK: - ShellDetect unit tests

  @Test func shellDetectClassifyHandlesAllSpellings() {
    #expect(ShellDetect.classify("bash") == .shell("bash"))
    #expect(ShellDetect.classify("-bash") == .shell("bash"))
    #expect(ShellDetect.classify("/usr/bin/bash") == .shell("bash"))
    #expect(ShellDetect.classify("C:\\Program Files\\Git\\usr\\bin\\bash.exe") == .shell("bash"))
    #expect(ShellDetect.classify("/bin/zsh") == .shell("zsh"))
    #expect(ShellDetect.classify("Fish") == .shell("fish"))
    #expect(ShellDetect.classify("pwsh.exe") == .shell("powershell"))
    #expect(ShellDetect.classify("PowerShell.EXE") == .shell("powershell"))
    #expect(ShellDetect.classify("nu.exe") == .shell("nushell"))
    #expect(ShellDetect.classify("/home/u/.cargo/bin/nu") == .shell("nushell"))

    #expect(ShellDetect.classify("/bin/tcsh") == .blocker("tcsh"))
    #expect(ShellDetect.classify("elvish") == .blocker("elvish"))
    #expect(ShellDetect.classify("swift.exe") == .other)
    #expect(ShellDetect.classify("WindowsTerminal.exe") == .other)
    #expect(ShellDetect.classify("bashful") == .other)
    #expect(ShellDetect.classify("") == .other)

    let extra = [ShellDetect.ExtraShell(process: "elvish", spelling: "elvish")]
    #expect(ShellDetect.classify("elvish", extra: extra) == .shell("elvish"))
    #expect(ShellDetect.classify("/usr/bin/elvish", extra: extra) == .shell("elvish"))
  }

  @Test func shellDetectWalkAncestryRules() {
    let winProvider = ShellDetect.TableProcessProvider(processes: [
      .init(pid: 1, parent: 0, name: "explorer.exe"),
      .init(pid: 2, parent: 1, name: "pwsh.exe"),
      .init(pid: 3, parent: 2, name: "swift.exe"),
      .init(pid: 4, parent: 3, name: "typm.exe"),
    ])
    #expect(ShellDetect.walk(provider: winProvider, ownPID: 4) == .shell("powershell"))

    let nestedProvider = ShellDetect.TableProcessProvider(processes: [
      .init(pid: 1, parent: 0, name: "-bash"),
      .init(pid: 2, parent: 1, name: "nu"),
      .init(pid: 3, parent: 2, name: "typm"),
    ])
    #expect(ShellDetect.walk(provider: nestedProvider, ownPID: 3) == .shell("nushell"))

    let wrapperProvider = ShellDetect.TableProcessProvider(processes: [
      .init(pid: 1, parent: 0, name: "/bin/bash"),
      .init(pid: 2, parent: 1, name: "make"),
      .init(pid: 3, parent: 2, name: "/bin/sh"),
      .init(pid: 4, parent: 3, name: "typm"),
    ])
    #expect(ShellDetect.walk(provider: wrapperProvider, ownPID: 4) == .shell("bash"))

    let blockedProvider = ShellDetect.TableProcessProvider(processes: [
      .init(pid: 1, parent: 0, name: "bash"),
      .init(pid: 2, parent: 1, name: "/bin/tcsh"),
      .init(pid: 3, parent: 2, name: "typm"),
    ])
    #expect(ShellDetect.walk(provider: blockedProvider, ownPID: 3) == .unsupported("tcsh"))
    #expect(
      ShellDetect.walk(
        provider: blockedProvider,
        ownPID: 3,
        extra: [.init(process: "tcsh", spelling: "tcsh")]
      ) == .shell("tcsh")
    )

    let noShell = ShellDetect.TableProcessProvider(processes: [
      .init(pid: 1, parent: 0, name: "init"),
      .init(pid: 2, parent: 1, name: "cron"),
      .init(pid: 3, parent: 2, name: "typm"),
    ])
    #expect(ShellDetect.walk(provider: noShell, ownPID: 3) == .unknown)
    #expect(ShellDetect.walk(provider: noShell, ownPID: 99) == .unknown)

    let orphan = ShellDetect.TableProcessProvider(processes: [
      .init(pid: 5, parent: 4, name: "typm")
    ])
    #expect(ShellDetect.walk(provider: orphan, ownPID: 5) == .unknown)

    let loop = ShellDetect.TableProcessProvider(processes: [
      .init(pid: 1, parent: 2, name: "a"),
      .init(pid: 2, parent: 1, name: "b"),
      .init(pid: 3, parent: 2, name: "typm"),
    ])
    #expect(ShellDetect.walk(provider: loop, ownPID: 3) == .unknown)
  }

  @Test func shellDetectParsersHandleAwkwardInputs() {
    let plain = ShellDetect.parseStat("1234 (bash) S 1200 1234 1234 0 -1\n")
    #expect(plain?.parent == 1200)
    #expect(plain?.comm == "bash")

    let awkward = ShellDetect.parseStat("77 (my (weird) name) R 41 77 77 0\n")
    #expect(awkward?.parent == 41)
    #expect(awkward?.comm == "my (weird) name")
    #expect(ShellDetect.parseStat("garbage") == nil)
    #expect(ShellDetect.parseStat("1 (x) S notanumber") == nil)

    let macOS = ShellDetect.parsePS("  501 /bin/zsh\n")
    #expect(macOS?.parent == 501)
    #expect(macOS?.name == "/bin/zsh")

    let spaced = ShellDetect.parsePS("42 /Applications/Some App.app/Contents/MacOS/some\n")
    #expect(spaced?.name == "/Applications/Some App.app/Contents/MacOS/some")
    #expect(ShellDetect.parsePS("") == nil)
    #expect(ShellDetect.parsePS("12") == nil)
    #expect(ShellDetect.parsePS("x /bin/zsh") == nil)
  }

  @Test func dynamicSuggestionsCompleteFlagValuesPositionalsAndHideHidden() throws {
    let app = try FixtureApp.make()
    try app.root.addSubcommand(name: "secret-cmd", brief: "Hidden", isHidden: true)
    try app.root.addFlag(Bool.self, name: "secret-flag", brief: "Hidden", isHidden: true)
    _ = try app.parseFrom([])

    let rootItems = Completions.dynamicSuggestions(root: app.root, args: [""])
    #expect(!rootItems.contains("secret-cmd"))
    let rootFlags = Completions.dynamicSuggestions(root: app.root, args: ["--"])
    #expect(!rootFlags.contains("secret-flag"))

    let strategyValues = Completions.dynamicSuggestions(
      root: app.root, args: ["release", "staging", "--strategy", "ca"])
    #expect(strategyValues == "canary\n")

    let envValues = Completions.dynamicSuggestions(root: app.root, args: ["release", "st"])
    #expect(envValues == "staging\tPre-production\n")

    let shellValues = Completions.dynamicSuggestions(root: app.root, args: ["completion", "p"])
    #expect(shellValues.contains("powershell\tPowerShell\n"))
    #expect(shellValues.contains("pwsh\talias of powershell\n"))
  }
}
