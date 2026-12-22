import Foundation

/// Flag storage category.
public enum FlagType: Sendable, Equatable, Hashable {
  case bool
  case string
  case int
  case float
  case stringList
  case keyValueList
  case enumValue
}

/// A parsed `key=value` flag entry.
public struct KeyValuePair: Sendable, Equatable, Hashable, Codable {
  public let key: String
  public let value: String

  public init(key: String, value: String) {
    self.key = key
    self.value = value
  }
}

/// Example shown in long help and generated documentation.
public struct CLIExample: Sendable, Equatable {
  /// Caption for generated AsciiDoc example blocks.
  public var description: String
  /// Plain command line shown in terminal long help.
  public var command: String
  /// AsciiDoc body placed inside example blocks in generated docs.
  /// When empty, docs derive a `[source,sh]` block from `command`.
  public var content: String

  public init(description: String = "", command: String = "", content: String = "") {
    self.description = description
    self.command = command
    self.content = content
  }
}

/// Metadata for one allowed key in a key-value CLI flag.
public struct KeyValueKeyMeta: Sendable, Equatable {
  public var name: String
  public var defaultValue: String
  public var summary: String
  public var description: String
  public var group: String?

  public init(
    name: String,
    defaultValue: String,
    summary: String,
    description: String = "",
    group: String? = nil
  ) {
    self.name = name
    self.defaultValue = defaultValue
    self.summary = summary
    self.description = description
    self.group = group
  }
}

/// Metadata for one allowed value in a key-value CLI flag.
public struct KeyValueValueMeta: Sendable, Equatable {
  public var name: String
  public var summary: String

  public init(name: String, summary: String) {
    self.name = name
    self.summary = summary
  }
}

/// Rich metadata for key-value flags driving docs, completions, and long help.
public struct KeyValueHelp: Sendable, Equatable {
  public var keys: [KeyValueKeyMeta]
  public var values: [KeyValueValueMeta]
  public var overrideBehaviorNote: String
  public var examples: [CLIExample]

  public init(
    keys: [KeyValueKeyMeta],
    values: [KeyValueValueMeta],
    overrideBehaviorNote: String = "",
    examples: [CLIExample] = []
  ) {
    self.keys = keys
    self.values = values
    self.overrideBehaviorNote = overrideBehaviorNote
    self.examples = examples
  }
}

/// Default value associated with a registered flag.
public enum DefaultValue: Sendable, Equatable {
  case bool(Bool)
  case string(String)
  case int(Int64)
  case float(Double)
  case stringList([String])
  case enumValue(String)
}

/// Where a flag reads its value from when argv does not set it.
///
/// Precedence is argv, then the environment, then the flag's default.
public enum EnvSource: Sendable, Equatable {
  /// The flag is only set from argv.
  case none
  /// `<PREFIX>_<FLAG>`: the app's `envPrefix` and flag name, upper-cased with `-` as `_`.
  case derived
  /// This exact environment variable name.
  case named(String)
}

/// Controls how `allowedValues` are rendered in help output.
public enum AllowedValuesStyle: Sendable, Equatable {
  /// Up to three values on one line; four or more as a bullet list.
  case auto
  /// Comma-separated values on a metadata line below the summary.
  case comma
  /// Bullet list on metadata lines below the summary.
  case bulletList
}

/// An alternative spelling of one entry of a positional's `allowedValues`.
public struct AllowedValueAlias: Sendable, Equatable {
  public var name: String
  public var of: String

  public init(name: String, of: String) {
    self.name = name
    self.of = of
  }
}

/// A user-supplied Nushell custom completer.
public struct NuCompleter: Sendable, Equatable {
  public var name: String
  public var params: String
  public var body: String

  public init(name: String, params: String = "", body: String) {
    self.name = name
    self.params = params
    self.body = body
  }
}

/// Shell-specific completion metadata for an argument.
public struct CompletionMetadata: Sendable, Equatable {
  public var nu: NuCompleter?

  public init(nu: NuCompleter? = nil) {
    self.nu = nu
  }
}

/// Descriptor for a positional command-line argument.
public struct Positional: Sendable, Equatable {
  public var name: String
  public var brief: String
  public var description: String
  public var required: Bool
  public var variadic: Bool
  public var allowedValues: [String]?
  public var allowedValuesStyle: AllowedValuesStyle
  public var allowedValueLabels: [String]?
  public var allowedValueAliases: [AllowedValueAlias]
  public var defaultHint: String
  public var completion: CompletionMetadata

  public init(
    name: String,
    brief: String = "",
    description: String = "",
    required: Bool = false,
    variadic: Bool = false,
    allowedValues: [String]? = nil,
    allowedValuesStyle: AllowedValuesStyle = .auto,
    allowedValueLabels: [String]? = nil,
    allowedValueAliases: [AllowedValueAlias] = [],
    defaultHint: String = "",
    completion: CompletionMetadata = CompletionMetadata()
  ) {
    self.name = name
    self.brief = brief
    self.description = description
    self.required = required
    self.variadic = variadic
    self.allowedValues = allowedValues
    self.allowedValuesStyle = allowedValuesStyle
    self.allowedValueLabels = allowedValueLabels
    self.allowedValueAliases = allowedValueAliases
    self.defaultHint = defaultHint
    self.completion = completion
  }
}

/// Descriptor for a registered command flag.
public struct Flag: Sendable, Equatable {
  public var name: String
  public var short: Character?
  public var brief: String
  public var description: String
  public var valueType: FlagType
  public var required: Bool
  public var persistent: Bool
  public var negatable: Bool
  public var env: EnvSource
  public var defaultValue: DefaultValue?
  public var allowedValues: [String]?
  public var allowedKeys: [String]?
  public var valueHint: String?
  public var allowedValuesStyle: AllowedValuesStyle
  public var allowedValueLabels: [String]?
  public var keyMetavar: String?
  public var valueMetavar: String?
  public var keyValueHelp: KeyValueHelp?
  public var examples: [CLIExample]?
  public var isHidden: Bool

  public init(
    name: String,
    short: Character? = nil,
    brief: String = "",
    description: String = "",
    valueType: FlagType = .bool,
    required: Bool = false,
    persistent: Bool = false,
    negatable: Bool = false,
    env: EnvSource = .none,
    defaultValue: DefaultValue? = nil,
    allowedValues: [String]? = nil,
    allowedKeys: [String]? = nil,
    valueHint: String? = nil,
    allowedValuesStyle: AllowedValuesStyle = .auto,
    allowedValueLabels: [String]? = nil,
    keyMetavar: String? = nil,
    valueMetavar: String? = nil,
    keyValueHelp: KeyValueHelp? = nil,
    examples: [CLIExample]? = nil,
    isHidden: Bool = false
  ) {
    self.name = name
    self.short = short
    self.brief = brief
    self.description = description
    self.valueType = valueType
    self.required = required
    self.persistent = persistent
    self.negatable = negatable
    self.env = env
    self.defaultValue = defaultValue
    self.allowedValues = allowedValues
    self.allowedKeys = allowedKeys
    self.valueHint = valueHint
    self.allowedValuesStyle = allowedValuesStyle
    self.allowedValueLabels = allowedValueLabels
    self.keyMetavar = keyMetavar
    self.valueMetavar = valueMetavar
    self.keyValueHelp = keyValueHelp
    self.examples = examples
    self.isHidden = isHidden
  }

  /// Returns whether the flag expects a value token.
  public var takesValue: Bool {
    valueType != .bool
  }
}

/// A named subcommand grouping bucket for help output.
public struct CommandGroup: Sendable, Equatable {
  public var id: String
  public var title: String

  public init(id: String, title: String) {
    self.id = id
    self.title = title
  }
}

/// A set of flags that may not be supplied together on the command line.
public struct MutuallyExclusiveGroup: Sendable, Equatable {
  public var names: [String]

  public init(names: [String]) {
    self.names = names
  }
}

/// Lifecycle hook closures executed around a matched command.
public struct Hooks {
  public typealias Hook = (ParseContext) throws -> Void
  public typealias AsyncHook = (ParseContext) async throws -> Void

  public var preRun: Hook?
  public var run: Hook?
  public var postRun: Hook?
  public var persistentPreRun: Hook?
  public var persistentPostRun: Hook?

  public var asyncPreRun: AsyncHook?
  public var asyncRun: AsyncHook?
  public var asyncPostRun: AsyncHook?
  public var asyncPersistentPreRun: AsyncHook?
  public var asyncPersistentPostRun: AsyncHook?

  public init(
    preRun: Hook? = nil,
    run: Hook? = nil,
    postRun: Hook? = nil,
    persistentPreRun: Hook? = nil,
    persistentPostRun: Hook? = nil,
    asyncPreRun: AsyncHook? = nil,
    asyncRun: AsyncHook? = nil,
    asyncPostRun: AsyncHook? = nil,
    asyncPersistentPreRun: AsyncHook? = nil,
    asyncPersistentPostRun: AsyncHook? = nil
  ) {
    self.preRun = preRun
    self.run = run
    self.postRun = postRun
    self.persistentPreRun = persistentPreRun
    self.persistentPostRun = persistentPostRun
    self.asyncPreRun = asyncPreRun
    self.asyncRun = asyncRun
    self.asyncPostRun = asyncPostRun
    self.asyncPersistentPreRun = asyncPersistentPreRun
    self.asyncPersistentPostRun = asyncPersistentPostRun
  }
}

/// Result of resolving a flag across local and inherited persistent scope.
public struct FlagLookup {
  public let command: Command
  public let index: Int

  public var flag: Flag {
    command.flags[index]
  }
}

/// A node in the CLI command tree owning flags, positionals, subcommands, and hooks.
public final class Command {
  public weak var parent: Command?
  public var name: String
  public var displayName: String
  public var tagline: String
  public var brief: String
  public var description: String
  public var version: String?
  public var authorName: String
  public var authorEmail: String
  public var gitBranch: String
  public var gitCommit: String
  public var sourceDate: String
  public var groupId: String?
  public var isBuiltin: Bool = false
  public var envPrefix: String
  public var aliases: [String] = []
  public var groups: [CommandGroup] = []
  public var flags: [Flag] = []
  public var positionals: [Positional] = []
  private var children: [Command] = []
  /// Replacing children invalidates bound aliases. Call bindAliases after editing the tree.
  public var subcommands: [Command] {
    get { children }
    set {
      for child in children where child.parent === self { child.parent = nil }
      children = newValue
      subcommandByName.removeAll(keepingCapacity: true)
      subcommandAliases.removeAll(keepingCapacity: true)
      for child in children {
        child.parent = self
        subcommandByName[child.name] = child
      }
    }
  }
  public var exclusiveGroups: [MutuallyExclusiveGroup] = []
  public var hooks: Hooks = Hooks()
  public var minPositionals: Int?
  public var maxPositionals: Int?
  public var requireSubcommand: Bool = false
  public var helpOnEmptyArgs: Bool = false
  public var usageOverride: String?
  public var examples: [CLIExample]?
  public var isHidden: Bool
  public private(set) var isFrozen: Bool = false

  private var subcommandByName: [String: Command] = [:]
  private var subcommandAliases: [String: Command] = [:]
  private var flagByName: [String: Int] = [:]
  private var flagByShort: [Character: Int] = [:]

  public init(
    name: String,
    displayName: String = "",
    tagline: String = "",
    brief: String = "",
    description: String = "",
    examples: [CLIExample]? = nil,
    usageOverride: String? = nil,
    version: String? = nil,
    authorName: String = "",
    authorEmail: String = "",
    gitBranch: String = "",
    gitCommit: String = "",
    sourceDate: String = "",
    groupId: String? = nil,
    envPrefix: String = "",
    isHidden: Bool = false
  ) {
    self.name = name
    self.displayName = displayName
    self.tagline = tagline
    self.brief = brief
    self.description = description
    self.examples = examples
    self.usageOverride = usageOverride
    self.version = version
    self.authorName = authorName
    self.authorEmail = authorEmail
    self.gitBranch = gitBranch
    self.gitCommit = gitCommit
    self.sourceDate = sourceDate
    self.groupId = groupId
    self.envPrefix = envPrefix
    self.isHidden = isHidden
  }

  // MARK: - Tree & Metadata Builders

  /// Adds a user-visible alias for this command.
  public func addAlias(_ alias: String) {
    aliases.append(alias)
  }

  /// Registers a subcommand grouping bucket for help output.
  public func addGroup(_ group: CommandGroup) {
    groups.append(group)
  }

  /// Registers a subcommand grouping bucket by identifier and title.
  public func addGroup(id: String, title: String) {
    groups.append(CommandGroup(id: id, title: title))
  }

  /// Sets lifecycle hooks for this command.
  public func setHooks(_ hooks: Hooks) {
    self.hooks = hooks
  }

  /// Sets explicit lower/upper bounds for positional token count.
  public func setPositionalBounds(min: Int? = nil, max: Int? = nil) {
    self.minPositionals = min
    self.maxPositionals = max
  }

  /// Configures whether this command shows help when invoked with no arguments.
  public func setHelpOnEmptyArgs(_ enabled: Bool) {
    self.helpOnEmptyArgs = enabled
  }

  /// Overrides the generated usage line verbatim (may contain `\n`).
  public func setUsageOverride(_ usage: String?) {
    self.usageOverride = usage
  }

  /// Adds a mutually-exclusive flag group.
  public func addMutuallyExclusive(_ names: [String]) {
    exclusiveGroups.append(MutuallyExclusiveGroup(names: names))
  }

  /// Appends a positional argument definition to this command.
  public func addPositional(_ positional: Positional) throws(VivaceError) {
    if isFrozen { throw .frozenCommand }
    if let last = positionals.last, last.variadic {
      if positional.variadic {
        throw .multipleVariadicPositionals
      }
      throw .variadicMustBeLast
    }
    positionals.append(positional)
  }

  /// Creates and attaches a new subcommand node.
  @discardableResult
  public func addSubcommand(
    name: String,
    displayName: String = "",
    tagline: String = "",
    brief: String = "",
    description: String = "",
    examples: [CLIExample]? = nil,
    usageOverride: String? = nil,
    groupId: String? = nil,
    isHidden: Bool = false
  ) throws(VivaceError) -> Command {
    if isFrozen { throw .frozenCommand }
    let sub = Command(
      name: name,
      displayName: displayName,
      tagline: tagline,
      brief: brief,
      description: description,
      examples: examples,
      usageOverride: usageOverride,
      groupId: groupId,
      isHidden: isHidden
    )
    sub.parent = self
    children.append(sub)
    subcommandByName[sub.name] = sub
    return sub
  }

  // MARK: - Typed Flag Registration

  /// Adds a pre-built flag descriptor and updates lookup registries.
  public func addFlagDescriptor(_ flag: Flag) throws(VivaceError) {
    if isFrozen { throw .frozenCommand }
    if flagByName[flag.name] != nil { throw .duplicateFlag }
    if let short = flag.short, flagByShort[short] != nil { throw .duplicateShortFlag }

    let index = flags.count
    flags.append(flag)
    flagByName[flag.name] = index
    if let short = flag.short {
      flagByShort[short] = index
    }
  }

  /// Registers a boolean flag (optionally negatable with `--no-<name>`).
  public func addFlag(
    _ type: Bool.Type,
    name: String,
    short: Character? = nil,
    brief: String = "",
    description: String = "",
    required: Bool = false,
    persistent: Bool = false,
    negatable: Bool = false,
    env: EnvSource = .none,
    default defaultValue: Bool? = nil,
    examples: [CLIExample]? = nil,
    isHidden: Bool = false
  ) throws(VivaceError) {
    try addFlagDescriptor(
      Flag(
        name: name,
        short: short,
        brief: brief,
        description: description,
        valueType: .bool,
        required: required,
        persistent: persistent,
        negatable: negatable,
        env: env,
        defaultValue: defaultValue.map(DefaultValue.bool),
        examples: examples,
        isHidden: isHidden
      )
    )
  }

  /// Registers a string flag.
  public func addFlag(
    _ type: String.Type,
    name: String,
    short: Character? = nil,
    brief: String = "",
    description: String = "",
    required: Bool = false,
    persistent: Bool = false,
    env: EnvSource = .none,
    default defaultValue: String? = nil,
    valueHint: String? = nil,
    allowedValues: [String]? = nil,
    allowedValuesStyle: AllowedValuesStyle = .auto,
    allowedValueLabels: [String]? = nil,
    examples: [CLIExample]? = nil,
    isHidden: Bool = false
  ) throws(VivaceError) {
    try addFlagDescriptor(
      Flag(
        name: name,
        short: short,
        brief: brief,
        description: description,
        valueType: .string,
        required: required,
        persistent: persistent,
        env: env,
        defaultValue: defaultValue.map(DefaultValue.string),
        allowedValues: allowedValues,
        valueHint: valueHint,
        allowedValuesStyle: allowedValuesStyle,
        allowedValueLabels: allowedValueLabels,
        examples: examples,
        isHidden: isHidden
      )
    )
  }

  /// Registers an optional string flag. Non-nil defaults are rejected with `invalidFlagConfiguration`.
  public func addFlag(
    _ type: String?.Type,
    name: String,
    short: Character? = nil,
    brief: String = "",
    description: String = "",
    required: Bool = false,
    persistent: Bool = false,
    env: EnvSource = .none,
    default defaultValue: String? = nil,
    valueHint: String? = nil,
    allowedValues: [String]? = nil,
    allowedValuesStyle: AllowedValuesStyle = .auto,
    allowedValueLabels: [String]? = nil,
    examples: [CLIExample]? = nil,
    isHidden: Bool = false
  ) throws(VivaceError) {
    if defaultValue != nil {
      throw .invalidFlagConfiguration
    }
    try addFlag(
      String.self,
      name: name,
      short: short,
      brief: brief,
      description: description,
      required: required,
      persistent: persistent,
      env: env,
      default: nil,
      valueHint: valueHint,
      allowedValues: allowedValues,
      allowedValuesStyle: allowedValuesStyle,
      allowedValueLabels: allowedValueLabels,
      examples: examples,
      isHidden: isHidden
    )
  }

  /// Registers a 64-bit integer flag.
  public func addFlag(
    _ type: Int64.Type,
    name: String,
    short: Character? = nil,
    brief: String = "",
    description: String = "",
    required: Bool = false,
    persistent: Bool = false,
    env: EnvSource = .none,
    default defaultValue: Int64? = nil,
    valueHint: String? = nil,
    examples: [CLIExample]? = nil,
    isHidden: Bool = false
  ) throws(VivaceError) {
    try addFlagDescriptor(
      Flag(
        name: name,
        short: short,
        brief: brief,
        description: description,
        valueType: .int,
        required: required,
        persistent: persistent,
        env: env,
        defaultValue: defaultValue.map(DefaultValue.int),
        valueHint: valueHint,
        examples: examples,
        isHidden: isHidden
      )
    )
  }

  /// Registers an integer flag (`Int` convenience forwarding to `Int64`).
  public func addFlag(
    _ type: Int.Type,
    name: String,
    short: Character? = nil,
    brief: String = "",
    description: String = "",
    required: Bool = false,
    persistent: Bool = false,
    env: EnvSource = .none,
    default defaultValue: Int? = nil,
    valueHint: String? = nil,
    examples: [CLIExample]? = nil,
    isHidden: Bool = false
  ) throws(VivaceError) {
    try addFlag(
      Int64.self,
      name: name,
      short: short,
      brief: brief,
      description: description,
      required: required,
      persistent: persistent,
      env: env,
      default: defaultValue.map(Int64.init),
      valueHint: valueHint,
      examples: examples,
      isHidden: isHidden
    )
  }

  /// Registers a floating-point flag.
  public func addFlag(
    _ type: Double.Type,
    name: String,
    short: Character? = nil,
    brief: String = "",
    description: String = "",
    required: Bool = false,
    persistent: Bool = false,
    env: EnvSource = .none,
    default defaultValue: Double? = nil,
    valueHint: String? = nil,
    examples: [CLIExample]? = nil,
    isHidden: Bool = false
  ) throws(VivaceError) {
    try addFlagDescriptor(
      Flag(
        name: name,
        short: short,
        brief: brief,
        description: description,
        valueType: .float,
        required: required,
        persistent: persistent,
        env: env,
        defaultValue: defaultValue.map(DefaultValue.float),
        valueHint: valueHint,
        examples: examples,
        isHidden: isHidden
      )
    )
  }

  /// Registers an enumerated flag backed by a `String`-raw-value `CaseIterable` enum.
  public func addFlag<E: RawRepresentable & CaseIterable>(
    _ type: E.Type,
    name: String,
    short: Character? = nil,
    brief: String = "",
    description: String = "",
    required: Bool = false,
    persistent: Bool = false,
    env: EnvSource = .none,
    default defaultValue: E? = nil,
    valueHint: String? = nil,
    allowedValuesStyle: AllowedValuesStyle = .auto,
    allowedValueLabels: [String]? = nil,
    examples: [CLIExample]? = nil,
    isHidden: Bool = false
  ) throws(VivaceError) where E.RawValue == String {
    try addFlagDescriptor(
      Flag(
        name: name,
        short: short,
        brief: brief,
        description: description,
        valueType: .enumValue,
        required: required,
        persistent: persistent,
        env: env,
        defaultValue: defaultValue.map { .enumValue($0.rawValue) },
        allowedValues: E.allCases.map(\.rawValue),
        valueHint: valueHint,
        allowedValuesStyle: allowedValuesStyle,
        allowedValueLabels: allowedValueLabels,
        examples: examples,
        isHidden: isHidden
      )
    )
  }

  /// Registers an optional enumerated flag. Non-nil defaults are rejected with `invalidFlagConfiguration`.
  public func addFlag<E: RawRepresentable & CaseIterable>(
    _ type: E?.Type,
    name: String,
    short: Character? = nil,
    brief: String = "",
    description: String = "",
    required: Bool = false,
    persistent: Bool = false,
    env: EnvSource = .none,
    default defaultValue: E? = nil,
    valueHint: String? = nil,
    allowedValuesStyle: AllowedValuesStyle = .auto,
    allowedValueLabels: [String]? = nil,
    examples: [CLIExample]? = nil,
    isHidden: Bool = false
  ) throws(VivaceError) where E.RawValue == String {
    if defaultValue != nil {
      throw .invalidFlagConfiguration
    }
    try addFlag(
      E.self,
      name: name,
      short: short,
      brief: brief,
      description: description,
      required: required,
      persistent: persistent,
      env: env,
      default: nil,
      valueHint: valueHint,
      allowedValuesStyle: allowedValuesStyle,
      allowedValueLabels: allowedValueLabels,
      examples: examples,
      isHidden: isHidden
    )
  }

  /// Registers a repeatable string-list flag.
  public func addFlag(
    _ type: [String].Type,
    name: String,
    short: Character? = nil,
    brief: String = "",
    description: String = "",
    required: Bool = false,
    persistent: Bool = false,
    env: EnvSource = .none,
    default defaultValue: [String]? = nil,
    valueHint: String? = nil,
    allowedValues: [String]? = nil,
    allowedValuesStyle: AllowedValuesStyle = .auto,
    allowedValueLabels: [String]? = nil,
    examples: [CLIExample]? = nil,
    isHidden: Bool = false
  ) throws(VivaceError) {
    try addFlagDescriptor(
      Flag(
        name: name,
        short: short,
        brief: brief,
        description: description,
        valueType: .stringList,
        required: required,
        persistent: persistent,
        env: env,
        defaultValue: defaultValue.map(DefaultValue.stringList),
        allowedValues: allowedValues,
        valueHint: valueHint,
        allowedValuesStyle: allowedValuesStyle,
        allowedValueLabels: allowedValueLabels,
        examples: examples,
        isHidden: isHidden
      )
    )
  }

  /// Registers a repeatable `key=value` flag.
  public func addFlag(
    _ type: [KeyValuePair].Type,
    name: String,
    short: Character? = nil,
    brief: String = "",
    description: String = "",
    required: Bool = false,
    persistent: Bool = false,
    env: EnvSource = .none,
    valueHint: String? = nil,
    allowedKeys: [String]? = nil,
    allowedValues: [String]? = nil,
    allowedValuesStyle: AllowedValuesStyle = .auto,
    allowedValueLabels: [String]? = nil,
    keyMetavar: String? = nil,
    valueMetavar: String? = nil,
    keyValueHelp: KeyValueHelp? = nil,
    examples: [CLIExample]? = nil,
    isHidden: Bool = false
  ) throws(VivaceError) {
    try addFlagDescriptor(
      Flag(
        name: name,
        short: short,
        brief: brief,
        description: description,
        valueType: .keyValueList,
        required: required,
        persistent: persistent,
        env: env,
        allowedValues: allowedValues,
        allowedKeys: allowedKeys,
        valueHint: valueHint,
        allowedValuesStyle: allowedValuesStyle,
        allowedValueLabels: allowedValueLabels,
        keyMetavar: keyMetavar,
        valueMetavar: valueMetavar,
        keyValueHelp: keyValueHelp,
        examples: examples,
        isHidden: isHidden
      )
    )
  }

  // MARK: - Freeze & Resolution

  /// Binds subcommand aliases and marks the entire command tree immutable to structural mutations.
  public func freeze() throws(VivaceError) {
    if isFrozen { return }
    try bindAliases()
    setFrozenRecursive()
  }

  /// Binds all child aliases into lookup tables recursively.
  public func bindAliases() throws(VivaceError) {
    subcommandAliases.removeAll(keepingCapacity: true)
    for sub in subcommands {
      for alias in sub.aliases {
        if subcommandAliases[alias] != nil {
          throw .duplicateAlias
        }
        subcommandAliases[alias] = sub
      }
      try sub.bindAliases()
    }
  }

  private func setFrozenRecursive() {
    isFrozen = true
    for sub in subcommands {
      sub.setFrozenRecursive()
    }
  }

  /// Returns `true` when this command has any user-visible options (`--help` is always present).
  public func hasAnyOptions() -> Bool {
    true
  }

  /// Resolves a direct subcommand by name or bound alias.
  public func findSubcommand(_ token: String) -> Command? {
    if let direct = subcommandByName[token] { return direct }
    return subcommandAliases[token]
  }

  /// Resolves a long flag across local and inherited persistent scope.
  public func resolveFlag(byName name: String) -> FlagLookup? {
    var current: Command? = self
    while let cmd = current {
      if let index = cmd.flagByName[name] {
        let flag = cmd.flags[index]
        if cmd === self || flag.persistent {
          return FlagLookup(command: cmd, index: index)
        }
      }
      current = cmd.parent
    }
    return nil
  }

  /// Resolves a short flag across local and inherited persistent scope.
  public func resolveFlag(byShort short: Character) -> FlagLookup? {
    var current: Command? = self
    while let cmd = current {
      if let index = cmd.flagByShort[short] {
        let flag = cmd.flags[index]
        if cmd === self || flag.persistent {
          return FlagLookup(command: cmd, index: index)
        }
      }
      current = cmd.parent
    }
    return nil
  }

  /// Resolves a short flag registered on this command only.
  public func resolveLocalFlag(byShort short: Character) -> FlagLookup? {
    guard let index = flagByShort[short] else { return nil }
    return FlagLookup(command: self, index: index)
  }

  /// Returns the root command of this tree.
  public var rootCommand: Command {
    var node = self
    while let parent = node.parent {
      node = parent
    }
    return node
  }

  /// Collects the command ancestry from root to `self`.
  public func collectAncestorPath() -> [Command] {
    var reversed: [Command] = []
    var current: Command? = self
    while let cmd = current {
      reversed.append(cmd)
      current = cmd.parent
    }
    return reversed.reversed()
  }

  /// Returns the environment variable name `flag` reads, or `nil` when it has none.
  public func envName(for flag: Flag) -> String? {
    switch flag.env {
    case .none:
      return nil
    case .named(let name):
      return name
    case .derived:
      return deriveEnvName(prefix: rootCommand.envPrefix, flagName: flag.name)
    }
  }

  private func deriveEnvName(prefix: String, flagName: String) -> String {
    let combined = prefix.isEmpty ? flagName : "\(prefix)_\(flagName)"
    var out = ""
    out.reserveCapacity(combined.utf8.count)
    for byte in combined.utf8 {
      if byte == UInt8(ascii: "-") {
        out.append("_")
      } else if byte >= UInt8(ascii: "a") && byte <= UInt8(ascii: "z") {
        out.append(Character(UnicodeScalar(byte - 32)))
      } else {
        out.append(Character(UnicodeScalar(byte)))
      }
    }
    return out
  }
}
