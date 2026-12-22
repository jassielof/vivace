/// A declarative building block applied to a `Command` inside `@CommandBuilder`.
public protocol CommandComponent {
  func apply(to command: Command) throws(VivaceError)
}

/// Result builder for declaring Vivace command trees cleanly in Swift.
@resultBuilder
public enum CommandBuilder {
  public static func buildBlock(_ components: [any CommandComponent]...) -> [any CommandComponent] {
    components.flatMap { $0 }
  }

  public static func buildExpression(_ component: any CommandComponent) -> [any CommandComponent] {
    [component]
  }

  public static func buildExpression(_ components: [any CommandComponent]) -> [any CommandComponent]
  {
    components
  }

  public static func buildOptional(_ component: [any CommandComponent]?) -> [any CommandComponent] {
    component ?? []
  }

  public static func buildEither(first component: [any CommandComponent]) -> [any CommandComponent]
  {
    component
  }

  public static func buildEither(second component: [any CommandComponent]) -> [any CommandComponent]
  {
    component
  }

  public static func buildArray(_ components: [[any CommandComponent]]) -> [any CommandComponent] {
    components.flatMap { $0 }
  }
}

/// Declares a nested subcommand inside a `@CommandBuilder` block.
public struct Subcommand: CommandComponent {
  private let name: String
  private let brief: String
  private let description: String
  private let group: String?
  private let aliases: [String]
  private let isHidden: Bool
  private let children: [any CommandComponent]

  public init(
    _ name: String,
    brief: String = "",
    description: String = "",
    group: String? = nil,
    aliases: [String] = [],
    isHidden: Bool = false,
    @CommandBuilder _ content: () -> [any CommandComponent] = { [] }
  ) {
    self.name = name
    self.brief = brief
    self.description = description
    self.group = group
    self.aliases = aliases
    self.isHidden = isHidden
    self.children = content()
  }

  public func apply(to command: Command) throws(VivaceError) {
    let sub = try command.addSubcommand(
      name: name,
      brief: brief,
      description: description,
      groupId: group,
      isHidden: isHidden
    )
    for alias in aliases {
      sub.addAlias(alias)
    }
    for component in children {
      try component.apply(to: sub)
    }
  }
}

/// Declares a positional argument inside a `@CommandBuilder` block.
public struct Argument: CommandComponent {
  private let positional: Positional

  public init(
    _ name: String,
    brief: String = "",
    description: String = "",
    required: Bool = false,
    variadic: Bool = false,
    allowedValues: [String]? = nil,
    allowedValuesStyle: AllowedValuesStyle = .auto,
    allowedValueLabels: [String]? = nil,
    allowedValueAliases: [AllowedValueAlias] = [],
    defaultHint: String = ""
  ) {
    self.positional = Positional(
      name: name,
      brief: brief,
      description: description,
      required: required,
      variadic: variadic,
      allowedValues: allowedValues,
      allowedValuesStyle: allowedValuesStyle,
      allowedValueLabels: allowedValueLabels,
      allowedValueAliases: allowedValueAliases,
      defaultHint: defaultHint
    )
  }

  public func apply(to command: Command) throws(VivaceError) {
    try command.addPositional(positional)
  }
}

/// Declares a boolean flag inside a `@CommandBuilder` block.
public struct Switch: CommandComponent {
  private let flag: Flag

  public init(
    _ name: String,
    short: Character? = nil,
    brief: String = "",
    description: String = "",
    persistent: Bool = false,
    negatable: Bool = false,
    env: EnvSource = .none,
    default defaultValue: Bool? = nil,
    isHidden: Bool = false
  ) {
    self.flag = Flag(
      name: name,
      short: short,
      brief: brief,
      description: description,
      valueType: .bool,
      persistent: persistent,
      negatable: negatable,
      env: env,
      defaultValue: defaultValue.map(DefaultValue.bool),
      isHidden: isHidden
    )
  }

  public func apply(to command: Command) throws(VivaceError) {
    try command.addFlagDescriptor(flag)
  }
}

/// Declares a value-taking option flag inside a `@CommandBuilder` block.
public struct Option: CommandComponent {
  private let flag: Flag

  /// Registers a string option flag.
  public init(
    _ name: String,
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
    isHidden: Bool = false
  ) {
    self.flag = Flag(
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
      isHidden: isHidden
    )
  }

  /// Registers a 64-bit integer option flag.
  public init(
    _ name: String,
    of type: Int64.Type,
    short: Character? = nil,
    brief: String = "",
    description: String = "",
    required: Bool = false,
    persistent: Bool = false,
    env: EnvSource = .none,
    default defaultValue: Int64? = nil,
    valueHint: String? = nil,
    isHidden: Bool = false
  ) {
    self.flag = Flag(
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
      isHidden: isHidden
    )
  }

  /// Registers an integer option flag.
  public init(
    _ name: String,
    of type: Int.Type,
    short: Character? = nil,
    brief: String = "",
    description: String = "",
    required: Bool = false,
    persistent: Bool = false,
    env: EnvSource = .none,
    default defaultValue: Int? = nil,
    valueHint: String? = nil,
    isHidden: Bool = false
  ) {
    self.init(
      name,
      of: Int64.self,
      short: short,
      brief: brief,
      description: description,
      required: required,
      persistent: persistent,
      env: env,
      default: defaultValue.map(Int64.init),
      valueHint: valueHint,
      isHidden: isHidden
    )
  }

  /// Registers a floating-point option flag.
  public init(
    _ name: String,
    of type: Double.Type,
    short: Character? = nil,
    brief: String = "",
    description: String = "",
    required: Bool = false,
    persistent: Bool = false,
    env: EnvSource = .none,
    default defaultValue: Double? = nil,
    valueHint: String? = nil,
    isHidden: Bool = false
  ) {
    self.flag = Flag(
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
      isHidden: isHidden
    )
  }

  /// Registers a repeatable string-list option flag.
  public init(
    _ name: String,
    of type: [String].Type,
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
    isHidden: Bool = false
  ) {
    self.flag = Flag(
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
      isHidden: isHidden
    )
  }

  /// Registers a repeatable `key=value` option flag.
  public init(
    _ name: String,
    of type: [KeyValuePair].Type,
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
    isHidden: Bool = false
  ) {
    self.flag = Flag(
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
      isHidden: isHidden
    )
  }

  /// Registers an enumerated option flag with a non-optional default value.
  ///
  /// Accepting a non-optional `E` prevents `.none` enum cases from resolving to `Optional.none`.
  public init<E: RawRepresentable & CaseIterable>(
    _ name: String,
    of type: E.Type,
    short: Character? = nil,
    brief: String = "",
    description: String = "",
    required: Bool = false,
    persistent: Bool = false,
    env: EnvSource = .none,
    default defaultValue: E,
    valueHint: String? = nil,
    allowedValuesStyle: AllowedValuesStyle = .auto,
    allowedValueLabels: [String]? = nil,
    isHidden: Bool = false
  ) where E.RawValue == String {
    self.flag = Flag(
      name: name,
      short: short,
      brief: brief,
      description: description,
      valueType: .enumValue,
      required: required,
      persistent: persistent,
      env: env,
      defaultValue: .enumValue(defaultValue.rawValue),
      allowedValues: E.allCases.map(\.rawValue),
      valueHint: valueHint,
      allowedValuesStyle: allowedValuesStyle,
      allowedValueLabels: allowedValueLabels,
      isHidden: isHidden
    )
  }

  /// Registers an enumerated option flag without a default value.
  public init<E: RawRepresentable & CaseIterable>(
    _ name: String,
    of type: E.Type,
    short: Character? = nil,
    brief: String = "",
    description: String = "",
    required: Bool = false,
    persistent: Bool = false,
    env: EnvSource = .none,
    valueHint: String? = nil,
    allowedValuesStyle: AllowedValuesStyle = .auto,
    allowedValueLabels: [String]? = nil,
    isHidden: Bool = false
  ) where E.RawValue == String {
    self.flag = Flag(
      name: name,
      short: short,
      brief: brief,
      description: description,
      valueType: .enumValue,
      required: required,
      persistent: persistent,
      env: env,
      allowedValues: E.allCases.map(\.rawValue),
      valueHint: valueHint,
      allowedValuesStyle: allowedValuesStyle,
      allowedValueLabels: allowedValueLabels,
      isHidden: isHidden
    )
  }

  public func apply(to command: Command) throws(VivaceError) {
    try command.addFlagDescriptor(flag)
  }
}

/// Declares a help output subcommand grouping bucket.
public struct Group: CommandComponent {
  private let id: String
  private let title: String

  public init(_ id: String, title: String) {
    self.id = id
    self.title = title
  }

  public func apply(to command: Command) throws(VivaceError) {
    command.addGroup(id: id, title: title)
  }
}

/// Declares one or more aliases for the enclosing command.
public struct Alias: CommandComponent {
  private let names: [String]

  public init(_ names: String...) {
    self.names = names
  }

  public func apply(to command: Command) throws(VivaceError) {
    for name in names {
      command.addAlias(name)
    }
  }
}

/// Declares a mutually exclusive group of flag names.
public struct Exclusive: CommandComponent {
  private let names: [String]

  public init(_ names: String...) {
    self.names = names
  }

  public func apply(to command: Command) throws(VivaceError) {
    command.addMutuallyExclusive(names)
  }
}

/// Declares a usage example attached to the enclosing command.
public struct Example: CommandComponent {
  private let example: CLIExample

  public init(_ command: String, description: String = "", content: String = "") {
    self.example = CLIExample(description: description, command: command, content: content)
  }

  public func apply(to command: Command) throws(VivaceError) {
    if command.examples != nil {
      command.examples?.append(example)
    } else {
      command.examples = [example]
    }
  }
}

/// Attaches a synchronous `run` hook to the enclosing command.
public struct Run: CommandComponent {
  private let handler: Hooks.Hook

  public init(_ handler: @escaping Hooks.Hook) {
    self.handler = handler
  }

  public func apply(to command: Command) throws(VivaceError) {
    command.hooks.run = handler
  }
}

/// Attaches an asynchronous `asyncRun` hook to the enclosing command.
public struct AsyncRun: CommandComponent {
  private let handler: Hooks.AsyncHook

  public init(_ handler: @escaping Hooks.AsyncHook) {
    self.handler = handler
  }

  public func apply(to command: Command) throws(VivaceError) {
    command.hooks.asyncRun = handler
  }
}

extension App {
  /// Builds an application declaratively using `@CommandBuilder`.
  public convenience init(
    _ options: AppOptions = AppOptions(),
    @CommandBuilder content: () -> [any CommandComponent]
  ) throws(VivaceError) {
    self.init(options)
    for component in content() {
      try component.apply(to: root)
    }
  }

  /// Builds an application declaratively using common root options and `@CommandBuilder`.
  public convenience init(
    _ name: String,
    brief: String = "",
    version: String? = nil,
    envPrefix: String = "",
    @CommandBuilder content: () -> [any CommandComponent]
  ) throws(VivaceError) {
    try self.init(
      AppOptions(name: name, brief: brief, version: version, envPrefix: envPrefix),
      content: content
    )
  }
}
