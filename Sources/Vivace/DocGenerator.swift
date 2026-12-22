import Foundation

/// AsciiDoc `:toc:` placement attribute.
public enum TocPosition: String, Sendable, Equatable {
  case auto
  case macro
  case preamble
  case left
  case right
}

/// Options for AsciiDoc documentation generation.
public struct DocOptions: Sendable, Equatable {
  public var outputDir: String
  public var outputFileName: String
  public var includeHidden: Bool
  public var overwrite: Bool
  public var tocPosition: TocPosition

  public init(
    outputDir: String = ".build/docs",
    outputFileName: String = "",
    includeHidden: Bool = false,
    overwrite: Bool = true,
    tocPosition: TocPosition = .auto
  ) {
    self.outputDir = outputDir
    self.outputFileName = outputFileName
    self.includeHidden = includeHidden
    self.overwrite = overwrite
    self.tocPosition = tocPosition
  }
}

public struct ExampleDoc: Sendable, Equatable {
  public let description: String
  public let content: String
}

public struct PositionalDoc: Sendable, Equatable {
  public let name: String
  public let display: String
  public let brief: String
  public let description: String
  public let required: Bool
  public let variadic: Bool
  public let possibleValues: [String]
  public let defaultHint: String
}

public struct FlagDoc: Sendable, Equatable {
  public let name: String
  public let fullSignature: String
  public let brief: String
  public let description: String
  public let defaultValue: String
  public let hasDefault: Bool
  public let scope: String
  public let possibleValues: [String]
  public let hasPossibleValues: Bool
  public let isBuiltin: Bool
  public let hasKeyValueMetadata: Bool
  public let kvKeys: [KeyValueKeyMeta]
  public let kvValues: [KeyValueValueMeta]
  public let kvOverrideNote: String
  public let flagExamples: [ExampleDoc]
  public let kvExamples: [ExampleDoc]
}

public struct SubcommandDoc: Sendable, Equatable {
  public let name: String
  public let displayPath: String
  public let anchor: String
  public let brief: String
}

public struct CommandDoc: Sendable, Equatable {
  public let name: String
  public let displayPath: String
  public let anchor: String
  public let brief: String
  public let description: String
  public let usage: String
  public let parentDisplayPath: String
  public let parentAnchor: String
  public let hasParent: Bool
  public let positionals: [PositionalDoc]
  public let options: [FlagDoc]
  public let hasUserOptions: Bool
  public let subcommands: [SubcommandDoc]
}

public struct DocumentModel: Sendable, Equatable {
  public let binaryName: String
  public let displayName: String
  public let tagline: String
  public let description: String
  public let version: String
  public let authorName: String
  public let authorEmail: String
  public let gitRef: String
  public let sourceDate: String
  public let toc: String
  public let appExamples: [ExampleDoc]
  public let rootOptionsHeading: String
  public let root: CommandDoc
  public let subcommandReference: [CommandDoc]
}

/// AsciiDoc documentation generator for Vivace command trees.
public enum DocGenerator {
  /// Generates AsciiDoc documentation and writes it to disk.
  public static func generateDocs(root: Command, options: DocOptions = DocOptions()) throws {
    let fm = FileManager.default
    try fm.createDirectory(atPath: options.outputDir, withIntermediateDirectories: true)

    let doc = renderDocs(root: root, options: options)
    let fileName = options.outputFileName.isEmpty ? "\(root.name).adoc" : options.outputFileName
    let outputURL = URL(fileURLWithPath: options.outputDir).appendingPathComponent(fileName)

    if !options.overwrite && fm.fileExists(atPath: outputURL.path) {
      throw VivaceError.pathAlreadyExists
    }

    try Data(doc.utf8).write(to: outputURL, options: .atomic)
  }

  /// Renders the complete AsciiDoc document without writing it to disk.
  public static func renderDocs(root: Command, options: DocOptions = DocOptions()) -> String {
    let model = buildDocumentModel(root: root, options: options)
    return renderModel(model)
  }

  /// Registers the built-in `docs` subcommand on `root`.
  public static func registerDocsCommand(on root: Command) throws(VivaceError) {
    if root.findSubcommand("docs") != nil { return }
    let docs = try root.addSubcommand(
      name: "docs",
      brief: "Print AsciiDoc documentation for this CLI to standard output"
    )
    docs.isBuiltin = true
    docs.setHooks(
      Hooks(run: { ctx in
        let output = renderDocs(root: ctx.command.rootCommand)
        if let data = output.data(using: .utf8) {
          FileHandle.standardOutput.write(data)
        }
      })
    )
  }

  /// Builds the structured documentation model for `root`.
  public static func buildDocumentModel(root: Command, options: DocOptions = DocOptions())
    -> DocumentModel
  {
    var commands: [CommandDoc] = []
    collectCommandDocs(cmd: root, into: &commands, includeHidden: options.includeHidden)
    commands.append(makeHelpCommandDoc(root: root))

    let displayName = root.displayName.isEmpty ? root.name : root.displayName
    let rootDoc = commands[0]
    let rootOptionsHeading = rootDoc.hasUserOptions ? "Global options" : "Options"

    return DocumentModel(
      binaryName: root.name,
      displayName: displayName,
      tagline: root.tagline,
      description: root.description.isEmpty ? root.brief : root.description,
      version: root.version ?? "",
      authorName: root.authorName,
      authorEmail: root.authorEmail,
      gitRef: formatGitRef(branch: root.gitBranch, commit: root.gitCommit),
      sourceDate: root.sourceDate,
      toc: options.tocPosition.rawValue,
      appExamples: buildExamples(root.examples ?? []),
      rootOptionsHeading: rootOptionsHeading,
      root: rootDoc,
      subcommandReference: commands.count > 1 ? Array(commands.dropFirst()) : []
    )
  }

  // MARK: - Model Construction

  private static func collectCommandDocs(
    cmd: Command,
    into out: inout [CommandDoc],
    includeHidden: Bool
  ) {
    if cmd.isHidden && !includeHidden {
      for sub in cmd.subcommands {
        collectCommandDocs(cmd: sub, into: &out, includeHidden: includeHidden)
      }
      return
    }
    out.append(makeCommandDoc(cmd: cmd, includeHidden: includeHidden))
    for sub in cmd.subcommands {
      collectCommandDocs(cmd: sub, into: &out, includeHidden: includeHidden)
    }
  }

  private static func makeHelpCommandDoc(root: Command) -> CommandDoc {
    let displayPath = "\(root.name) help"
    return CommandDoc(
      name: "help",
      displayPath: displayPath,
      anchor: anchorForDisplayPath(displayPath),
      brief: "Print this message or the help of the given subcommand(s)",
      description: "",
      usage: "\(root.name) help [COMMAND]...",
      parentDisplayPath: root.name,
      parentAnchor: anchorForDisplayPath(root.name),
      hasParent: true,
      positionals: [],
      options: [],
      hasUserOptions: false,
      subcommands: []
    )
  }

  private static func makeCommandDoc(cmd: Command, includeHidden: Bool) -> CommandDoc {
    let chain = cmd.collectAncestorPath()
    let displayPath = chain.map(\.name).joined(separator: " ")
    let options = buildOptions(cmd: cmd, includeHidden: includeHidden)
    let parentPath =
      cmd.parent.map { $0.collectAncestorPath().map(\.name).joined(separator: " ") } ?? ""

    return CommandDoc(
      name: cmd.name,
      displayPath: displayPath,
      anchor: anchorForDisplayPath(displayPath),
      brief: cmd.brief,
      description: cmd.description,
      usage: buildUsage(cmd: cmd, displayPath: displayPath),
      parentDisplayPath: parentPath,
      parentAnchor: parentPath.isEmpty ? "" : anchorForDisplayPath(parentPath),
      hasParent: cmd.parent != nil,
      positionals: buildPositionals(cmd: cmd),
      options: options,
      hasUserOptions: options.contains { !$0.isBuiltin },
      subcommands: buildSubcommands(cmd: cmd, includeHidden: includeHidden)
    )
  }

  private static func buildUsage(cmd: Command, displayPath: String) -> String {
    if let override = cmd.usageOverride { return override }
    var out = displayPath
    if cmd.hasAnyOptions() { out.append(" [OPTIONS]") }

    if cmd.parent == nil && !cmd.subcommands.isEmpty,
      let pos0 = cmd.positionals.first,
      pos0.variadic && !pos0.required
    {
      out.append(" [PATHS]...\n\(cmd.name) <COMMAND>")
      return out
    }

    if !cmd.subcommands.isEmpty { out.append(" <COMMAND>") }
    for pos in cmd.positionals {
      if pos.variadic {
        out.append(" <\(pos.name)>...")
      } else if pos.required {
        out.append(" <\(pos.name)>")
      } else {
        out.append(" [\(pos.name)]")
      }
    }
    return out
  }

  private static func buildPositionals(cmd: Command) -> [PositionalDoc] {
    cmd.positionals.map { pos in
      let display: String
      if pos.variadic {
        display = "<\(pos.name)>..."
      } else if pos.required {
        display = "<\(pos.name)>"
      } else {
        display = "[\(pos.name)]"
      }
      return PositionalDoc(
        name: pos.name,
        display: display,
        brief: pos.brief,
        description: pos.description,
        required: pos.required,
        variadic: pos.variadic,
        possibleValues: pos.allowedValues ?? [],
        defaultHint: pos.defaultHint
      )
    }
  }

  private static func buildOptions(cmd: Command, includeHidden: Bool) -> [FlagDoc] {
    var out: [FlagDoc] = []
    for ancestor in cmd.collectAncestorPath() {
      for flag in ancestor.flags {
        if ancestor !== cmd && !flag.persistent { continue }
        if flag.isHidden && !includeHidden { continue }
        out.append(makeFlagDoc(flag: flag, scope: ancestor === cmd ? "local" : "global"))
      }
    }

    out.append(builtinFlagDoc(signature: "-h, --help", name: "help", brief: "Print help."))
    if cmd.parent == nil && cmd.rootCommand.version != nil {
      out.append(
        builtinFlagDoc(signature: "-V, --version", name: "version", brief: "Print version."))
    }
    return out
  }

  private static func makeFlagDoc(flag: Flag, scope: String) -> FlagDoc {
    let hasKV = flag.keyValueHelp != nil && flag.valueType == .keyValueList
    let hideKVEnum = flag.valueType == .keyValueList && flag.allowedKeys != nil
    let possible = flag.allowedValues ?? []
    let hasPossible = !possible.isEmpty && !hideKVEnum

    let defaultString: String
    if let dv = flag.defaultValue {
      switch dv {
      case .bool(let v): defaultString = v ? "true" : "false"
      case .string(let v): defaultString = v
      case .int(let v): defaultString = String(v)
      case .float(let v): defaultString = HelpMetadata.formatNumber(v)
      case .enumValue(let v): defaultString = v
      case .stringList: defaultString = "set"
      }
    } else {
      defaultString = ""
    }

    return FlagDoc(
      name: flag.name,
      fullSignature: buildFlagSignature(flag),
      brief: flag.brief,
      description: flag.description,
      defaultValue: defaultString,
      hasDefault: flag.defaultValue != nil,
      scope: scope,
      possibleValues: possible,
      hasPossibleValues: hasPossible,
      isBuiltin: false,
      hasKeyValueMetadata: hasKV,
      kvKeys: hasKV ? (flag.keyValueHelp?.keys ?? []) : [],
      kvValues: hasKV ? (flag.keyValueHelp?.values ?? []) : [],
      kvOverrideNote: hasKV ? (flag.keyValueHelp?.overrideBehaviorNote ?? "") : "",
      flagExamples: buildExamples(flag.examples ?? []),
      kvExamples: buildExamples(hasKV ? (flag.keyValueHelp?.examples ?? []) : [])
    )
  }

  private static func builtinFlagDoc(signature: String, name: String, brief: String) -> FlagDoc {
    FlagDoc(
      name: name,
      fullSignature: signature,
      brief: brief,
      description: "",
      defaultValue: "",
      hasDefault: false,
      scope: "built-in",
      possibleValues: [],
      hasPossibleValues: false,
      isBuiltin: true,
      hasKeyValueMetadata: false,
      kvKeys: [],
      kvValues: [],
      kvOverrideNote: "",
      flagExamples: [],
      kvExamples: []
    )
  }

  private static func buildExamples(_ examples: [CLIExample]) -> [ExampleDoc] {
    examples.map { ex in
      let body = ex.content.isEmpty ? "[source,sh]\n----\n\(ex.command)\n----" : ex.content
      return ExampleDoc(description: ex.description, content: body)
    }
  }

  private static func buildSubcommands(cmd: Command, includeHidden: Bool) -> [SubcommandDoc] {
    var out: [SubcommandDoc] = []
    for sub in cmd.subcommands where !sub.isHidden || includeHidden {
      let path = sub.collectAncestorPath().map(\.name).joined(separator: " ")
      out.append(
        SubcommandDoc(
          name: sub.name,
          displayPath: path,
          anchor: anchorForDisplayPath(path),
          brief: sub.brief
        )
      )
    }
    if cmd.parent == nil {
      let path = "\(cmd.name) help"
      out.append(
        SubcommandDoc(
          name: "help",
          displayPath: path,
          anchor: anchorForDisplayPath(path),
          brief: "Print this message or the help of the given subcommand(s)"
        )
      )
    }
    return out
  }

  private static func buildFlagSignature(_ flag: Flag) -> String {
    let repeatSuffix =
      (flag.valueType == .stringList || flag.valueType == .keyValueList) ? "..." : ""

    if flag.negatable && flag.valueType == .bool {
      if let short = flag.short {
        return "-\(short), --[no-]\(flag.name)"
      }
      return "--[no-]\(flag.name)"
    }

    let prefix = flag.short.map { "-\($0), --\(flag.name)" } ?? "--\(flag.name)"
    if flag.valueType == .bool {
      return prefix
    }
    if flag.valueType == .keyValueList, let k = flag.keyMetavar, let v = flag.valueMetavar {
      return "\(prefix) <\(k)=\(v)>\(repeatSuffix)"
    }
    if let hint = flag.valueHint {
      if hint.hasPrefix("<") || hint.hasPrefix("[") {
        return "\(prefix) \(hint)\(repeatSuffix)"
      }
      return "\(prefix) <\(hint)>\(repeatSuffix)"
    }
    return "\(prefix) <\(typeToken(flag.valueType))>\(repeatSuffix)"
  }

  private static func typeToken(_ type: FlagType) -> String {
    switch type {
    case .string, .stringList: "STRING"
    case .keyValueList: "KEY=VALUE"
    case .enumValue: "VALUE"
    case .int: "INT"
    case .float: "FLOAT"
    case .bool: ""
    }
  }

  private static func formatGitRef(branch: String, commit: String) -> String {
    if !branch.isEmpty && !commit.isEmpty { return "\(branch) (\(commit))" }
    if !branch.isEmpty { return branch }
    if !commit.isEmpty { return commit }
    return ""
  }

  private static func anchorForDisplayPath(_ displayPath: String) -> String {
    "cmd-" + slugify(displayPath)
  }

  private static func slugify(_ text: String) -> String {
    var out = ""
    var previousDash = false
    for byte in text.utf8 {
      let isAlnum =
        (byte >= UInt8(ascii: "a") && byte <= UInt8(ascii: "z"))
        || (byte >= UInt8(ascii: "A") && byte <= UInt8(ascii: "Z"))
        || (byte >= UInt8(ascii: "0") && byte <= UInt8(ascii: "9"))
      if isAlnum {
        let lower =
          (byte >= UInt8(ascii: "A") && byte <= UInt8(ascii: "Z")) ? byte + 32 : byte
        out.append(Character(UnicodeScalar(lower)))
        previousDash = false
      } else if !previousDash {
        out.append("-")
        previousDash = true
      }
    }
    while out.hasSuffix("-") {
      out.removeLast()
    }
    return out
  }

  /// Escapes `{` and `}` so text is never interpreted as an AsciiDoc attribute reference.
  /// `<` and `>` pass through unchanged.
  private static func escapeAsciiDoc(_ text: String) -> String {
    var out = ""
    out.reserveCapacity(text.utf8.count)
    for byte in text.utf8 {
      if byte == UInt8(ascii: "{") || byte == UInt8(ascii: "}") {
        out.append("\\")
      }
      out.append(Character(UnicodeScalar(byte)))
    }
    return out
  }

  // MARK: - AsciiDoc Rendering (matches `templates/default.adoc`)

  private static func renderModel(_ model: DocumentModel) -> String {
    var out = ""

    out.append("= \(escapeAsciiDoc(model.displayName))")
    if !model.tagline.isEmpty {
      out.append(": \(escapeAsciiDoc(model.tagline))")
    }
    out.append("\n")

    if !model.authorName.isEmpty {
      out.append(escapeAsciiDoc(model.authorName))
      if !model.authorEmail.isEmpty {
        out.append(" <\(escapeAsciiDoc(model.authorEmail))>")
      }
      out.append("\n")
    }

    if !model.version.isEmpty {
      out.append("v\(escapeAsciiDoc(model.version))")
      if !model.sourceDate.isEmpty {
        out.append(", \(escapeAsciiDoc(model.sourceDate))")
      }
      if !model.gitRef.isEmpty {
        out.append(" -- \(escapeAsciiDoc(model.gitRef))")
      }
      out.append("\n")
    }

    out.append(":toc: \(escapeAsciiDoc(model.toc))\n")
    out.append(":source-highlighter: highlight.js\n")
    out.append(":doctype: book\n")
    out.append(":nofooter:\n")

    if !model.description.isEmpty {
      out.append("\n[abstract]\n--\n\(escapeAsciiDoc(model.description))\n--\n")
    }

    out.append("\n[#\(escapeAsciiDoc(model.root.anchor))]\n")
    out.append("== Synopsis\n\n")
    out.append("[source,sh]\n----\n\(model.root.usage)\n----\n")

    for example in model.appExamples {
      out.append("\n")
      if !example.description.isEmpty {
        out.append(".\(escapeAsciiDoc(example.description))\n")
      }
      out.append("====\n\(example.content)\n====\n")
    }

    if !model.root.positionals.isEmpty {
      out.append("\n== Arguments\n")
      for pos in model.root.positionals {
        renderPositionalSection(pos, headingLevel: "===", into: &out)
      }
    }

    if !model.root.options.isEmpty {
      out.append("\n== \(escapeAsciiDoc(model.rootOptionsHeading))\n")
      for flag in model.root.options {
        renderFlagSection(flag, headingLevel: "===", kvHeadingLevel: "====", into: &out)
      }
    }

    out.append("\n== Command reference\n")
    for cmd in model.subcommandReference {
      out.append("\n[#\(escapeAsciiDoc(cmd.anchor))]\n")
      out.append("=== `\(cmd.displayPath)`\n\n")
      out.append(cmd.brief.isEmpty ? "No description." : escapeAsciiDoc(cmd.brief))
      out.append("\n")

      if !cmd.description.isEmpty {
        out.append("\n\(escapeAsciiDoc(cmd.description))\n")
      }
      if cmd.hasParent {
        out.append(
          "\nParent: xref:\(escapeAsciiDoc(cmd.parentAnchor))[`\(cmd.parentDisplayPath)`]\n")
      }

      out.append("\n==== Synopsis\n\n")
      out.append("[source,sh]\n----\n\(cmd.usage)\n----\n")

      if !cmd.positionals.isEmpty {
        out.append("\n==== Arguments\n")
        for pos in cmd.positionals {
          renderPositionalSection(pos, headingLevel: "=====", into: &out)
        }
      }

      if cmd.hasUserOptions {
        out.append("\n==== Options\n")
        for flag in cmd.options where !flag.isBuiltin {
          renderFlagSection(flag, headingLevel: "=====", kvHeadingLevel: "======", into: &out)
        }
      }

      if !cmd.subcommands.isEmpty {
        out.append("\n==== Subcommands\n\n")
        for sub in cmd.subcommands {
          out.append("* xref:\(escapeAsciiDoc(sub.anchor))[`\(sub.displayPath)`]")
          if !sub.brief.isEmpty {
            out.append(" -- \(escapeAsciiDoc(sub.brief))")
          }
          out.append("\n")
        }
      }
    }

    return out
  }

  private static func renderPositionalSection(
    _ pos: PositionalDoc,
    headingLevel: String,
    into out: inout String
  ) {
    out.append("\n\(headingLevel) `\(pos.display)`\n\n")
    out.append("\(escapeAsciiDoc(pos.brief))\n")
    if !pos.description.isEmpty {
      out.append("\n\(escapeAsciiDoc(pos.description))\n")
    }
    if pos.required {
      out.append("\n*Required* when present in the synopsis.\n")
    }
    if pos.variadic {
      out.append("\n*Variadic:* accepts multiple values.\n")
    }
    if !pos.possibleValues.isEmpty {
      let joined = pos.possibleValues.map(escapeAsciiDoc).joined(separator: "`, `")
      out.append("\n*Possible values:* `\(joined)`\n")
    }
    if !pos.defaultHint.isEmpty {
      out.append("\n*Default:* \(escapeAsciiDoc(pos.defaultHint))\n")
    }
  }

  private static func renderFlagSection(
    _ flag: FlagDoc,
    headingLevel: String,
    kvHeadingLevel: String,
    into out: inout String
  ) {
    out.append("\n\(headingLevel) `\(flag.fullSignature)`\n\n")
    out.append("\(escapeAsciiDoc(flag.brief))\n")
    if !flag.description.isEmpty {
      out.append("\n\(escapeAsciiDoc(flag.description))\n")
    }

    if flag.hasKeyValueMetadata {
      out.append("\n\(kvHeadingLevel) Severity levels\n\n")
      out.append("[cols=\"1,4\"]\n|===\n| Level | Meaning\n")
      for val in flag.kvValues {
        out.append("\n| `\(escapeAsciiDoc(val.name))`\n| \(escapeAsciiDoc(val.summary))\n")
      }
      out.append("\n|===\n")

      out.append("\n\(kvHeadingLevel) Rules and defaults\n\n")
      out.append("[cols=\"2,1,5\"]\n|===\n| Rule | Default | Description\n")
      for key in flag.kvKeys {
        out.append(
          "\n| `\(escapeAsciiDoc(key.name))`\n| `\(escapeAsciiDoc(key.defaultValue))`\n| \(escapeAsciiDoc(key.summary))\n"
        )
      }
      out.append("\n|===\n")

      if !flag.kvOverrideNote.isEmpty {
        out.append("\n\(kvHeadingLevel) Override behavior\n\n")
        out.append("\(escapeAsciiDoc(flag.kvOverrideNote))\n")
      }
    }

    if flag.hasDefault {
      out.append("\n*Default:* `\(escapeAsciiDoc(flag.defaultValue))`\n")
    }
    if flag.hasPossibleValues {
      let joined = flag.possibleValues.map(escapeAsciiDoc).joined(separator: "`, `")
      out.append("\n*Possible values:* `\(joined)`\n")
    }

    out.append("\n*Scope:* `\(escapeAsciiDoc(flag.scope))`\n")

    for example in flag.flagExamples {
      out.append("\n")
      if !example.description.isEmpty {
        out.append(".\(escapeAsciiDoc(example.description))\n")
      }
      out.append("====\n\(example.content)\n====\n")
    }

    for example in flag.kvExamples {
      out.append("\n")
      if !example.description.isEmpty {
        out.append(".\(escapeAsciiDoc(example.description))\n")
      }
      out.append("====\n\(example.content)\n====\n")
    }
  }
}
