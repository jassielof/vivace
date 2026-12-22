import Foundation
import Vivid

/// Selects where an author field's value comes from.
public enum AuthorSource: Sendable, Equatable {
  /// Use this literal value.
  case custom(String)
  /// Suppress the field entirely.
  case none
  /// Read the value from `HEAD`'s Git commit author.
  case git
}

/// Configuration options for initializing a `Vivace` `App`.
public struct AppOptions: Sendable, Equatable {
  public var name: String
  public var displayName: String?
  public var tagline: String
  public var brief: String
  public var description: String
  public var version: String?
  public var authorName: AuthorSource
  public var authorEmail: AuthorSource
  public var sourceDate: String
  public var envPrefix: String
  public var commit: String
  public var branch: String

  public init(
    name: String = "vivace",
    displayName: String? = nil,
    tagline: String = "",
    brief: String = "",
    description: String = "",
    version: String? = nil,
    authorName: AuthorSource = .none,
    authorEmail: AuthorSource = .none,
    sourceDate: String = "",
    envPrefix: String = "",
    commit: String = "",
    branch: String = ""
  ) {
    self.name = name
    self.displayName = displayName
    self.tagline = tagline
    self.brief = brief
    self.description = description
    self.version = version
    self.authorName = authorName
    self.authorEmail = authorEmail
    self.sourceDate = sourceDate
    self.envPrefix = envPrefix
    self.commit = commit
    self.branch = branch
  }
}

/// High-level application orchestrator for Vivace.
///
/// Owns the root command tree, parses argv input, executes hook lifecycles, and provides
/// helpers for help rendering, styled errors, shell completions, and AsciiDoc documentation.
public final class App {
  public let root: Command
  public private(set) var lastContext: ParseContext?
  public private(set) var environment: [String: String]?
  public private(set) var completionsEnabled: Bool = true
  public private(set) var docsEnabled: Bool = true
  public let customCompletions: Completions.CustomRenderers = Completions.CustomRenderers()
  public let commit: String
  public let branch: String

  private var completionRegistered = false
  private var docsRegistered = false

  public init(_ options: AppOptions = AppOptions()) {
    Terminal.prepareWindowsConsoleIfNeeded(.stdout)
    Terminal.prepareWindowsConsoleIfNeeded(.stderr)

    let resolvedVersion: String? =
      if let v = options.version, !v.isEmpty { v } else { nil }
    let resolvedAuthorName: String =
      switch options.authorName {
      case .custom(let value): value
      case .none: ""
      case .git: GitMetadata.commitAuthor() ?? ""
      }
    let resolvedAuthorEmail: String =
      switch options.authorEmail {
      case .custom(let value): value
      case .none: ""
      case .git: GitMetadata.commitEmail() ?? ""
      }

    self.commit = options.commit
    self.branch = options.branch
    self.root = Command(
      name: options.name,
      displayName: options.displayName ?? options.name,
      tagline: options.tagline,
      brief: options.brief,
      description: options.description,
      version: resolvedVersion,
      authorName: resolvedAuthorName,
      authorEmail: resolvedAuthorEmail,
      gitBranch: options.branch,
      gitCommit: options.commit,
      sourceDate: options.sourceDate,
      envPrefix: options.envPrefix
    )
  }

  /// Supplies the environment map consulted by flags declared with `env`.
  public func setEnvironment(_ environment: [String: String]?) {
    self.environment = environment
  }

  /// Enables or disables automatic registration of the built-in `completion` command.
  public func setCompletionsEnabled(_ enabled: Bool) {
    completionsEnabled = enabled
  }

  /// Enables or disables automatic registration of the built-in `docs` command.
  public func setDocsEnabled(_ enabled: Bool) {
    docsEnabled = enabled
  }

  /// Registers a custom completion-script renderer for `shellName`.
  /// Call before the app first parses.
  public func registerCompletionRenderer(
    _ shellName: String,
    renderer: @escaping Completions.CustomRenderer
  ) {
    customCompletions.register(shellName, renderer: renderer)
  }

  /// Parses explicit argv tokens and returns the resulting `ParseContext`.
  @discardableResult
  public func parseFrom(_ argv: [String]) throws(VivaceError) -> ParseContext {
    try ensureDocsCommand()
    try ensureCompletionCommand()
    try root.freeze()

    let ctx = try Parser.parse(root: root, argv: argv, environment: environment)
    lastContext = ctx
    return ctx
  }

  /// Parses the current process arguments (`CommandLine.arguments` excluding argv[0]).
  @discardableResult
  public func parseProcess() throws(VivaceError) -> ParseContext {
    try parseFrom(Array(CommandLine.arguments.dropFirst()))
  }

  /// Parses and executes command hooks for explicit argv input.
  public func executeFrom(_ argv: [String]) throws {
    try ensureDocsCommand()
    try ensureCompletionCommand()
    try root.freeze()

    if completionsEnabled, let first = argv.first, first == "__complete" {
      let output = Completions.dynamicSuggestions(root: root, args: Array(argv.dropFirst()))
      writeStdout(output)
      return
    }

    if argv.isEmpty && root.helpOnEmptyArgs {
      printHelp(for: root)
      return
    }

    let ctx: ParseContext
    do {
      ctx = try parseFrom(argv)
    } catch {
      if error.isParseError {
        let diagnostic = Parser.diagnoseError(
          root: root,
          argv: argv,
          error: error,
          environment: environment
        )
        printError(diagnostic.message, hint: diagnostic.hint)
      }
      throw error
    }

    if ctx.helpRequested {
      printHelp(for: ctx.command)
      return
    }
    if ctx.shortHelpRequested {
      printShortHelp(for: ctx.command)
      return
    }
    if ctx.versionRequested {
      printVersion()
      return
    }

    try runHooks(ctx: ctx)
  }

  /// Parses and executes command hooks using `CommandLine.arguments`.
  public func executeProcess() throws {
    try executeFrom(Array(CommandLine.arguments.dropFirst()))
  }

  /// Parses and executes both synchronous and asynchronous command hooks for explicit argv input.
  public func executeAsync(from argv: [String]) async throws {
    try ensureDocsCommand()
    try ensureCompletionCommand()
    try root.freeze()

    if completionsEnabled, let first = argv.first, first == "__complete" {
      let output = Completions.dynamicSuggestions(root: root, args: Array(argv.dropFirst()))
      writeStdout(output)
      return
    }

    if argv.isEmpty && root.helpOnEmptyArgs {
      printHelp(for: root)
      return
    }

    let ctx: ParseContext
    do {
      ctx = try parseFrom(argv)
    } catch {
      if error.isParseError {
        let diagnostic = Parser.diagnoseError(
          root: root,
          argv: argv,
          error: error,
          environment: environment
        )
        printError(diagnostic.message, hint: diagnostic.hint)
      }
      throw error
    }

    if ctx.helpRequested {
      printHelp(for: ctx.command)
      return
    }
    if ctx.shortHelpRequested {
      printShortHelp(for: ctx.command)
      return
    }
    if ctx.versionRequested {
      printVersion()
      return
    }

    try await runHooksAsync(ctx: ctx)
  }

  /// Parses and executes synchronous and asynchronous hooks using `CommandLine.arguments`.
  public func executeProcessAsync() async throws {
    try await executeAsync(from: Array(CommandLine.arguments.dropFirst()))
  }

  /// Generates AsciiDoc documentation for the command tree.
  public func generateDocs(_ options: DocOptions = DocOptions()) throws {
    try DocGenerator.generateDocs(root: root, options: options)
  }

  /// Generates a shell completion script for `shell`.
  public func generateCompletions(for shell: Shell) -> String {
    Completions.render(root: root, shell: shell)
  }

  /// Writes a shell completion script for `shell` to `output`.
  public func generateCompletions(for shell: Shell, to output: inout some TextOutputStream) {
    Completions.render(root: root, shell: shell, to: &output)
  }

  /// Renders full help (`--help`) for `command` to stdout.
  public func printHelp(for command: Command) {
    Terminal.prepareWindowsConsoleIfNeeded(.stdout)
    let profile = Terminal.colorProfile(.stdout)
    writeStdout(HelpRenderer.render(command: command, profile: profile, mode: .full))
  }

  /// Renders short help (`-h`) for `command` to stdout.
  public func printShortHelp(for command: Command) {
    Terminal.prepareWindowsConsoleIfNeeded(.stdout)
    let profile = Terminal.colorProfile(.stdout)
    writeStdout(HelpRenderer.render(command: command, profile: profile, mode: .short))
  }

  /// Prints a styled error and optional hint to stderr.
  public func printError(_ message: String, hint: String? = nil) {
    Terminal.prepareWindowsConsoleIfNeeded(.stderr)
    let profile = Terminal.colorProfile(.stderr)
    var out = ""
    Style().fg(.red).render("error:", to: &out, profile: profile)
    out.append(" \(message)\n")
    if let hint {
      Style().fg(.yellow).render("hint:", to: &out, profile: profile)
      out.append(" \(hint)\n")
    }
    if let data = out.data(using: .utf8) {
      FileHandle.standardError.write(data)
    }
  }

  /// Formats the version string shown by `--version` / `-V`.
  public func formattedVersion() -> String? {
    let hasCommit = !commit.isEmpty
    let hasBranch = !branch.isEmpty
    let hasGit = hasCommit || hasBranch

    if root.version == nil && !hasGit {
      return nil
    }

    if let version = root.version {
      if hasBranch && hasCommit { return "\(version) (\(branch)@\(commit))" }
      if hasBranch { return "\(version) (\(branch))" }
      if hasCommit { return "\(version) (\(commit))" }
      return version
    }

    if hasBranch && hasCommit { return "\(branch)@\(commit)" }
    if hasBranch { return branch }
    return commit
  }

  /// Prints the formatted version string to stdout when present.
  public func printVersion() {
    Terminal.prepareWindowsConsoleIfNeeded(.stdout)
    guard let version = formattedVersion() else { return }
    writeStdout("\(version)\n")
  }

  private func runHooks(ctx: ParseContext) throws {
    let chain = ctx.command.collectAncestorPath()
    for cmd in chain {
      try cmd.hooks.persistentPreRun?(ctx)
    }
    try ctx.command.hooks.preRun?(ctx)
    try ctx.command.hooks.run?(ctx)
    try ctx.command.hooks.postRun?(ctx)
    for cmd in chain.reversed() {
      try cmd.hooks.persistentPostRun?(ctx)
    }
  }

  private func runHooksAsync(ctx: ParseContext) async throws {
    let chain = ctx.command.collectAncestorPath()
    for cmd in chain {
      try cmd.hooks.persistentPreRun?(ctx)
      try await cmd.hooks.asyncPersistentPreRun?(ctx)
    }
    try ctx.command.hooks.preRun?(ctx)
    try await ctx.command.hooks.asyncPreRun?(ctx)
    try ctx.command.hooks.run?(ctx)
    try await ctx.command.hooks.asyncRun?(ctx)
    try ctx.command.hooks.postRun?(ctx)
    try await ctx.command.hooks.asyncPostRun?(ctx)
    for cmd in chain.reversed() {
      try cmd.hooks.persistentPostRun?(ctx)
      try await cmd.hooks.asyncPersistentPostRun?(ctx)
    }
  }

  private func ensureCompletionCommand() throws(VivaceError) {
    guard completionsEnabled, !completionRegistered else { return }
    try Completions.registerCompletionCommand(on: root, custom: customCompletions)
    completionRegistered = true
  }

  private func ensureDocsCommand() throws(VivaceError) {
    guard docsEnabled, !docsRegistered else { return }
    try DocGenerator.registerDocsCommand(on: root)
    docsRegistered = true
  }

  private func writeStdout(_ text: String) {
    if let data = text.data(using: .utf8) {
      FileHandle.standardOutput.write(data)
    }
  }
}
