import Foundation

/// Supported shell targets for completion script generation.
public enum Shell: String, CaseIterable, Sendable, Equatable, Hashable {
  case bash
  case zsh
  case fish
  case pwsh
  case nu

  /// Human-friendly display name for the shell.
  public var prettyName: String {
    switch self {
    case .bash: "Bourne Again Shell"
    case .zsh: "Z Shell"
    case .fish: "Friendly Interactive Shell"
    case .pwsh: "PowerShell"
    case .nu: "Nushell"
    }
  }

  /// Canonical spellings shown in help, in display order.
  public static let allowedValues: [String] = [
    "bash",
    "zsh",
    "fish",
    "powershell",
    "nushell",
  ]

  /// Alternative spellings accepted alongside `allowedValues`.
  public static let allowedValueAliases: [AllowedValueAlias] = [
    AllowedValueAlias(name: "pwsh", of: "powershell"),
    AllowedValueAlias(name: "nu", of: "nushell"),
  ]

  /// Resolves a canonical spelling or alias such as `pwsh` or `nu`.
  public static func parse(_ input: String) -> Shell? {
    switch input {
    case "bash": .bash
    case "zsh": .zsh
    case "fish": .fish
    case "powershell", "pwsh": .pwsh
    case "nushell", "nu": .nu
    default: nil
    }
  }

  static var allowedValueLabels: [String] {
    [
      Shell.bash.prettyName,
      Shell.zsh.prettyName,
      Shell.fish.prettyName,
      Shell.pwsh.prettyName,
      Shell.nu.prettyName,
    ]
  }
}

/// Shell completion script generation and runtime `__complete` suggestion endpoint.
public enum Completions {
  /// A custom completion-script renderer supplied by the host application.
  public typealias CustomRenderer = (_ root: Command, _ output: inout String) throws -> Void

  /// Registry of custom completion-script renderers keyed by shell name.
  public final class CustomRenderers {
    public private(set) var entries: [String: CustomRenderer] = [:]

    public init() {}

    public func register(_ shellName: String, renderer: @escaping CustomRenderer) {
      entries[shellName] = renderer
    }

    public func renderer(for name: String) -> CustomRenderer? {
      entries[name]
    }

    public var isEmpty: Bool {
      entries.isEmpty
    }
  }

  /// Renders a completion script for a built-in `Shell` target.
  public static func render(root: Command, shell: Shell) -> String {
    var out = ""
    render(root: root, shell: shell, to: &out)
    return out
  }

  /// Renders a completion script for a built-in `Shell` target to `output`.
  public static func render(root: Command, shell: Shell, to output: inout some TextOutputStream) {
    switch shell {
    case .bash:
      output.write(renderBash(name: root.name))
    case .zsh:
      output.write(renderZsh(name: root.name))
    case .fish:
      output.write(renderFish(name: root.name))
    case .pwsh:
      output.write(renderPowerShell(name: root.name))
    case .nu:
      output.write(renderNushell(root: root, path: root.name, isRoot: true))
    }
  }

  /// Renders a completion script by shell name, preferring a matching custom renderer.
  public static func renderNamed(
    root: Command,
    shell: String,
    custom: CustomRenderers? = nil
  ) throws -> String {
    if let custom, let renderer = custom.renderer(for: shell) {
      var out = ""
      try renderer(root, &out)
      return out
    }
    guard let parsed = Shell.parse(shell) else {
      throw VivaceError.invalidEnumValue
    }
    return render(root: root, shell: parsed)
  }

  /// Registers the built-in `completion` subcommand (with alias `completions`) on `root`.
  public static func registerCompletionCommand(
    on root: Command,
    custom: CustomRenderers = CustomRenderers()
  ) throws(VivaceError) {
    if root.findSubcommand("completion") != nil || root.findSubcommand("completions") != nil {
      return
    }

    let completion = try root.addSubcommand(
      name: "completion",
      brief: "Generate shell completion scripts",
      description:
        "Prints a completion script for a shell. Without an argument it uses the shell that launched this program, found by walking up the process tree."
    )
    completion.isBuiltin = true
    completion.addAlias("completions")

    let values = mergedShellValues(custom: custom)
    let labels = mergedShellLabels(valueCount: values.count)

    try completion.addPositional(
      Positional(
        name: "shell",
        brief: "Target shell.",
        allowedValues: values,
        allowedValuesStyle: .bulletList,
        allowedValueLabels: labels,
        allowedValueAliases: Shell.allowedValueAliases,
        defaultHint: "the shell running this program"
      )
    )

    completion.setHooks(
      Hooks(run: { ctx in
        let shell: String
        if let explicit = ctx.positional(0) {
          shell = explicit
        } else {
          let extra = buildExtraShells(custom: custom)
          let detection = ShellDetect.detect(extra: extra)
          if case .shell(let detected) = detection {
            shell = detected
          } else {
            let allowed =
              ctx.command.positionals.first?.allowedValues ?? Shell.allowedValues
            let message = describeDetectionFailure(
              program: ctx.command.rootCommand.name,
              detection: detection,
              allowed: allowed
            )
            if let data = message.data(using: .utf8) {
              FileHandle.standardError.write(data)
            }
            exit(1)
          }
        }

        let script = try renderNamed(
          root: ctx.command.rootCommand,
          shell: shell,
          custom: custom
        )
        if let data = script.data(using: .utf8) {
          FileHandle.standardOutput.write(data)
        }
      })
    )
  }

  static func mergedShellValues(custom: CustomRenderers) -> [String] {
    var values = Shell.allowedValues
    for name in custom.entries.keys.sorted() where !values.contains(name) {
      values.append(name)
    }
    return values
  }

  static func mergedShellLabels(valueCount: Int) -> [String] {
    let builtin = Shell.allowedValueLabels
    return (0..<valueCount).map { index in
      index < builtin.count ? builtin[index] : "Custom shell"
    }
  }

  static func buildExtraShells(custom: CustomRenderers?) -> [ShellDetect.ExtraShell] {
    guard let custom, !custom.isEmpty else { return [] }
    return custom.entries.keys.sorted().map { ShellDetect.ExtraShell(process: $0, spelling: $0) }
  }

  static func describeDetectionFailure(
    program: String,
    detection: ShellDetect.Detection,
    allowed: [String]
  ) -> String {
    let headline: String =
      switch detection {
      case .unsupported(let name):
        "error: the shell running \(program) (\(name)) has no completion script.\n"
      default:
        "error: could not tell which shell is running \(program).\n"
      }
    return headline
      + "Name the one you want: \(program) completion <\(allowed.joined(separator: "|"))>\n"
  }

  // MARK: - Dynamic Suggestions (`__complete`)

  /// Writes dynamic completion suggestions for `args`, one per line as `value` or `value<TAB>description`.
  public static func writeDynamicSuggestions(
    root: Command,
    args: [String],
    to output: inout some TextOutputStream
  ) {
    let state = traceCompletionState(root: root, args: args)
    let prefix = args.last ?? ""

    if let pendingFlag = state.pendingValueFlag {
      suggestFlagValues(
        namePrefix: "",
        flag: pendingFlag,
        valuePrefix: prefix,
        includeDescriptions: true,
        to: &output
      )
      return
    }

    if prefix.hasPrefix("-") {
      suggestFlags(command: state.command, prefix: prefix, to: &output)
    } else {
      suggestCommands(command: state.command, prefix: prefix, to: &output)
      suggestPositionalValues(
        command: state.command,
        positionalIndex: state.positionalCount,
        prefix: prefix,
        to: &output
      )
    }
  }

  /// Returns dynamic completion suggestions for `args` as a string.
  public static func dynamicSuggestions(root: Command, args: [String]) -> String {
    var out = ""
    writeDynamicSuggestions(root: root, args: args, to: &out)
    return out
  }

  private struct CompletionState {
    let command: Command
    let pendingValueFlag: Flag?
    let positionalCount: Int
  }

  private static func traceCompletionState(root: Command, args: [String]) -> CompletionState {
    var active = root
    var index = 0
    var pendingFlag: Flag?
    var positionalCount = 0

    while index + 1 < args.count {
      let token = args[index]
      if pendingFlag != nil {
        pendingFlag = nil
        index += 1
        continue
      }
      if token == "--" {
        positionalCount += max(0, (args.count - 1) - (index + 1))
        break
      }
      if token.hasPrefix("-") {
        if let flag = resolveValueFlag(command: active, token: token),
          !token.contains("=")
        {
          if token.hasPrefix("--") || token.count == 2 {
            pendingFlag = flag
          }
        }
        index += 1
        continue
      }
      if let sub = active.findSubcommand(token) {
        active = sub
      } else {
        positionalCount += 1
      }
      index += 1
    }

    return CompletionState(
      command: active,
      pendingValueFlag: pendingFlag,
      positionalCount: positionalCount
    )
  }

  private static func resolveValueFlag(command: Command, token: String) -> Flag? {
    if token.hasPrefix("--") {
      let body = token.dropFirst(2)
      let name = body.split(separator: "=", maxSplits: 1).first.map(String.init) ?? ""
      guard let flag = command.resolveFlag(byName: name)?.flag, flag.takesValue else { return nil }
      return flag
    }
    if token.hasPrefix("-") && token.count == 2, let ch = token.last {
      guard let flag = command.resolveFlag(byShort: ch)?.flag, flag.takesValue else { return nil }
      return flag
    }
    return nil
  }

  private static func writeSuggestion(
    value: String,
    description: String,
    to output: inout some TextOutputStream
  ) {
    output.write(value)
    let lineEnd =
      description.firstIndex(where: { $0 == "\r" || $0 == "\n" }) ?? description.endIndex
    let firstLine = description[..<lineEnd].trimmingCharacters(
      in: CharacterSet(charactersIn: " \t"))
    if !firstLine.isEmpty {
      output.write("\t")
      output.write(firstLine.replacingOccurrences(of: "\t", with: " "))
    }
    output.write("\n")
  }

  private static func suggestCommands(
    command: Command,
    prefix: String,
    to output: inout some TextOutputStream
  ) {
    for sub in command.subcommands
    where !sub.isHidden && (prefix.isEmpty || sub.name.hasPrefix(prefix)) {
      writeSuggestion(value: sub.name, description: sub.brief, to: &output)
    }
    if !command.subcommands.isEmpty && (prefix.isEmpty || "help".hasPrefix(prefix)) {
      writeSuggestion(
        value: "help",
        description: "Print this message or the help of the given subcommand(s)",
        to: &output
      )
    }
  }

  private static func suggestPositionalValues(
    command: Command,
    positionalIndex: Int,
    prefix: String,
    to output: inout some TextOutputStream
  ) {
    guard !command.positionals.isEmpty else { return }
    let pos: Positional? =
      if positionalIndex < command.positionals.count {
        command.positionals[positionalIndex]
      } else if let last = command.positionals.last, last.variadic {
        last
      } else {
        nil
      }
    guard let pos, let allowed = pos.allowedValues else { return }

    for (idx, value) in allowed.enumerated() where prefix.isEmpty || value.hasPrefix(prefix) {
      let desc =
        if let labels = pos.allowedValueLabels, idx < labels.count {
          labels[idx]
        } else {
          ""
        }
      writeSuggestion(value: value, description: desc, to: &output)
    }

    for alias in pos.allowedValueAliases where prefix.isEmpty || alias.name.hasPrefix(prefix) {
      writeSuggestion(value: alias.name, description: "alias of \(alias.of)", to: &output)
    }
  }

  private static func suggestFlags(
    command: Command,
    prefix: String,
    to output: inout some TextOutputStream
  ) {
    if suggestFlagValuePrefix(command: command, prefix: prefix, to: &output) {
      return
    }

    for ancestor in command.collectAncestorPath() {
      for flag in ancestor.flags {
        if flag.isHidden { continue }
        if ancestor !== command && !flag.persistent { continue }
        let long = "--\(flag.name)"
        if long.hasPrefix(prefix) {
          writeSuggestion(value: long, description: flag.brief, to: &output)
        }
        if let short = flag.short {
          let shortForm = "-\(short)"
          if shortForm.hasPrefix(prefix) {
            writeSuggestion(value: shortForm, description: flag.brief, to: &output)
          }
        }
      }
    }

    if "--help".hasPrefix(prefix) {
      writeSuggestion(value: "--help", description: "Print help", to: &output)
    }
    if "-h".hasPrefix(prefix) {
      writeSuggestion(value: "-h", description: "Print help", to: &output)
    }
    if command.parent == nil && command.rootCommand.version != nil {
      if "--version".hasPrefix(prefix) {
        writeSuggestion(value: "--version", description: "Print version", to: &output)
      }
      if "-V".hasPrefix(prefix) {
        writeSuggestion(value: "-V", description: "Print version", to: &output)
      }
    }
  }

  private static func suggestFlagValuePrefix(
    command: Command,
    prefix: String,
    to output: inout some TextOutputStream
  ) -> Bool {
    guard prefix.hasPrefix("--") else { return false }
    let body = prefix.dropFirst(2)
    guard let eqIndex = body.firstIndex(of: "=") else { return false }

    let flagName = String(body[..<eqIndex])
    let valuePrefix = String(body[body.index(after: eqIndex)...])
    let namePrefix = "--\(flagName)="

    guard let lookup = command.resolveFlag(byName: flagName) else { return false }
    suggestFlagValues(
      namePrefix: namePrefix,
      flag: lookup.flag,
      valuePrefix: valuePrefix,
      includeDescriptions: true,
      to: &output
    )
    return true
  }

  private static func suggestFlagValues(
    namePrefix: String,
    flag: Flag,
    valuePrefix: String,
    includeDescriptions: Bool = false,
    to output: inout some TextOutputStream
  ) {
    if flag.valueType == .keyValueList {
      if let eqIndex = valuePrefix.firstIndex(of: "=") {
        let key = String(valuePrefix[..<eqIndex])
        let valPrefix = String(valuePrefix[valuePrefix.index(after: eqIndex)...])
        if let kv = flag.keyValueHelp {
          for meta in kv.values where valPrefix.isEmpty || meta.name.hasPrefix(valPrefix) {
            writeSuggestion(
              value: "\(namePrefix)\(key)=\(meta.name)",
              description: includeDescriptions ? meta.summary : "",
              to: &output
            )
          }
          return
        }
        if let vals = flag.allowedValues {
          for value in vals where valPrefix.isEmpty || value.hasPrefix(valPrefix) {
            output.write("\(namePrefix)\(key)=\(value)\n")
          }
        }
      } else {
        if let kv = flag.keyValueHelp {
          for meta in kv.keys where valuePrefix.isEmpty || meta.name.hasPrefix(valuePrefix) {
            let keyValue = "\(namePrefix)\(meta.name)="
            let desc =
              meta.defaultValue.isEmpty
              ? meta.summary
              : "\(meta.summary) [default: \(meta.defaultValue)]"
            writeSuggestion(value: keyValue, description: desc, to: &output)
          }
          return
        }
        if let keys = flag.allowedKeys {
          for key in keys where valuePrefix.isEmpty || key.hasPrefix(valuePrefix) {
            output.write("\(namePrefix)\(key)=\n")
          }
        }
      }
      return
    }

    if let vals = flag.allowedValues {
      for (idx, value) in vals.enumerated()
      where valuePrefix.isEmpty || value.hasPrefix(valuePrefix) {
        let desc =
          if includeDescriptions, let labels = flag.allowedValueLabels, idx < labels.count {
            labels[idx]
          } else {
            ""
          }
        writeSuggestion(value: "\(namePrefix)\(value)", description: desc, to: &output)
      }
    }
  }

  // MARK: - Shell Script Emitters

  private static func renderBash(name: String) -> String {
    """
    _\(name)_completion() {
      local IFS=$'\\n' line
      COMPREPLY=()
      while IFS= read -r line; do
        COMPREPLY+=("${line%%$'\\t'*}")
      done < <("${COMP_WORDS[0]}" __complete "${COMP_WORDS[@]:1}")
    }
    complete -o default -F _\(name)_completion \(name)

    """
  }

  private static func renderZsh(name: String) -> String {
    """
    #\(name) completion
    _\(name)_completion() {
      local -a reply
      local line value
      for line in "${(@f)$(\(name) __complete "${(@)words[2,-1]}")}"; do
        [[ -n $line ]] || continue
        value=${line%%$'\\t'*}
        if [[ $line == *$'\\t'* ]]; then
          reply+=("${value//:/\\\\:}:${line#*$'\\t'}")
        else
          reply+=("${value//:/\\\\:}")
        fi
      done
      _describe 'values' reply
    }
    compdef _\(name)_completion \(name)

    """
  }

  private static func renderFish(name: String) -> String {
    """
    function __\(name)_complete
      set -l tokens (commandline -opc)
      set -l current (commandline -ct)
      set -e tokens[1]
      \(name) __complete $tokens "$current"
    end
    complete -f -c \(name) -a "(__\(name)_complete)"

    """
  }

  private static func renderPowerShell(name: String) -> String {
    """
    Register-ArgumentCompleter -Native -CommandName '\(name)' -ScriptBlock {
        param($wordToComplete, $commandAst, $cursorPosition)
        $tokens = @($commandAst.CommandElements | Select-Object -Skip 1 | ForEach-Object { $_.Extent.Text })
        if ($wordToComplete -eq '') {
            # The word under the cursor is empty, so PowerShell omits it; pass it explicitly.
            # Windows PowerShell 5.1 drops empty native arguments, so send a literal "" there.
            $tokens += if ($PSNativeCommandArgumentPassing -and $PSNativeCommandArgumentPassing -ne 'Legacy') { '' } else { '""' }
        }
        & \(name) __complete @tokens | Where-Object { $_ } | ForEach-Object {
            $value, $description = $_ -split "`t", 2
            if (-not $description) { $description = $value }
            [System.Management.Automation.CompletionResult]::new($value, $value, 'ParameterValue', $description)
        }
    }

    """
  }

  private static func renderNushell(root: Command, path: String, isRoot: Bool) -> String {
    var out = ""
    if isRoot {
      let displayName = root.displayName.isEmpty ? root.name : root.displayName
      out.append(
        """
        # Generated by Vivace for \(displayName).
        #
        # Source this file from Nushell with:
        #
        #   source \(root.name).nu
        #
        # Or place it somewhere stable and source it from your Nushell config.

        module completions {


        """
      )
      renderNuCustomCompleters(root: root, into: &out)
      renderNuValueCompleters(root: root, path: path, into: &out)
    }

    let briefFirstLine = firstTrimmedLine(root.brief)
    if !briefFirstLine.isEmpty {
      out.append("  # \(briefFirstLine)\n")
    }

    if isRoot {
      out.append("  export extern \(path) [\n")
    } else {
      out.append("  export extern \"\(path)\" [\n")
    }

    for flag in root.flags {
      renderNuFlag(path: path, flag: flag, into: &out)
    }
    out.append("    --help(-h) # Print help\n")
    if root.parent == nil && root.rootCommand.version != nil {
      out.append("    --version(-V) # Print version\n")
    }

    if !root.positionals.isEmpty {
      out.append("\n")
      for pos in root.positionals {
        renderNuPositional(path: path, pos: pos, into: &out)
      }
    }

    out.append("  ]\n\n")

    for sub in root.subcommands {
      out.append(renderNushell(root: sub, path: "\(path) \(sub.name)", isRoot: false))
    }

    if isRoot {
      out.append("}\n\nexport use completions *\n")
    }

    return out
  }

  private static func renderNuCustomCompleters(root: Command, into out: inout String) {
    var collected: [NuCompleter] = []
    collectNuCompleters(cmd: root, into: &collected)
    for completer in collected {
      out.append("  def \(completer.name) [\(completer.params)] {\n")
      for line in completer.body.split(separator: "\n", omittingEmptySubsequences: false) {
        out.append("    \(line)\n")
      }
      out.append("  }\n\n")
    }
  }

  private static func collectNuCompleters(cmd: Command, into out: inout [NuCompleter]) {
    for pos in cmd.positionals {
      guard let completer = pos.completion.nu else { continue }
      if !out.contains(where: { $0.name == completer.name }) {
        out.append(completer)
      }
    }
    for sub in cmd.subcommands {
      collectNuCompleters(cmd: sub, into: &out)
    }
  }

  private static func renderNuValueCompleters(root: Command, path: String, into out: inout String) {
    for flag in root.flags where hasNuFlagValueCompleter(flag) {
      let name = nuCompleterName(path: path, valueName: flag.name)
      out.append("  def \(name) [] {\n    [\n")
      if flag.valueType == .keyValueList {
        if let kv = flag.keyValueHelp {
          for meta in kv.keys {
            out.append("      \"\(meta.name)=\"\n")
          }
        } else if let keys = flag.allowedKeys {
          for key in keys {
            out.append("      \"\(key)=\"\n")
          }
        } else if let values = flag.allowedValues {
          for value in values {
            out.append("      \"\(value)\"\n")
          }
        }
      } else if let values = flag.allowedValues {
        for value in values {
          out.append("      \"\(value)\"\n")
        }
      }
      out.append("    ]\n  }\n\n")
    }

    for pos in root.positionals {
      guard let values = pos.allowedValues, !values.isEmpty else { continue }
      let name = nuCompleterName(path: path, valueName: pos.name)
      out.append("  def \(name) [] {\n    [\n")
      for value in values {
        out.append("      \"\(value)\"\n")
      }
      for alias in pos.allowedValueAliases {
        out.append("      \"\(alias.name)\"\n")
      }
      out.append("    ]\n  }\n\n")
    }

    for sub in root.subcommands {
      renderNuValueCompleters(root: sub, path: "\(path) \(sub.name)", into: &out)
    }
  }

  private static func hasNuFlagValueCompleter(_ flag: Flag) -> Bool {
    if flag.valueType == .keyValueList {
      return flag.keyValueHelp != nil || flag.allowedKeys != nil || flag.allowedValues != nil
    }
    return !(flag.allowedValues?.isEmpty ?? true)
  }

  private static func renderNuFlag(path: String, flag: Flag, into out: inout String) {
    let completer =
      hasNuFlagValueCompleter(flag) ? "@\(nuCompleterName(path: path, valueName: flag.name))" : ""

    if let short = flag.short {
      if flag.takesValue {
        out.append("    --\(flag.name)(-\(short)): string\(completer)")
      } else {
        out.append("    --\(flag.name)(-\(short))")
      }
    } else {
      if flag.takesValue {
        out.append("    --\(flag.name): string\(completer)")
      } else {
        out.append("    --\(flag.name)")
      }
    }
    appendNuHelpComment(brief: flag.brief, description: flag.description, into: &out)
  }

  private static func renderNuPositional(path: String, pos: Positional, into out: inout String) {
    let annotation: String
    if let custom = pos.completion.nu {
      annotation = "@\(custom.name)"
    } else if let values = pos.allowedValues, !values.isEmpty {
      annotation = "@\(nuCompleterName(path: path, valueName: pos.name))"
    } else {
      annotation = ""
    }

    let nuName = pos.name.replacingOccurrences(of: "-", with: "_")
    if pos.variadic {
      out.append("    ...\(nuName): string\(annotation)")
    } else if pos.required {
      out.append("    \(nuName): string\(annotation)")
    } else {
      out.append("    \(nuName)?: string\(annotation)")
    }
    appendNuHelpComment(brief: pos.brief, description: pos.description, into: &out)
  }

  private static func appendNuHelpComment(
    brief: String, description: String, into out: inout String
  ) {
    let combined: String
    if description.isEmpty {
      combined = brief
    } else if brief.isEmpty {
      combined = description
    } else {
      combined = "\(brief) \(description)"
    }
    let merged = mergeWords(combined)
    if merged.isEmpty {
      out.append("\n")
    } else {
      out.append(" # \(merged)\n")
    }
  }

  private static func mergeWords(_ text: String) -> String {
    text.split(whereSeparator: { $0 == " " || $0 == "\t" || $0 == "\n" || $0 == "\r" })
      .joined(separator: " ")
  }

  private static func firstTrimmedLine(_ text: String) -> String {
    let lineEnd = text.firstIndex(where: { $0 == "\r" || $0 == "\n" }) ?? text.endIndex
    return text[..<lineEnd].trimmingCharacters(in: CharacterSet(charactersIn: " \t"))
  }

  private static func nuCompleterName(path: String, valueName: String) -> String {
    "complete-\(nuIdentifierPart(path))-\(nuIdentifierPart(valueName))"
  }

  private static func nuIdentifierPart(_ text: String) -> String {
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
    return out
  }
}
