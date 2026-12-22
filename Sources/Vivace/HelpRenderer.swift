import Vivid

/// Verbosity level for rendered help output.
public enum HelpMode: Sendable, Equatable {
  /// Compact output triggered by `-h`.
  case short
  /// Complete output triggered by `--help` or `help <cmd>`.
  case full
}

/// Renders terminal help for a `Command` node.
public enum HelpRenderer {
  private static let proseMaxWidth = 80
  private static let proseMinWidth = 30
  private static let rowHangingIndent = 2

  /// Renders command help sections to a string.
  public static func render(
    command: Command,
    profile: ColorProfile = Terminal.colorProfile(.stdout),
    mode: HelpMode = .full,
    terminalWidth: Int? = nil
  ) -> String {
    var out = ""
    render(to: &out, command: command, profile: profile, mode: mode, terminalWidth: terminalWidth)
    return out
  }

  /// Renders command help sections to `output`.
  public static func render(
    to output: inout some TextOutputStream,
    command: Command,
    profile: ColorProfile,
    mode: HelpMode,
    terminalWidth: Int? = nil
  ) {
    let displayPath = command.collectAncestorPath().map(\.name).joined(separator: " ")
    let width = terminalWidth ?? Terminal.terminalWidth(.stdout)
    var started = false

    if !command.brief.isEmpty {
      printWrappedProse(
        to: &output,
        profile: profile,
        text: command.brief,
        leftMargin: 0,
        terminalWidth: width
      )
      started = true
    }

    if mode == .full, let examples = command.examples, !examples.isEmpty {
      if started { output.write("\n") }
      started = true
      Style().bold().render("Examples:", to: &output, profile: profile)
      output.write("\n")
      for example in examples {
        if !example.description.isEmpty {
          printWrappedProse(
            to: &output,
            profile: profile,
            text: example.description,
            leftMargin: 2,
            terminalWidth: width
          )
        }
        output.write("    \(example.command)\n")
      }
    }

    if mode == .full && !command.description.isEmpty {
      if started { output.write("\n") }
      started = true
      printWrappedProse(
        to: &output,
        profile: profile,
        text: command.description,
        leftMargin: 0,
        terminalWidth: width
      )
    }

    if !command.aliases.isEmpty {
      if started { output.write("\n") }
      started = true
      Style().bold().render("Aliases:", to: &output, profile: profile)
      output.write("\n")
      for alias in command.aliases {
        output.write("  ")
        Style().fg(.cyan).italic().render(alias, to: &output, profile: profile)
        output.write("\n")
      }
    }

    renderUsage(
      to: &output,
      command: command,
      profile: profile,
      displayPath: displayPath,
      leadingBlank: started
    )

    if !command.positionals.isEmpty {
      output.write("\n")
      Style().bold().render("Arguments:", to: &output, profile: profile)
      output.write("\n")
      renderArguments(
        to: &output, command: command, profile: profile, terminalWidth: width, mode: mode)
    }

    output.write("\n")
    Style().bold().render("Options:", to: &output, profile: profile)
    output.write("\n")
    renderFlags(to: &output, command: command, profile: profile, terminalWidth: width, mode: mode)

    if !command.subcommands.isEmpty {
      renderSubcommands(to: &output, command: command, profile: profile, terminalWidth: width)
      if mode == .full {
        output.write("\n")
        Style().dim().render(
          "See '\(displayPath) help <subcommand>' for detailed help.",
          to: &output,
          profile: profile
        )
        output.write("\n")
      }
    }
  }

  private static func renderUsage(
    to output: inout some TextOutputStream,
    command: Command,
    profile: ColorProfile,
    displayPath: String,
    leadingBlank: Bool
  ) {
    if leadingBlank { output.write("\n") }
    Style().bold().render("Usage:", to: &output, profile: profile)

    if let override = command.usageOverride {
      var first = true
      for line in override.split(separator: "\n", omittingEmptySubsequences: false) {
        if first {
          output.write(" \(line)")
          first = false
        } else {
          output.write("\n\(line)")
        }
      }
      output.write("\n")
      return
    }

    output.write(" \(displayPath)")
    if command.hasAnyOptions() {
      output.write(" [OPTIONS]")
    }

    if command.parent == nil && !command.subcommands.isEmpty,
      let firstPos = command.positionals.first,
      firstPos.variadic && !firstPos.required
    {
      output.write(" [PATHS]\(HelpMetadata.variadicMetavarSuffix)\n\(displayPath) <COMMAND>\n")
      return
    }

    if !command.subcommands.isEmpty {
      output.write(" <COMMAND>")
    }

    for pos in command.positionals {
      if pos.variadic {
        output.write(" <\(pos.name)>\(HelpMetadata.variadicMetavarSuffix)")
      } else if pos.required {
        output.write(" <\(pos.name)>")
      } else {
        output.write(" [\(pos.name)]")
      }
    }

    output.write("\n")
  }

  private static func renderArguments(
    to output: inout some TextOutputStream,
    command: Command,
    profile: ColorProfile,
    terminalWidth: Int,
    mode: HelpMode
  ) {
    let suffixLen = HelpMetadata.variadicMetavarSuffix.utf8.count
    let specWidth = command.positionals.reduce(0) { acc, arg in
      max(acc, arg.name.utf8.count + 2 + (arg.variadic ? suffixLen : 0))
    }

    for arg in command.positionals {
      var spec = (arg.required || arg.variadic) ? "<\(arg.name)>" : "[\(arg.name)]"
      if arg.variadic { spec.append(HelpMetadata.variadicMetavarSuffix) }

      printAlignedCommandRow(
        to: &output,
        profile: profile,
        indent: "  ",
        name: spec,
        desc: arg.brief,
        nameWidth: specWidth,
        terminalWidth: terminalWidth
      )

      let continuationPad = 2 + specWidth + 2
      if mode == .full {
        HelpMetadata.renderPositionalMetadata(
          to: &output,
          profile: profile,
          arg: arg,
          continuationPad: continuationPad
        )
      } else {
        HelpMetadata.renderPositionalValuesBrief(
          to: &output,
          profile: profile,
          arg: arg,
          continuationPad: continuationPad
        )
      }

      if mode == .full && !arg.description.isEmpty {
        printWrappedProse(
          to: &output,
          profile: profile,
          text: arg.description,
          leftMargin: continuationPad,
          terminalWidth: terminalWidth
        )
      }
    }
  }

  private static func renderSubcommands(
    to output: inout some TextOutputStream,
    command: Command,
    profile: ColorProfile,
    terminalWidth: Int
  ) {
    let visibleSubcommands = command.subcommands.filter { !$0.isHidden }
    var cmdWidth = "help".utf8.count
    for sub in visibleSubcommands {
      cmdWidth = max(cmdWidth, sub.name.utf8.count)
    }

    let hasApplicationCommands = visibleSubcommands.contains { !$0.isBuiltin }
    if hasApplicationCommands {
      output.write("\n")
      Style().bold().render("Commands:", to: &output, profile: profile)
      output.write("\n")
    }

    var renderedGroupSection = false
    for group in command.groups {
      let groupCommands = visibleSubcommands.filter { !$0.isBuiltin && $0.groupId == group.id }
      guard !groupCommands.isEmpty else { continue }
      renderedGroupSection = true

      output.write("  ")
      Style().bold().render(group.title, to: &output, profile: profile)
      output.write(":\n")
      for sub in groupCommands {
        printAlignedCommandRow(
          to: &output,
          profile: profile,
          indent: "    ",
          name: sub.name,
          desc: subcommandDescription(sub, profile: profile),
          nameWidth: cmdWidth,
          terminalWidth: terminalWidth
        )
      }
    }

    let defaultIndent = renderedGroupSection ? "    " : "  "
    for sub in visibleSubcommands where !sub.isBuiltin && sub.groupId == nil {
      printAlignedCommandRow(
        to: &output,
        profile: profile,
        indent: defaultIndent,
        name: sub.name,
        desc: subcommandDescription(sub, profile: profile),
        nameWidth: cmdWidth,
        terminalWidth: terminalWidth
      )
    }

    output.write("\n")
    Style().bold().render("Built-in commands:", to: &output, profile: profile)
    output.write("\n")
    for sub in visibleSubcommands where sub.isBuiltin {
      printAlignedCommandRow(
        to: &output,
        profile: profile,
        indent: "  ",
        name: sub.name,
        desc: subcommandDescription(sub, profile: profile),
        nameWidth: cmdWidth,
        terminalWidth: terminalWidth
      )
    }

    printAlignedCommandRow(
      to: &output,
      profile: profile,
      indent: "  ",
      name: "help",
      desc: "Print this message or the help of the given subcommand(s)",
      nameWidth: cmdWidth,
      terminalWidth: terminalWidth
    )
  }

  private static func renderFlags(
    to output: inout some TextOutputStream,
    command: Command,
    profile: ColorProfile,
    terminalWidth: Int,
    mode: HelpMode
  ) {
    let ancestors = Array(command.collectAncestorPath().dropLast())
    let localFlags = command.flags.filter { !$0.isHidden }
    var specWidth = 0

    for flag in localFlags {
      specWidth = max(specWidth, optionSpec(for: flag).utf8.count)
    }
    for ancestor in ancestors {
      for flag in ancestor.flags where flag.persistent && !flag.isHidden {
        specWidth = max(specWidth, optionSpec(for: flag).utf8.count)
      }
    }

    specWidth = max(specWidth, "-h, --help".utf8.count)
    let showVersion = command.parent == nil && command.rootCommand.version != nil
    if showVersion {
      specWidth = max(specWidth, "-V, --version".utf8.count)
    }

    for flag in localFlags {
      renderOneFlag(
        to: &output,
        command: command,
        flag: flag,
        isGlobal: false,
        profile: profile,
        specWidth: specWidth,
        terminalWidth: terminalWidth,
        mode: mode
      )
    }
    for ancestor in ancestors {
      for flag in ancestor.flags where flag.persistent && !flag.isHidden {
        renderOneFlag(
          to: &output,
          command: command,
          flag: flag,
          isGlobal: true,
          profile: profile,
          specWidth: specWidth,
          terminalWidth: terminalWidth,
          mode: mode
        )
      }
    }

    printAlignedOptionRow(
      to: &output,
      profile: profile,
      spec: "-h, --help",
      desc: "Print help",
      specWidth: specWidth,
      terminalWidth: terminalWidth
    )
    if showVersion {
      printAlignedOptionRow(
        to: &output,
        profile: profile,
        spec: "-V, --version",
        desc: "Print version",
        specWidth: specWidth,
        terminalWidth: terminalWidth
      )
    }
  }

  private static func renderOneFlag(
    to output: inout some TextOutputStream,
    command: Command,
    flag: Flag,
    isGlobal: Bool,
    profile: ColorProfile,
    specWidth: Int,
    terminalWidth: Int,
    mode: HelpMode
  ) {
    let spec = optionSpec(for: flag)
    printAlignedOptionRow(
      to: &output,
      profile: profile,
      spec: spec,
      desc: flag.brief,
      specWidth: specWidth,
      terminalWidth: terminalWidth
    )

    guard mode == .full else { return }

    let continuationPad = 2 + specWidth + 2
    HelpMetadata.renderFlagMetadata(
      to: &output,
      profile: profile,
      flag: flag,
      isGlobal: isGlobal,
      continuationPad: continuationPad,
      envName: command.envName(for: flag)
    )

    let indent = 4 + specWidth + 2
    if !flag.description.isEmpty {
      printWrappedProse(
        to: &output,
        profile: profile,
        text: flag.description,
        leftMargin: indent,
        terminalWidth: terminalWidth
      )
    }

    if let examples = flag.examples, !examples.isEmpty {
      renderFlagExamples(
        to: &output, profile: profile, examples: examples, indent: indent,
        terminalWidth: terminalWidth)
    }

    if let kv = flag.keyValueHelp {
      if !kv.examples.isEmpty {
        renderFlagExamples(
          to: &output, profile: profile, examples: kv.examples, indent: indent,
          terminalWidth: terminalWidth)
      }
      if !kv.overrideBehaviorNote.isEmpty {
        printWrappedProse(
          to: &output,
          profile: profile,
          text: kv.overrideBehaviorNote,
          leftMargin: indent,
          terminalWidth: terminalWidth
        )
      }
    }
  }

  private static func renderFlagExamples(
    to output: inout some TextOutputStream,
    profile: ColorProfile,
    examples: [CLIExample],
    indent: Int,
    terminalWidth: Int
  ) {
    HelpMetadata.writeSpaces(indent, to: &output)
    Style().bold().render("Examples:", to: &output, profile: profile)
    output.write("\n")

    for example in examples {
      if !example.description.isEmpty {
        printWrappedProse(
          to: &output,
          profile: profile,
          text: example.description,
          leftMargin: indent + 2,
          terminalWidth: terminalWidth
        )
      }
      HelpMetadata.writeSpaces(indent + 2, to: &output)
      output.write("\(example.command)\n")
    }
  }

  private static func optionSpec(for flag: Flag) -> String {
    var spec = ""
    if let short = flag.short {
      spec.append("-\(short), ")
    }
    if flag.negatable && flag.valueType == .bool {
      spec.append("--[no-]\(flag.name)")
      return spec
    }
    spec.append("--\(flag.name)")

    let typeLabel: String
    if flag.valueType == .keyValueList, let k = flag.keyMetavar, let v = flag.valueMetavar {
      typeLabel = "\(k)=\(v)"
    } else if let hint = flag.valueHint {
      typeLabel = hint
    } else {
      typeLabel = typeName(flag.valueType)
    }
    if !typeLabel.isEmpty {
      spec.append(" <\(typeLabel)>")
    }
    return spec
  }

  private static func subcommandDescription(_ sub: Command, profile: ColorProfile) -> String {
    guard !sub.aliases.isEmpty else { return sub.brief }
    let prefix = sub.aliases.count == 1 ? "(alias: " : "(aliases: "
    let note = prefix + sub.aliases.joined(separator: ", ") + ")"
    let styled = Style().dim().italic().render(note, profile: profile)
    return sub.brief.isEmpty ? styled : "\(sub.brief) \(styled)"
  }

  private static func printAlignedOptionRow(
    to output: inout some TextOutputStream,
    profile: ColorProfile,
    spec: String,
    desc: String,
    specWidth: Int,
    terminalWidth: Int
  ) {
    output.write("  ")
    Style().fg(.green).render(spec, to: &output, profile: profile)
    if specWidth > spec.utf8.count {
      HelpMetadata.writeSpaces(specWidth - spec.utf8.count, to: &output)
    }
    let continuationPad = 2 + specWidth + 2
    printMultilineDescription(
      to: &output,
      profile: profile,
      desc: desc,
      continuationPad: continuationPad,
      terminalWidth: terminalWidth
    )
  }

  private static func printAlignedCommandRow(
    to output: inout some TextOutputStream,
    profile: ColorProfile,
    indent: String,
    name: String,
    desc: String,
    nameWidth: Int,
    terminalWidth: Int
  ) {
    output.write(indent)
    Style().fg(.cyan).render(name, to: &output, profile: profile)
    if nameWidth > name.utf8.count {
      HelpMetadata.writeSpaces(nameWidth - name.utf8.count, to: &output)
    }
    let continuationPad = indent.utf8.count + nameWidth + 2
    printMultilineDescription(
      to: &output,
      profile: profile,
      desc: desc,
      continuationPad: continuationPad,
      terminalWidth: terminalWidth
    )
  }

  private static func printMultilineDescription(
    to output: inout some TextOutputStream,
    profile: ColorProfile,
    desc: String,
    continuationPad: Int,
    terminalWidth: Int
  ) {
    if desc.isEmpty {
      output.write("\n")
      return
    }

    let maxDescWidth =
      terminalWidth > continuationPad + 4 ? terminalWidth - continuationPad - 2 : 20
    let styled = InlineMarkup.render(desc, profile: profile)

    var isFirstSourceLine = true
    for source in styled.split(separator: "\n", omittingEmptySubsequences: false) {
      let lineWidth = isFirstSourceLine ? maxDescWidth : max(0, maxDescWidth - rowHangingIndent)
      let options = WrapOptions(indent: isFirstSourceLine ? rowHangingIndent : 0)
      let wrapped = wrapForTerminal(
        String(source), width: lineWidth, options: options, profile: profile)

      for (index, line) in wrapped.split(separator: "\n", omittingEmptySubsequences: false)
        .enumerated()
      {
        if isFirstSourceLine && index == 0 {
          output.write("  \(line)\n")
        } else if line.isEmpty {
          output.write("\n")
        } else {
          HelpMetadata.writeSpaces(continuationPad, to: &output)
          if !isFirstSourceLine {
            HelpMetadata.writeSpaces(rowHangingIndent, to: &output)
          }
          output.write("\(line)\n")
        }
      }
      isFirstSourceLine = false
    }
  }

  private static func printWrappedProse(
    to output: inout some TextOutputStream,
    profile: ColorProfile,
    text: String,
    leftMargin: Int,
    terminalWidth: Int
  ) {
    guard !text.isEmpty else { return }

    let measure = min(max(terminalWidth, proseMinWidth), proseMaxWidth)
    let width = max(max(0, measure - leftMargin), max(0, proseMinWidth - leftMargin), 10)
    let styled = InlineMarkup.render(text, profile: profile)
    let wrapped = wrapForTerminal(styled, width: width, options: .prose, profile: profile)

    for line in wrapped.split(separator: "\n", omittingEmptySubsequences: false) {
      if !line.isEmpty {
        HelpMetadata.writeSpaces(leftMargin, to: &output)
      }
      output.write("\(line)\n")
    }
  }

  private static func wrapForTerminal(
    _ text: String,
    width: Int,
    options: WrapOptions,
    profile: ColorProfile
  ) -> String {
    if profile == .none {
      return (try? wrap(text, width: width, options: options)) ?? text
    }
    return (try? wrapANSI(text, width: width, options: options)) ?? text
  }

  private static func typeName(_ type: FlagType) -> String {
    switch type {
    case .bool: ""
    case .string, .stringList: "STRING"
    case .int: "INT"
    case .float: "FLOAT"
    case .keyValueList: "KEY=VALUE"
    case .enumValue: "VALUE"
    }
  }
}
