import Foundation
import Testing
import Vivace

@Suite("Documentation Generation")
struct DocGenTests {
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

  private func withTempDir(_ body: (URL) throws -> Void) throws {
    let dir = FileManager.default.temporaryDirectory
      .appendingPathComponent("vivace-docgen-\(UUID().uuidString)")
    try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: dir) }
    try body(dir)
  }

  private func findExecutable(_ names: [String]) -> String? {
    let env = ProcessInfo.processInfo.environment
    let pathValue = env["PATH"] ?? ""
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
    for name in names {
      for dir in pathValue.split(separator: separator) {
        let dirURL = URL(fileURLWithPath: String(dir))
        for ext in extensions {
          let candidate = dirURL.appendingPathComponent(name + ext).path
          if fm.fileExists(atPath: candidate) && fm.isExecutableFile(atPath: candidate) {
            return candidate
          }
        }
      }
    }
    return nil
  }

  private func expectWellSpacedHeadings(_ doc: String) {
    let lines = doc.split(separator: "\n", omittingEmptySubsequences: false).map(String.init)
    var inBlock = false

    for (i, line) in lines.enumerated() {
      if line == "----" || line == "====" || line == "|===" {
        inBlock.toggle()
        continue
      }
      if inBlock || i == 0 { continue }

      let previous = lines[i - 1]
      let next = i + 1 < lines.count ? lines[i + 1] : ""

      if line.hasPrefix("[#") && !previous.isEmpty {
        Issue.record("Anchor on line \(i + 1) needs a blank line before it: \(line)")
      }

      let markers = line.prefix(while: { $0 == "=" }).count
      if markers > 0 && markers < line.count
        && line[line.index(line.startIndex, offsetBy: markers)] == " "
      {
        let anchored = previous.hasPrefix("[#")
        if !previous.isEmpty && !anchored {
          Issue.record("Heading on line \(i + 1) needs a blank line before it: \(line)")
        }
        if !next.isEmpty {
          Issue.record("Heading on line \(i + 1) needs a blank line after it: \(line)")
        }
      }
    }
  }

  @Test func sharedFixtureAsciiDocMatchesExpectedSnapshot() throws {
    let app = try FixtureApp.make()
    _ = try app.parseFrom([])
    let current = DocGenerator.renderDocs(root: app.root)
    let expected = try loadSnapshot("vivace.adoc")

    #expect(current == expected)
    #expect(!current.contains("== Commands"))
    #expect(!current.contains("\n\n\n"))
  }

  @Test func asciiDocSnapshotRendersWithInstalledProcessor() throws {
    guard let processor = findExecutable(["asciidoctor", "asciidoctorj"]) else {
      return
    }
    let snapshot = try loadSnapshot("vivace.adoc")
    try withTempDir { dir in
      let fileURL = dir.appendingPathComponent("vivace.adoc")
      try Data(snapshot.utf8).write(to: fileURL)

      let process = Process()
      process.executableURL = URL(fileURLWithPath: processor)
      process.arguments = ["--out-file", "-", fileURL.path]
      process.standardOutput = FileHandle.nullDevice
      let errPipe = Pipe()
      process.standardError = errPipe

      try process.run()
      process.waitUntilExit()
      let stderr =
        String(data: errPipe.fileHandleForReading.readDataToEndOfFile(), encoding: .utf8) ?? ""
      #expect(process.terminationStatus == 0, "asciidoctor failed: \(stderr)")
    }
  }

  @Test func docGeneratorWritesSingleAsciiDocFileByDefault() throws {
    let app = makeApp()
    try app.root.addFlag(
      Bool.self, name: "verbose", short: "v", brief: "Verbose output", persistent: true)
    let commit = try app.root.addSubcommand(name: "commit", brief: "Record changes")
    try commit.addFlag(
      String.self, name: "message", short: "m", brief: "Commit message", required: true)

    try withTempDir { dir in
      try DocGenerator.generateDocs(root: app.root, options: DocOptions(outputDir: dir.path))
      let content = try String(
        contentsOf: dir.appendingPathComponent("vivace.adoc"), encoding: .utf8)
      #expect(content.contains("= vivace"))
      #expect(!content.contains("== Command Index"))
      #expect(content.contains("[#cmd-vivace-commit]"))
      #expect(content.contains("--message <STRING>"))
    }
  }

  @Test func docGeneratorRendersNestedCommandsAsFlatReferenceEntries() throws {
    let app = makeApp()
    let remote = try app.root.addSubcommand(name: "remote", brief: "Manage remotes")
    try remote.addSubcommand(name: "add", brief: "Add a remote")

    try withTempDir { dir in
      try DocGenerator.generateDocs(root: app.root, options: DocOptions(outputDir: dir.path))
      let doc = try String(contentsOf: dir.appendingPathComponent("vivace.adoc"), encoding: .utf8)
      #expect(doc.contains("[#cmd-vivace-remote]"))
      #expect(doc.contains("[#cmd-vivace-remote-add]"))
      #expect(doc.contains("=== `vivace remote add`"))
    }
  }

  @Test func docGeneratorRendersExamplesAsCaptionedBlocks() throws {
    let app = makeApp()
    app.root.examples = [CLIExample(description: "Show help", command: "vivace --help")]

    let doc = DocGenerator.renderDocs(root: app.root)
    #expect(!doc.contains("== Examples"))
    #expect(doc.contains(".Show help\n====\n[source,sh]\n----\nvivace --help\n----\n===="))
  }

  @Test func docGeneratorEmitsCustomExampleContentWithoutHeading() throws {
    let app = makeApp()
    try app.root.addFlag(
      Bool.self,
      name: "verbose",
      brief: "Verbose output",
      examples: [
        CLIExample(
          description: "Enable verbose mode",
          content: """
            NOTE: This is prose, not a shell command.
            +
            [source,sh]
            ----
            vivace --verbose
            ----
            """
        )
      ]
    )
    try app.root.freeze()

    let doc = DocGenerator.renderDocs(root: app.root)
    #expect(!doc.contains("==== Examples"))
    #expect(!doc.contains("====== Examples"))
    #expect(doc.contains(".Enable verbose mode\n====\nNOTE: This is prose, not a shell command."))
    #expect(doc.contains("vivace --verbose"))
  }

  @Test func docGeneratorUsesValidSectionLevelsAndRootXrefAnchor() throws {
    let app = makeApp()
    let run = try app.root.addSubcommand(name: "run", brief: "Run the app")
    try run.addFlag(Bool.self, name: "dry-run", brief: "Do not apply changes")
    try app.root.addFlag(
      [KeyValuePair].self,
      name: "rule",
      short: "r",
      allowedKeys: ["alpha"],
      allowedValues: ["allow", "deny"],
      keyMetavar: "RULE",
      valueMetavar: "LEVEL"
    )

    let doc = DocGenerator.renderDocs(root: app.root)
    let rootAnchor = doc.range(of: "[#cmd-vivace]")!.lowerBound
    let synopsis = doc.range(of: "== Synopsis")!.lowerBound
    #expect(rootAnchor < synopsis)
    #expect(!doc.contains("===== Options"))
    #expect(doc.contains("==== Options"))
    #expect(doc.contains("xref:cmd-vivace[`vivace`]"))
    #expect(!doc.contains("== Commands"))
    #expect(!doc.contains("* xref:cmd-vivace-help[`vivace help`]"))
  }

  @Test func appDocsIncludeConfiguredAuthorAndRevisionMetadata() throws {
    let app = App(
      AppOptions(
        name: "vivace",
        displayName: "Git",
        tagline: "Distributed Version Control",
        brief: "test app",
        version: "1.2.3",
        authorName: .custom("Ada Lovelace"),
        authorEmail: .custom("ada@example.com"),
        sourceDate: "2026-05-01",
        commit: "abc1234",
        branch: "main"
      )
    )

    let doc = DocGenerator.renderDocs(root: app.root)
    #expect(doc.contains("= Git: Distributed Version Control"))
    #expect(doc.contains("Ada Lovelace <ada@example.com>"))
    #expect(doc.contains("v1.2.3, 2026-05-01 -- main (abc1234)"))
  }

  @Test func generateDocsRefusesExistingOutputWhenOverwriteIsFalse() throws {
    let app = makeApp()
    try withTempDir { dir in
      try DocGenerator.generateDocs(
        root: app.root,
        options: DocOptions(outputDir: dir.path, outputFileName: "cli.adoc")
      )
      #expect(throws: VivaceError.pathAlreadyExists) {
        try DocGenerator.generateDocs(
          root: app.root,
          options: DocOptions(outputDir: dir.path, outputFileName: "cli.adoc", overwrite: false)
        )
      }
    }
  }

  @Test func sharedFixtureAsciiDocSeparatesHeadings() throws {
    let app = try FixtureApp.make()
    _ = try app.parseFrom([])
    expectWellSpacedHeadings(DocGenerator.renderDocs(root: app.root))
  }

  @Test func generatedAsciiDocKeepsAngleBracketsLiteralAndEscapesBraces() throws {
    let app = makeApp()
    try app.root.addSubcommand(
      name: "bundle",
      brief: "Copy into <output-dir>/<name>.",
      description: "Imports become @<namespace>/<name>:<version> and {attr} stays literal."
    )
    _ = try app.parseFrom([])

    let current = DocGenerator.renderDocs(root: app.root)
    #expect(current.contains("Copy into <output-dir>/<name>."))
    #expect(current.contains("@<namespace>/<name>:<version>"))
    #expect(!current.contains("\\<"))
    #expect(!current.contains("\\>"))
    #expect(current.contains("\\{attr\\}"))
    expectWellSpacedHeadings(current)
  }

  @Test func generatedAsciiDocListsPositionalDefault() throws {
    let app = makeApp()
    let open = try app.root.addSubcommand(name: "open")
    try open.addPositional(
      Positional(name: "target", brief: "What to open.", defaultHint: "the current directory")
    )
    try open.addPositional(Positional(name: "extra", brief: "No default here."))
    _ = try app.parseFrom([])

    let current = DocGenerator.renderDocs(root: app.root)
    #expect(current.contains("*Default:* the current directory"))
    #expect(current.components(separatedBy: "*Default:* the current directory").count - 1 == 1)
    expectWellSpacedHeadings(current)
  }

  @Test func setDocsEnabledToggle() throws {
    let disabled = makeApp()
    disabled.setDocsEnabled(false)
    _ = try disabled.parseFrom([])
    #expect(disabled.root.findSubcommand("docs") == nil)

    let enabled = makeApp()
    _ = try enabled.parseFrom([])
    #expect(enabled.root.findSubcommand("docs") != nil)
  }
}
