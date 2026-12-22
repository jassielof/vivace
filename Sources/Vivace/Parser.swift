/// User-facing diagnostic produced for a parse failure.
public struct Diagnostic: Sendable, Equatable {
  public let message: String
  public let hint: String?

  public init(message: String, hint: String? = nil) {
    self.message = message
    self.hint = hint
  }
}

/// Primary parser for Vivace command trees.
public enum Parser {
  private struct KeyValueNote {
    let flagName: String
    let raw: String
  }

  private struct InvalidValueNote {
    enum Kind {
      case flag
      case positional
    }
    let kind: Kind
    let name: String
    let value: String
    let allowed: [String]
  }

  private struct DispatchResult {
    let command: Command
    let remaining: [String]
    let helpFor: Command?
  }

  /// Parses `argv` against `root` and returns the resulting `ParseContext`.
  public static func parse(
    root: Command,
    argv: [String],
    environment: [String: String]? = nil
  ) throws(VivaceError) -> ParseContext {
    let (context, _, _) = try parseInternal(root: root, argv: argv, environment: environment)
    return context
  }

  private static func parseInternal(
    root: Command,
    argv: [String],
    environment: [String: String]?
  ) throws(VivaceError) -> (ParseContext, KeyValueNote?, InvalidValueNote?) {
    if !root.isFrozen {
      try root.bindAliases()
    }

    let dispatch = try walkCommandPath(root: root, argv: argv)
    if let helpCmd = dispatch.helpFor {
      let ctx = ParseContext(command: helpCmd)
      ctx.helpRequested = true
      return (ctx, nil, nil)
    }

    let ctx = ParseContext(command: dispatch.command)
    applyDefaults(to: ctx, command: dispatch.command)

    if dispatch.remaining.isEmpty && dispatch.command.helpOnEmptyArgs {
      ctx.helpRequested = true
      return (ctx, nil, nil)
    }

    var tokenizer = Tokenizer(dispatch.remaining)
    var lastKVNote: KeyValueNote?
    var lastInvalidNote: InvalidValueNote?

    while let token = tokenizer.next() {
      switch token.kind {
      case .terminator:
        break
      case .positional:
        ctx.positionals.append(token.raw)
        if tokenizer.afterTerminator {
          ctx.rawPositionalsAfterTerminator.append(token.raw)
        }
      case .longFlag:
        try parseLongFlag(
          ctx: ctx,
          command: dispatch.command,
          raw: token.raw,
          tokenizer: &tokenizer,
          kvNote: &lastKVNote,
          invalidNote: &lastInvalidNote
        )
      case .shortFlag:
        try parseShortBundle(
          ctx: ctx,
          command: dispatch.command,
          raw: token.raw,
          tokenizer: &tokenizer,
          kvNote: &lastKVNote,
          invalidNote: &lastInvalidNote
        )
      }
    }

    if ctx.helpRequested || ctx.shortHelpRequested || ctx.versionRequested {
      return (ctx, lastKVNote, lastInvalidNote)
    }

    if let environment {
      try applyEnvironment(
        ctx: ctx,
        command: dispatch.command,
        environment: environment,
        kvNote: &lastKVNote,
        invalidNote: &lastInvalidNote
      )
    }

    try validatePositionals(ctx: ctx, invalidNote: &lastInvalidNote)
    try validateRequiredFlags(ctx: ctx)
    try validateExclusiveFlags(ctx: ctx)

    return (ctx, lastKVNote, lastInvalidNote)
  }

  private static func walkCommandPath(root: Command, argv: [String]) throws(VivaceError)
    -> DispatchResult
  {
    var current = root
    var index = 0
    var leadingFlagTokens: [String] = []

    while index < argv.count {
      let token = argv[index]

      if token == "--" {
        break
      }

      if token == "help" && leadingFlagTokens.isEmpty {
        var target = current
        var j = index + 1
        while j < argv.count {
          guard let next = target.findSubcommand(argv[j]) else { break }
          target = next
          j += 1
        }
        return DispatchResult(command: target, remaining: [], helpFor: target)
      }

      if token.hasPrefix("--") {
        if let consumed = consumeLeadingPersistentLongFlag(
          command: current,
          argv: argv,
          index: index
        ) {
          leadingFlagTokens.append(contentsOf: argv[index..<(index + consumed)])
          index += consumed
          continue
        }
        break
      }

      if token.hasPrefix("-") && token.count >= 2 {
        if let consumed = consumeLeadingPersistentShortFlag(
          command: current,
          argv: argv,
          index: index
        ) {
          leadingFlagTokens.append(contentsOf: argv[index..<(index + consumed)])
          index += consumed
          continue
        }
        break
      }

      if let next = current.findSubcommand(token) {
        current = next
        index += 1
        continue
      }

      if !current.subcommands.isEmpty && current.positionals.isEmpty {
        throw .unknownCommand
      }

      break
    }

    return DispatchResult(
      command: current,
      remaining: leadingFlagTokens + Array(argv[index...]),
      helpFor: nil
    )
  }

  private static func consumeLeadingPersistentLongFlag(
    command: Command,
    argv: [String],
    index: Int
  ) -> Int? {
    let body = String(argv[index].dropFirst(2))
    if body == "help" || body == "version" {
      return nil
    }

    if body.hasPrefix("no-") {
      let negName = String(body.dropFirst(3))
      if let lookup = command.resolveFlag(byName: negName),
        lookup.flag.persistent && lookup.flag.negatable && lookup.flag.valueType == .bool
      {
        return 1
      }
    }

    let name: String
    let hasInlineValue: Bool
    if let eqIndex = body.firstIndex(of: "=") {
      name = String(body[..<eqIndex])
      hasInlineValue = true
    } else {
      name = body
      hasInlineValue = false
    }

    guard let lookup = command.resolveFlag(byName: name), lookup.flag.persistent else {
      return nil
    }

    if !lookup.flag.takesValue || hasInlineValue {
      return 1
    }

    return index + 1 < argv.count ? 2 : nil
  }

  private static func consumeLeadingPersistentShortFlag(
    command: Command,
    argv: [String],
    index: Int
  ) -> Int? {
    let body = String(argv[index].dropFirst(1))
    let flagsPart: Substring
    let hasInlineEquals: Bool
    if let eqIndex = body.firstIndex(of: "=") {
      flagsPart = body[..<eqIndex]
      hasInlineEquals = true
    } else {
      flagsPart = body[...]
      hasInlineEquals = false
    }
    guard !flagsPart.isEmpty else { return nil }

    var idx = flagsPart.startIndex
    while idx < flagsPart.endIndex {
      let ch = flagsPart[idx]
      if ch == "h" || ch == "V" {
        return nil
      }
      guard let lookup = command.resolveFlag(byShort: ch), lookup.flag.persistent else {
        return nil
      }
      let nextIdx = flagsPart.index(after: idx)
      if lookup.flag.takesValue {
        if hasInlineEquals || nextIdx < flagsPart.endIndex {
          return 1
        }
        return index + 1 < argv.count ? 2 : nil
      }
      idx = nextIdx
    }
    return 1
  }

  private static func parseLongFlag(
    ctx: ParseContext,
    command: Command,
    raw: String,
    tokenizer: inout Tokenizer,
    kvNote: inout KeyValueNote?,
    invalidNote: inout InvalidValueNote?
  ) throws(VivaceError) {
    let body = String(raw.dropFirst(2))
    if body == "help" {
      ctx.helpRequested = true
      return
    }

    if body == "version" {
      guard commandAllowsVersion(command) else { throw .unknownFlag }
      ctx.versionRequested = true
      return
    }

    if body.hasPrefix("no-") {
      let negName = String(body.dropFirst(3))
      if let lookup = command.resolveFlag(byName: negName),
        lookup.flag.negatable && lookup.flag.valueType == .bool
      {
        setFlagValue(ctx: ctx, flag: lookup.flag, value: .bool(false))
        return
      }
    }

    let name: String
    let attachedValue: String?
    if let eqIndex = body.firstIndex(of: "=") {
      name = String(body[..<eqIndex])
      attachedValue = String(body[body.index(after: eqIndex)...])
    } else {
      name = body
      attachedValue = nil
    }

    guard let lookup = command.resolveFlag(byName: name) else {
      throw .unknownFlag
    }
    try parseFlagValue(
      ctx: ctx,
      flag: lookup.flag,
      attachedValue: attachedValue,
      tokenizer: &tokenizer,
      kvNote: &kvNote,
      invalidNote: &invalidNote
    )
  }

  private static func parseShortBundle(
    ctx: ParseContext,
    command: Command,
    raw: String,
    tokenizer: inout Tokenizer,
    kvNote: inout KeyValueNote?,
    invalidNote: inout InvalidValueNote?
  ) throws(VivaceError) {
    let body = String(raw.dropFirst(1))
    if let first = body.first, first.isASCII && first.isNumber,
      command.resolveFlag(byShort: first) == nil,
      Double(raw) != nil,
      !command.positionals.isEmpty || (command.maxPositionals ?? 0) > 0
    {
      ctx.positionals.append(raw)
      return
    }
    let flagsPart: Substring
    let attachedAll: String?
    if let eqIndex = body.firstIndex(of: "=") {
      flagsPart = body[..<eqIndex]
      attachedAll = String(body[body.index(after: eqIndex)...])
    } else {
      flagsPart = body[...]
      attachedAll = nil
    }

    var consumedAttachedValue = false
    var idx = flagsPart.startIndex

    while idx < flagsPart.endIndex {
      let ch = flagsPart[idx]
      let nextIdx = flagsPart.index(after: idx)

      if ch == "h" {
        ctx.shortHelpRequested = true
        idx = nextIdx
        continue
      }
      if ch == "V" {
        guard commandAllowsVersion(command) else { throw .unknownFlag }
        ctx.versionRequested = true
        idx = nextIdx
        continue
      }

      guard let lookup = command.resolveFlag(byShort: ch) else {
        throw .unknownFlag
      }
      let flag = lookup.flag
      if !flag.takesValue {
        setFlagValue(ctx: ctx, flag: flag, value: .bool(true))
        idx = nextIdx
        continue
      }

      let tail = nextIdx < flagsPart.endIndex ? String(flagsPart[nextIdx...]) : nil
      let candidate = attachedAll ?? tail
      consumedAttachedValue = attachedAll != nil || tail != nil
      try parseFlagValue(
        ctx: ctx,
        flag: flag,
        attachedValue: candidate,
        tokenizer: &tokenizer,
        kvNote: &kvNote,
        invalidNote: &invalidNote
      )
      return
    }

    if attachedAll != nil && !consumedAttachedValue {
      throw .unexpectedValueForBool
    }
  }

  private static func parseFlagValue(
    ctx: ParseContext,
    flag: Flag,
    attachedValue: String?,
    tokenizer: inout Tokenizer,
    kvNote: inout KeyValueNote?,
    invalidNote: inout InvalidValueNote?
  ) throws(VivaceError) {
    ctx.providedFlags.insert(flag.name)

    switch flag.valueType {
    case .bool:
      if attachedValue != nil { throw .unexpectedValueForBool }
      setFlagValue(ctx: ctx, flag: flag, value: .bool(true))

    case .string:
      guard let value = attachedValue ?? nextValueToken(&tokenizer) else {
        throw .missingFlagValue
      }
      try validateEnum(flag: flag, value: value, invalidNote: &invalidNote)
      setFlagValue(ctx: ctx, flag: flag, value: .string(value))

    case .enumValue:
      guard let value = attachedValue ?? nextValueToken(&tokenizer) else {
        throw .missingFlagValue
      }
      guard let allowed = flag.allowedValues else {
        throw .invalidEnumValue
      }
      if allowed.contains(value) {
        setFlagValue(ctx: ctx, flag: flag, value: .enumValue(value))
        return
      }
      invalidNote = InvalidValueNote(kind: .flag, name: flag.name, value: value, allowed: allowed)
      throw .invalidEnumValue

    case .int:
      guard let raw = attachedValue ?? nextValueToken(&tokenizer) else {
        throw .missingFlagValue
      }
      guard let parsed = Int64(raw) else {
        throw .invalidInt
      }
      setFlagValue(ctx: ctx, flag: flag, value: .int(parsed))

    case .float:
      guard let raw = attachedValue ?? nextValueToken(&tokenizer) else {
        throw .missingFlagValue
      }
      guard let parsed = Double(raw) else {
        throw .invalidFloat
      }
      setFlagValue(ctx: ctx, flag: flag, value: .float(parsed))

    case .stringList:
      guard let value = attachedValue ?? nextValueToken(&tokenizer) else {
        throw .missingFlagValue
      }
      try validateEnum(flag: flag, value: value, invalidNote: &invalidNote)
      if case .stringList(var existing) = ctx.flags[flag.name] {
        existing.append(value)
        ctx.flags[flag.name] = .stringList(existing)
      } else {
        ctx.flags[flag.name] = .stringList([value])
      }

    case .keyValueList:
      guard let raw = attachedValue ?? nextValueToken(&tokenizer) else {
        throw .missingFlagValue
      }
      kvNote = KeyValueNote(flagName: flag.name, raw: raw)
      guard let eqIndex = raw.firstIndex(of: "=") else {
        throw .keyValueMissingEquals
      }
      let key = String(raw[..<eqIndex])
      let value = String(raw[raw.index(after: eqIndex)...])
      if key.isEmpty { throw .keyValueEmptyKey }
      if value.isEmpty { throw .keyValueEmptyValue }

      if let allowedKeys = flag.allowedKeys, !allowedKeys.contains(key) {
        throw .invalidAllowedKey
      }
      if let allowedValues = flag.allowedValues, !allowedValues.contains(value) {
        throw .invalidAllowedValue
      }

      let pair = KeyValuePair(key: key, value: value)
      if case .keyValueList(var existing) = ctx.flags[flag.name] {
        existing.append(pair)
        ctx.flags[flag.name] = .keyValueList(existing)
      } else {
        ctx.flags[flag.name] = .keyValueList([pair])
      }
    }
  }

  private static func nextValueToken(_ tokenizer: inout Tokenizer) -> String? {
    guard tokenizer.cursor < tokenizer.argv.count else { return nil }
    let value = tokenizer.argv[tokenizer.cursor]
    tokenizer.cursor += 1
    return value
  }

  private static func setFlagValue(ctx: ParseContext, flag: Flag, value: FlagValue) {
    ctx.providedFlags.insert(flag.name)
    ctx.flags[flag.name] = value
  }

  private static func validateEnum(
    flag: Flag,
    value: String,
    invalidNote: inout InvalidValueNote?
  ) throws(VivaceError) {
    guard let allowed = flag.allowedValues else { return }
    if allowed.contains(value) { return }
    invalidNote = InvalidValueNote(kind: .flag, name: flag.name, value: value, allowed: allowed)
    throw .invalidEnumValue
  }

  private static func commandAllowsVersion(_ command: Command) -> Bool {
    command.parent == nil && command.rootCommand.version != nil
  }

  private static func applyDefaults(to ctx: ParseContext, command: Command) {
    for cmd in command.collectAncestorPath() {
      for flag in cmd.flags {
        if cmd !== command && !flag.persistent { continue }
        if ctx.flags[flag.name] != nil { continue }
        if let defaultValue = flag.defaultValue {
          switch defaultValue {
          case .bool(let v): ctx.flags[flag.name] = .bool(v)
          case .string(let v): ctx.flags[flag.name] = .string(v)
          case .int(let v): ctx.flags[flag.name] = .int(v)
          case .float(let v): ctx.flags[flag.name] = .float(v)
          case .enumValue(let v): ctx.flags[flag.name] = .enumValue(v)
          case .stringList(let items): ctx.flags[flag.name] = .stringList(items)
          }
        } else if flag.valueType == .bool {
          ctx.flags[flag.name] = .bool(false)
        }
      }
    }
  }

  private static func applyEnvironment(
    ctx: ParseContext,
    command: Command,
    environment: [String: String],
    kvNote: inout KeyValueNote?,
    invalidNote: inout InvalidValueNote?
  ) throws(VivaceError) {
    for cmd in command.collectAncestorPath() {
      for flag in cmd.flags {
        if cmd !== command && !flag.persistent { continue }
        if ctx.providedFlags.contains(flag.name) { continue }
        guard let envName = cmd.envName(for: flag),
          let raw = environment[envName],
          !raw.isEmpty
        else {
          continue
        }
        try setFromEnvironment(
          ctx: ctx,
          flag: flag,
          raw: raw,
          kvNote: &kvNote,
          invalidNote: &invalidNote
        )
        ctx.providedFlags.remove(flag.name)
      }
    }
  }

  private static func setFromEnvironment(
    ctx: ParseContext,
    flag: Flag,
    raw: String,
    kvNote: inout KeyValueNote?,
    invalidNote: inout InvalidValueNote?
  ) throws(VivaceError) {
    var emptyTokenizer = Tokenizer([])

    switch flag.valueType {
    case .bool:
      guard let parsed = parseBoolText(raw) else { throw .invalidBool }
      setFlagValue(ctx: ctx, flag: flag, value: .bool(parsed))
    case .stringList, .keyValueList:
      ctx.flags.removeValue(forKey: flag.name)
      for item in raw.split(separator: ",", omittingEmptySubsequences: false) where !item.isEmpty {
        try parseFlagValue(
          ctx: ctx,
          flag: flag,
          attachedValue: String(item),
          tokenizer: &emptyTokenizer,
          kvNote: &kvNote,
          invalidNote: &invalidNote
        )
      }
    default:
      try parseFlagValue(
        ctx: ctx,
        flag: flag,
        attachedValue: raw,
        tokenizer: &emptyTokenizer,
        kvNote: &kvNote,
        invalidNote: &invalidNote
      )
    }
  }

  private static func parseBoolText(_ text: String) -> Bool? {
    switch text.lowercased() {
    case "1", "true", "yes", "on", "y", "t":
      return true
    case "0", "false", "no", "off", "n", "f":
      return false
    default:
      return nil
    }
  }

  private static func validatePositionals(
    ctx: ParseContext,
    invalidNote: inout InvalidValueNote?
  ) throws(VivaceError) {
    let defs = ctx.command.positionals
    let got = ctx.positionals.count

    let requiredCount = defs.reduce(0) { $0 + ($1.required ? 1 : 0) }
    if got < requiredCount { throw .missingRequiredPositional }

    if let minPos = ctx.command.minPositionals, got < minPos {
      throw .missingRequiredPositional
    }
    if let maxPos = ctx.command.maxPositionals, got > maxPos {
      throw .tooManyPositionals
    }

    let hasVariadic = defs.last?.variadic == true
    if !hasVariadic && !defs.isEmpty && got > defs.count {
      throw .tooManyPositionals
    }

    for (index, pos) in defs.enumerated() {
      guard let allowed = pos.allowedValues else { continue }
      if index >= got { break }
      let end = pos.variadic ? got : index + 1
      for value in ctx.positionals[index..<end] {
        if isAllowedPositionalValue(pos: pos, allowed: allowed, value: value) {
          continue
        }
        invalidNote = InvalidValueNote(
          kind: .positional, name: pos.name, value: value, allowed: allowed)
        throw .invalidEnumValue
      }
    }
  }

  private static func isAllowedPositionalValue(pos: Positional, allowed: [String], value: String)
    -> Bool
  {
    if allowed.contains(value) { return true }
    return pos.allowedValueAliases.contains { $0.name == value }
  }

  private static func validateRequiredFlags(ctx: ParseContext) throws(VivaceError) {
    for cmd in ctx.command.collectAncestorPath() {
      for flag in cmd.flags {
        if cmd !== ctx.command && !flag.persistent { continue }
        if flag.required && ctx.flags[flag.name] == nil {
          throw .missingRequiredFlag
        }
      }
    }
  }

  private static func validateExclusiveFlags(ctx: ParseContext) throws(VivaceError) {
    for group in ctx.command.exclusiveGroups {
      let count = group.names.reduce(0) { $0 + (ctx.wasFlagProvided($1) ? 1 : 0) }
      if count > 1 {
        throw .mutuallyExclusiveFlags
      }
    }
  }

  // MARK: - Diagnostics

  /// Creates a user-facing diagnostic for a parser error by deterministically inspecting `argv`.
  public static func diagnoseError(
    root: Command,
    argv: [String],
    error: VivaceError,
    environment: [String: String]? = nil
  ) -> Diagnostic {
    let notes = captureNotes(root: root, argv: argv, environment: environment)

    switch error {
    case .unknownCommand:
      return diagnoseUnknownCommand(root: root, argv: argv)
    case .unknownFlag:
      return diagnoseUnknownFlag(root: root, argv: argv)
    case .missingFlagValue:
      if let flag = notes.failingFlag {
        let metavar = flagMetavar(flag)
        return Diagnostic(
          message: "missing value for flag '--\(flag.name)'",
          hint: "expected '--\(flag.name) <\(metavar)>'"
        )
      }
      return Diagnostic(message: "missing value for flag")
    case .missingRequiredFlag:
      return diagnoseMissingRequiredFlag(command: notes.command, ctx: notes.context)
    case .missingRequiredPositional:
      return diagnoseMissingRequiredPositional(command: notes.command, ctx: notes.context)
    case .tooManyPositionals:
      return diagnoseTooManyPositionals(command: notes.command, ctx: notes.context)
    case .invalidInt:
      return diagnoseInvalidTypedValue(
        expected: "int value",
        flag: notes.failingFlag,
        rawValue: notes.failingValue,
        envVar: notes.failingEnvVar
      )
    case .invalidFloat:
      return diagnoseInvalidTypedValue(
        expected: "float value",
        flag: notes.failingFlag,
        rawValue: notes.failingValue,
        envVar: notes.failingEnvVar
      )
    case .invalidBool:
      return diagnoseInvalidTypedValue(
        expected: "a boolean value (true, false, 1, 0, yes, no, on, off)",
        flag: notes.failingFlag,
        rawValue: notes.failingValue,
        envVar: notes.failingEnvVar
      )
    case .invalidEnumValue:
      return diagnoseInvalidValue(note: notes.invalidNote)
    case .keyValueMissingEquals, .keyValueEmptyKey, .keyValueEmptyValue,
      .invalidAllowedKey, .invalidAllowedValue:
      return diagnoseKeyValueError(root: root, argv: argv, error: error, note: notes.kvNote)
    case .unexpectedValueForBool:
      if let flag = notes.failingFlag {
        return Diagnostic(message: "boolean flag '--\(flag.name)' does not accept a value")
      }
      return Diagnostic(message: "boolean flag does not accept a value")
    case .mutuallyExclusiveFlags:
      if let conflicting = notes.conflictingFlags, !conflicting.isEmpty {
        let list = conflicting.map { "--\($0)" }.joined(separator: ", ")
        return Diagnostic(message: "mutually exclusive flags were provided together: \(list)")
      }
      return Diagnostic(message: "mutually exclusive flags were provided together")
    default:
      return Diagnostic(message: String(describing: error))
    }
  }

  private struct DiagnosticNotes {
    var command: Command?
    var context: ParseContext?
    var kvNote: KeyValueNote?
    var invalidNote: InvalidValueNote?
    var failingFlag: Flag?
    var failingValue: String?
    var failingEnvVar: String?
    var conflictingFlags: [String]?
  }

  private static func captureNotes(
    root: Command,
    argv: [String],
    environment: [String: String]?
  ) -> DiagnosticNotes {
    guard let dispatch = try? walkCommandPath(root: root, argv: argv) else {
      return DiagnosticNotes()
    }
    let ctx = ParseContext(command: dispatch.command)
    applyDefaults(to: ctx, command: dispatch.command)
    var notes = DiagnosticNotes(command: dispatch.command, context: ctx)
    var tokenizer = Tokenizer(dispatch.remaining)

    while let token = tokenizer.next() {
      let cursorBefore = tokenizer.cursor
      do {
        switch token.kind {
        case .terminator:
          break
        case .positional:
          ctx.positionals.append(token.raw)
        case .longFlag:
          try parseLongFlag(
            ctx: ctx,
            command: dispatch.command,
            raw: token.raw,
            tokenizer: &tokenizer,
            kvNote: &notes.kvNote,
            invalidNote: &notes.invalidNote
          )
        case .shortFlag:
          try parseShortBundle(
            ctx: ctx,
            command: dispatch.command,
            raw: token.raw,
            tokenizer: &tokenizer,
            kvNote: &notes.kvNote,
            invalidNote: &notes.invalidNote
          )
        }
      } catch {
        notes.failingFlag = resolveFailingFlag(command: dispatch.command, token: token)
        if let eqIndex = token.raw.firstIndex(of: "=") {
          notes.failingValue = String(token.raw[token.raw.index(after: eqIndex)...])
        } else if tokenizer.cursor > cursorBefore && cursorBefore < tokenizer.argv.count {
          notes.failingValue = tokenizer.argv[cursorBefore]
        }
        return notes
      }
    }

    if let environment {
      for cmd in dispatch.command.collectAncestorPath() {
        for flag in cmd.flags {
          if cmd !== dispatch.command && !flag.persistent { continue }
          if ctx.providedFlags.contains(flag.name) { continue }
          guard let envName = cmd.envName(for: flag),
            let raw = environment[envName],
            !raw.isEmpty
          else {
            continue
          }
          do {
            try setFromEnvironment(
              ctx: ctx,
              flag: flag,
              raw: raw,
              kvNote: &notes.kvNote,
              invalidNote: &notes.invalidNote
            )
            ctx.providedFlags.remove(flag.name)
          } catch {
            notes.failingFlag = flag
            notes.failingValue = raw
            notes.failingEnvVar = envName
            return notes
          }
        }
      }
    }

    do {
      try validatePositionals(ctx: ctx, invalidNote: &notes.invalidNote)
    } catch {
      return notes
    }

    for group in dispatch.command.exclusiveGroups {
      let present = group.names.filter { ctx.wasFlagProvided($0) }
      if present.count > 1 {
        notes.conflictingFlags = present
        return notes
      }
    }

    return notes
  }

  private static func resolveFailingFlag(command: Command, token: Tokenizer.Token) -> Flag? {
    if token.kind == .longFlag {
      let body = token.raw.dropFirst(2)
      let name = body.split(separator: "=", maxSplits: 1).first.map(String.init) ?? ""
      if let lookup = command.resolveFlag(byName: name) {
        return lookup.flag
      }
      if name.hasPrefix("no-") {
        return command.resolveFlag(byName: String(name.dropFirst(3)))?.flag
      }
    } else if token.kind == .shortFlag {
      let body = token.raw.dropFirst(1)
      let flagsPart = body.split(separator: "=", maxSplits: 1).first ?? ""
      for ch in flagsPart {
        if let lookup = command.resolveFlag(byShort: ch), lookup.flag.takesValue {
          return lookup.flag
        }
      }
      if let last = flagsPart.last {
        return command.resolveFlag(byShort: last)?.flag
      }
    }
    return nil
  }

  private static func flagMetavar(_ flag: Flag) -> String {
    if flag.valueType == .keyValueList, let k = flag.keyMetavar, let v = flag.valueMetavar {
      return "\(k)=\(v)"
    }
    if let hint = flag.valueHint { return hint }
    return switch flag.valueType {
    case .bool: "BOOL"
    case .string, .stringList: "STRING"
    case .int: "INT"
    case .float: "FLOAT"
    case .keyValueList: "KEY=VALUE"
    case .enumValue: "VALUE"
    }
  }

  private static func diagnoseInvalidTypedValue(
    expected: String,
    flag: Flag?,
    rawValue: String?,
    envVar: String?
  ) -> Diagnostic {
    if let flag {
      var message = "expected \(expected) for flag '--\(flag.name)'"
      if let rawValue {
        message.append(", got '\(rawValue)'")
      }
      let hint = envVar.map { "check environment variable \($0)" }
      return Diagnostic(message: message, hint: hint)
    }
    return Diagnostic(message: "expected \(expected) for flag")
  }

  private static func diagnoseMissingRequiredFlag(command: Command?, ctx: ParseContext?)
    -> Diagnostic
  {
    guard let command, let ctx else {
      return Diagnostic(message: "missing required flag")
    }
    var missing: [(flag: Flag, envName: String?)] = []
    for cmd in command.collectAncestorPath() {
      for flag in cmd.flags {
        if cmd !== command && !flag.persistent { continue }
        if flag.required && ctx.flags[flag.name] == nil {
          missing.append((flag, cmd.envName(for: flag)))
        }
      }
    }
    guard let first = missing.first else {
      return Diagnostic(message: "missing required flag")
    }
    let names = missing.map { "'--\($0.flag.name)'" }.joined(separator: ", ")
    let label = missing.count == 1 ? "flag" : "flags"
    let hint: String? =
      if let envName = first.envName {
        "pass --\(first.flag.name) <\(flagMetavar(first.flag))> or set \(envName)"
      } else {
        nil
      }
    return Diagnostic(message: "missing required \(label) \(names)", hint: hint)
  }

  private static func diagnoseMissingRequiredPositional(command: Command?, ctx: ParseContext?)
    -> Diagnostic
  {
    guard let command, let ctx else {
      return Diagnostic(message: "missing required positional argument")
    }
    let got = ctx.positionals.count
    for (index, pos) in command.positionals.enumerated() where pos.required && index >= got {
      return Diagnostic(message: "missing required positional argument '<\(pos.name)>'")
    }
    return Diagnostic(message: "missing required positional argument")
  }

  private static func diagnoseTooManyPositionals(command: Command?, ctx: ParseContext?)
    -> Diagnostic
  {
    guard let command, let ctx else {
      return Diagnostic(message: "too many positional arguments")
    }
    let expectedMax =
      command.maxPositionals
      ?? (command.positionals.last?.variadic == true ? nil : command.positionals.count)
    if let expectedMax, ctx.positionals.count > expectedMax {
      let extra = ctx.positionals[expectedMax]
      let hint =
        command.subcommands.isEmpty
        ? nil
        : Suggest.closest(extra, in: command.subcommands.map(\.name))
          .map { "did you mean '\($0)'?" }
      return Diagnostic(
        message: "too many positional arguments (unexpected '\(extra)')",
        hint: hint
      )
    }
    return Diagnostic(message: "too many positional arguments")
  }

  private static func diagnoseInvalidValue(note: InvalidValueNote?) -> Diagnostic {
    guard let note else {
      return Diagnostic(message: "invalid value; expected one of allowed values")
    }
    let message: String =
      switch note.kind {
      case .flag: "invalid value '\(note.value)' for flag '--\(note.name)'"
      case .positional: "invalid value '\(note.value)' for argument '<\(note.name)>'"
      }
    let hint = "expected one of: " + note.allowed.joined(separator: ", ")
    return Diagnostic(message: message, hint: hint)
  }

  private static func diagnoseKeyValueError(
    root: Command,
    argv: [String],
    error: VivaceError,
    note: KeyValueNote?
  ) -> Diagnostic {
    let cmd = detectTargetCommand(root: root, argv: argv)
    guard let note else {
      switch error {
      case .keyValueMissingEquals:
        return Diagnostic(message: "invalid format for key=value flag (expected KEY=VALUE)")
      case .keyValueEmptyKey:
        return Diagnostic(message: "key=value flag key cannot be empty")
      case .keyValueEmptyValue:
        return Diagnostic(message: "key=value flag value cannot be empty")
      case .invalidAllowedKey:
        return Diagnostic(message: "invalid key for key=value flag")
      case .invalidAllowedValue:
        return Diagnostic(message: "invalid value for key=value flag")
      default:
        return Diagnostic(message: "key=value flag error")
      }
    }

    guard let lookup = cmd.resolveFlag(byName: note.flagName),
      lookup.flag.valueType == .keyValueList
    else {
      return Diagnostic(message: "key=value flag error")
    }
    let flag = lookup.flag
    let metavar: String
    if let k = flag.keyMetavar, let v = flag.valueMetavar {
      metavar = "\(k)=\(v)"
    } else if let hint = flag.valueHint {
      metavar = hint
    } else {
      metavar = "KEY=VALUE"
    }
    let exampleRule = flag.allowedKeys?.first ?? "RULE"
    let rootName = cmd.rootCommand.name

    switch error {
    case .keyValueMissingEquals:
      let message = """
        invalid format for --\(note.flagName)

          got: \(note.raw)

        Expected:
          --\(note.flagName) <\(metavar)>...

        Example:
          \(rootName) --\(note.flagName) \(exampleRule)=deny src
        """
      return Diagnostic(message: message)

    case .keyValueEmptyKey, .keyValueEmptyValue:
      let message = """
        invalid format for --\(note.flagName)

          got: \(note.raw)

        Expected:
          --\(note.flagName) <\(metavar)>...
        """
      return Diagnostic(message: message)

    case .invalidAllowedKey:
      let badKey =
        note.raw.split(separator: "=", maxSplits: 1, omittingEmptySubsequences: false).first
        .map(String.init) ?? note.raw
      let hint = flag.allowedKeys
        .flatMap { Suggest.closest(badKey, in: $0) }
        .map { "did you mean '\($0)'?" }
      let message = """
        invalid rule for --\(note.flagName)

          got: \(note.raw)

        Unknown rule:
          \(badKey)

        Expected:
          --\(note.flagName) <\(metavar)>...
        """
      return Diagnostic(message: message, hint: hint)

    case .invalidAllowedValue:
      guard let eqIndex = note.raw.firstIndex(of: "=") else {
        return Diagnostic(message: "invalid value for key=value flag")
      }
      let badValue = String(note.raw[note.raw.index(after: eqIndex)...])
      let levels: String
      if let vals = flag.allowedValues {
        levels = vals.joined(separator: ", ")
      } else {
        levels = "(none)"
      }
      let message = """
        invalid level for --\(note.flagName)

          got: \(note.raw)

        Unknown level:
          \(badValue)

        Known levels:
          \(levels)

        Expected:
          --\(note.flagName) <\(metavar)>...
        """
      return Diagnostic(message: message)

    default:
      return Diagnostic(message: "key=value flag error")
    }
  }

  private static func diagnoseUnknownCommand(root: Command, argv: [String]) -> Diagnostic {
    var current = root
    var unknown: String?

    for token in argv {
      if token.hasPrefix("-") { break }
      if let sub = current.findSubcommand(token) {
        current = sub
        continue
      }
      unknown = token
      break
    }

    guard let token = unknown else {
      return Diagnostic(message: "unknown command")
    }

    let candidates = current.subcommands.map(\.name)
    let suggestion = Suggest.closest(token, in: candidates)
    return Diagnostic(
      message: "unknown command '\(token)'",
      hint: suggestion.map { "did you mean '\($0)'?" }
    )
  }

  private static func diagnoseUnknownFlag(root: Command, argv: [String]) -> Diagnostic {
    let command = detectTargetCommand(root: root, argv: argv)
    guard let token = findUnknownFlagToken(argv: argv) else {
      return Diagnostic(message: "unexpected flag")
    }
    let normalized = normalizeFlagToken(token)
    let names = collectVisibleFlagNames(command: command)
    let suggestion = Suggest.closest(normalized, in: names)
    return Diagnostic(
      message: "unexpected flag '\(token)'",
      hint: suggestion.map { "did you mean '--\($0)'?" }
    )
  }

  private static func detectTargetCommand(root: Command, argv: [String]) -> Command {
    var current = root
    for token in argv {
      if token.hasPrefix("-") { break }
      guard let sub = current.findSubcommand(token) else { break }
      current = sub
    }
    return current
  }

  private static func findUnknownFlagToken(argv: [String]) -> String? {
    for token in argv {
      if token.hasPrefix("--") && token != "--" { return token }
      if token.hasPrefix("-") && token.utf8.count > 1 && token != "-h" { return token }
    }
    return nil
  }

  private static func normalizeFlagToken(_ token: String) -> String {
    var out = token
    if out.hasPrefix("--") {
      out = String(out.dropFirst(2))
    } else if out.hasPrefix("-") {
      out = String(out.dropFirst(1))
    }
    if let eqIndex = out.firstIndex(of: "=") {
      return String(out[..<eqIndex])
    }
    return out
  }

  private static func collectVisibleFlagNames(command: Command) -> [String] {
    var names: [String] = []
    for cmd in command.collectAncestorPath() {
      for flag in cmd.flags {
        if cmd !== command && !flag.persistent { continue }
        names.append(flag.name)
      }
    }
    return names
  }
}
