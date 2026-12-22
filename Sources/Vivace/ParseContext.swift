/// Stored value for a parsed command-line flag.
public enum FlagValue: Sendable, Equatable {
  case bool(Bool)
  case string(String)
  case int(Int64)
  case float(Double)
  case stringList([String])
  case keyValueList([KeyValuePair])
  case enumValue(String)
}

/// Parsed argument context exposed to command hooks and callers.
public final class ParseContext {
  public let command: Command
  public var flags: [String: FlagValue] = [:]
  /// Flag names explicitly present in argv, excluding defaults and environment values.
  public var providedFlags: Set<String> = []
  public var positionals: [String] = []
  public var rawPositionalsAfterTerminator: [String] = []
  /// Set when the user passes `--help` or `help <cmd>`.
  public var helpRequested: Bool = false
  /// Set when the user passes `-h`.
  public var shortHelpRequested: Bool = false
  /// Set when the user passes `--version` or `-V` on the root command.
  public var versionRequested: Bool = false

  public init(command: Command) {
    self.command = command
  }

  /// Returns whether a flag was parsed or defaulted and stored.
  public func hasFlag(_ name: String) -> Bool {
    flags[name] != nil
  }

  /// Returns whether argv explicitly supplied a flag.
  public func wasFlagProvided(_ name: String) -> Bool {
    providedFlags.contains(name)
  }

  public func boolFlag(_ name: String) -> Bool? {
    guard case .bool(let value) = flags[name] else { return nil }
    return value
  }

  public func stringFlag(_ name: String) -> String? {
    guard case .string(let value) = flags[name] else { return nil }
    return value
  }

  public func intFlag(_ name: String) -> Int64? {
    guard case .int(let value) = flags[name] else { return nil }
    return value
  }

  public func floatFlag(_ name: String) -> Double? {
    guard case .float(let value) = flags[name] else { return nil }
    return value
  }

  public func enumFlag<E: RawRepresentable>(_ type: E.Type, _ name: String) -> E?
  where E.RawValue == String {
    guard case .enumValue(let raw) = flags[name] else { return nil }
    return E(rawValue: raw)
  }

  public func stringListFlag(_ name: String) -> [String]? {
    guard case .stringList(let values) = flags[name] else { return nil }
    return values
  }

  public func keyValueFlag(_ name: String) -> [KeyValuePair]? {
    guard case .keyValueList(let values) = flags[name] else { return nil }
    return values
  }

  public func positional(_ index: Int) -> String? {
    guard index >= 0 && index < positionals.count else { return nil }
    return positionals[index]
  }

  /// Parses the positional argument at `index` as any `LosslessStringConvertible` type.
  public func positional<T: LosslessStringConvertible>(_ index: Int, as type: T.Type = T.self) -> T?
  {
    guard let raw = positional(index) else { return nil }
    return T(raw)
  }

  /// Returns the stored value for `name` or throws `VivaceError.missingRequiredFlag`.
  public func requireFlag(_ name: String) throws(VivaceError) -> FlagValue {
    guard let value = flags[name] else {
      throw .missingRequiredFlag
    }
    return value
  }

  /// Extracts parsed flags and positionals into any `Decodable` struct.
  ///
  /// Property names in `camelCase` or `snake_case` are matched against `kebab-case` flag names
  /// and declared positional names. A property named `positionals` of type `[String]` receives
  /// `self.positionals`.
  public func extract<T: Decodable>(_ type: T.Type = T.self) throws -> T {
    let decoder = ContextDecoder(context: self)
    return try T(from: decoder)
  }
}

// MARK: - Decodable Extraction

private struct ContextDecoder: Decoder {
  let context: ParseContext
  var codingPath: [any CodingKey] = []
  var userInfo: [CodingUserInfoKey: Any] = [:]

  func container<Key: CodingKey>(keyedBy type: Key.Type) throws -> KeyedDecodingContainer<Key> {
    KeyedDecodingContainer(ContextKeyedContainer(context: context, codingPath: codingPath))
  }

  func unkeyedContainer() throws -> any UnkeyedDecodingContainer {
    throw DecodingError.typeMismatch(
      [String].self,
      DecodingError.Context(
        codingPath: codingPath, debugDescription: "Top-level unkeyed extraction is not supported")
    )
  }

  func singleValueContainer() throws -> any SingleValueDecodingContainer {
    throw DecodingError.typeMismatch(
      String.self,
      DecodingError.Context(
        codingPath: codingPath,
        debugDescription: "Top-level single-value extraction is not supported")
    )
  }
}

private struct ContextKeyedContainer<Key: CodingKey>: KeyedDecodingContainerProtocol {
  let context: ParseContext
  let codingPath: [any CodingKey]

  var allKeys: [Key] {
    var keys = context.flags.keys.compactMap(Key.init(stringValue:))
    for pos in context.command.positionals {
      if let posKey = Key(stringValue: pos.name) {
        keys.append(posKey)
      }
    }
    if let posKey = Key(stringValue: "positionals") {
      keys.append(posKey)
    }
    return keys
  }

  func contains(_ key: Key) -> Bool {
    if key.stringValue == "positionals" { return true }
    if resolveFlagValue(for: key.stringValue) != nil { return true }
    return resolvePositional(for: key.stringValue) != nil
  }

  func decodeNil(forKey key: Key) throws -> Bool {
    if key.stringValue == "positionals" { return false }
    if resolveFlagValue(for: key.stringValue) != nil { return false }
    if resolvePositional(for: key.stringValue) != nil { return false }
    return true
  }

  func decode(_ type: Bool.Type, forKey key: Key) throws -> Bool {
    if let value = resolveFlagValue(for: key.stringValue) {
      guard case .bool(let flagBool) = value else { throw VivaceError.missingRequiredFlag }
      return flagBool
    }
    if case .single(let raw) = resolvePositional(for: key.stringValue), let parsed = Bool(raw) {
      return parsed
    }
    throw VivaceError.missingRequiredFlag
  }

  func decode(_ type: String.Type, forKey key: Key) throws -> String {
    if let value = resolveFlagValue(for: key.stringValue) {
      switch value {
      case .string(let s), .enumValue(let s):
        return s
      default:
        throw VivaceError.missingRequiredFlag
      }
    }
    if case .single(let raw) = resolvePositional(for: key.stringValue) {
      return raw
    }
    throw VivaceError.missingRequiredPositional
  }

  func decode(_ type: Double.Type, forKey key: Key) throws -> Double {
    if let value = resolveFlagValue(for: key.stringValue) {
      guard case .float(let d) = value else { throw VivaceError.missingRequiredFlag }
      return d
    }
    if case .single(let raw) = resolvePositional(for: key.stringValue), let parsed = Double(raw) {
      return parsed
    }
    throw VivaceError.missingRequiredFlag
  }

  func decode(_ type: Float.Type, forKey key: Key) throws -> Float {
    Float(try decode(Double.self, forKey: key))
  }

  func decode(_ type: Int.Type, forKey key: Key) throws -> Int {
    if let value = resolveFlagValue(for: key.stringValue) {
      guard case .int(let i) = value else { throw VivaceError.missingRequiredFlag }
      return Int(i)
    }
    if case .single(let raw) = resolvePositional(for: key.stringValue), let parsed = Int(raw) {
      return parsed
    }
    throw VivaceError.missingRequiredFlag
  }

  func decode(_ type: Int8.Type, forKey key: Key) throws -> Int8 {
    Int8(try decode(Int64.self, forKey: key))
  }

  func decode(_ type: Int16.Type, forKey key: Key) throws -> Int16 {
    Int16(try decode(Int64.self, forKey: key))
  }

  func decode(_ type: Int32.Type, forKey key: Key) throws -> Int32 {
    Int32(try decode(Int64.self, forKey: key))
  }

  func decode(_ type: Int64.Type, forKey key: Key) throws -> Int64 {
    if let value = resolveFlagValue(for: key.stringValue) {
      guard case .int(let i) = value else { throw VivaceError.missingRequiredFlag }
      return i
    }
    if case .single(let raw) = resolvePositional(for: key.stringValue), let parsed = Int64(raw) {
      return parsed
    }
    throw VivaceError.missingRequiredFlag
  }

  func decode(_ type: UInt.Type, forKey key: Key) throws -> UInt {
    UInt(try decode(Int64.self, forKey: key))
  }

  func decode(_ type: UInt8.Type, forKey key: Key) throws -> UInt8 {
    UInt8(try decode(Int64.self, forKey: key))
  }

  func decode(_ type: UInt16.Type, forKey key: Key) throws -> UInt16 {
    UInt16(try decode(Int64.self, forKey: key))
  }

  func decode(_ type: UInt32.Type, forKey key: Key) throws -> UInt32 {
    UInt32(try decode(Int64.self, forKey: key))
  }

  func decode(_ type: UInt64.Type, forKey key: Key) throws -> UInt64 {
    UInt64(try decode(Int64.self, forKey: key))
  }

  func decode<T: Decodable>(_ type: T.Type, forKey key: Key) throws -> T {
    if key.stringValue == "positionals", let result = context.positionals as? T {
      return result
    }
    if let value = resolveFlagValue(for: key.stringValue) {
      if type == [String].self, case .stringList(let list) = value, let result = list as? T {
        return result
      }
      if type == [KeyValuePair].self, case .keyValueList(let list) = value,
        let result = list as? T
      {
        return result
      }
      let singleDecoder = FlagValueDecoder(value: value, codingPath: codingPath + [key])
      return try T(from: singleDecoder)
    }
    if let pos = resolvePositional(for: key.stringValue) {
      switch pos {
      case .variadic(let items):
        if type == [String].self, let result = items as? T {
          return result
        }
      case .single(let raw):
        let singleDecoder = FlagValueDecoder(value: .string(raw), codingPath: codingPath + [key])
        return try T(from: singleDecoder)
      }
    }
    throw VivaceError.missingRequiredFlag
  }

  func decodeIfPresent(_ type: Bool.Type, forKey key: Key) throws -> Bool? {
    if case .bool(let value) = resolveFlagValue(for: key.stringValue) { return value }
    if case .single(let raw) = resolvePositional(for: key.stringValue) { return Bool(raw) }
    return nil
  }

  func decodeIfPresent(_ type: String.Type, forKey key: Key) throws -> String? {
    switch resolveFlagValue(for: key.stringValue) {
    case .string(let value), .enumValue(let value):
      return value
    default:
      if case .single(let raw) = resolvePositional(for: key.stringValue) { return raw }
      return nil
    }
  }

  func decodeIfPresent(_ type: Double.Type, forKey key: Key) throws -> Double? {
    if case .float(let value) = resolveFlagValue(for: key.stringValue) { return value }
    if case .single(let raw) = resolvePositional(for: key.stringValue) { return Double(raw) }
    return nil
  }

  func decodeIfPresent(_ type: Int64.Type, forKey key: Key) throws -> Int64? {
    if case .int(let value) = resolveFlagValue(for: key.stringValue) { return value }
    if case .single(let raw) = resolvePositional(for: key.stringValue) { return Int64(raw) }
    return nil
  }

  func decodeIfPresent(_ type: Int.Type, forKey key: Key) throws -> Int? {
    if case .int(let value) = resolveFlagValue(for: key.stringValue) { return Int(value) }
    if case .single(let raw) = resolvePositional(for: key.stringValue) { return Int(raw) }
    return nil
  }

  func decodeIfPresent<T: Decodable>(_ type: T.Type, forKey key: Key) throws -> T? {
    if key.stringValue == "positionals", let result = context.positionals as? T {
      return result
    }
    if let value = resolveFlagValue(for: key.stringValue) {
      if type == [String].self, case .stringList(let list) = value, let result = list as? T {
        return result
      }
      if type == [KeyValuePair].self, case .keyValueList(let list) = value,
        let result = list as? T
      {
        return result
      }
      let singleDecoder = FlagValueDecoder(value: value, codingPath: codingPath + [key])
      return try T(from: singleDecoder)
    }
    if let pos = resolvePositional(for: key.stringValue) {
      switch pos {
      case .variadic(let items):
        if type == [String].self, let result = items as? T { return result }
      case .single(let raw):
        let singleDecoder = FlagValueDecoder(value: .string(raw), codingPath: codingPath + [key])
        return try T(from: singleDecoder)
      }
    }
    return nil
  }

  func nestedContainer<NestedKey: CodingKey>(
    keyedBy type: NestedKey.Type,
    forKey key: Key
  ) throws -> KeyedDecodingContainer<NestedKey> {
    throw DecodingError.typeMismatch(
      NestedKey.self,
      DecodingError.Context(
        codingPath: codingPath + [key], debugDescription: "Nested containers are not supported")
    )
  }

  func nestedUnkeyedContainer(forKey key: Key) throws -> any UnkeyedDecodingContainer {
    throw DecodingError.typeMismatch(
      [String].self,
      DecodingError.Context(
        codingPath: codingPath + [key],
        debugDescription: "Nested unkeyed containers are not supported")
    )
  }

  func superDecoder() throws -> any Decoder {
    ContextDecoder(context: context, codingPath: codingPath)
  }

  func superDecoder(forKey key: Key) throws -> any Decoder {
    ContextDecoder(context: context, codingPath: codingPath + [key])
  }

  private func requireFlag(for key: Key) throws -> FlagValue {
    guard let value = resolveFlagValue(for: key.stringValue) else {
      throw VivaceError.missingRequiredFlag
    }
    return value
  }

  private enum ResolvedPositional {
    case single(String)
    case variadic([String])
  }

  private func resolvePositional(for propertyName: String) -> ResolvedPositional? {
    let kebabFromSnake = propertyName.replacingOccurrences(of: "_", with: "-")
    let kebabFromCamel = camelToKebab(propertyName)

    for (index, pos) in context.command.positionals.enumerated() {
      if pos.name == propertyName || pos.name == kebabFromSnake || pos.name == kebabFromCamel {
        if pos.variadic {
          if index < context.positionals.count {
            return .variadic(Array(context.positionals[index...]))
          }
          return .variadic([])
        }
        guard index < context.positionals.count else { return nil }
        return .single(context.positionals[index])
      }
    }
    return nil
  }

  private func resolveFlagValue(for propertyName: String) -> FlagValue? {
    if let exact = context.flags[propertyName] {
      return exact
    }
    let kebabFromSnake = propertyName.replacingOccurrences(of: "_", with: "-")
    if let snakeMatch = context.flags[kebabFromSnake] {
      return snakeMatch
    }
    let kebabFromCamel = camelToKebab(propertyName)
    if let camelMatch = context.flags[kebabFromCamel] {
      return camelMatch
    }
    return nil
  }
}

private struct FlagValueDecoder: Decoder, SingleValueDecodingContainer {
  let value: FlagValue
  let codingPath: [any CodingKey]
  var userInfo: [CodingUserInfoKey: Any] = [:]

  func container<Key: CodingKey>(keyedBy type: Key.Type) throws -> KeyedDecodingContainer<Key> {
    throw DecodingError.typeMismatch(
      Key.self,
      DecodingError.Context(
        codingPath: codingPath, debugDescription: "Flag value is not a keyed container")
    )
  }

  func unkeyedContainer() throws -> any UnkeyedDecodingContainer {
    throw DecodingError.typeMismatch(
      [String].self,
      DecodingError.Context(
        codingPath: codingPath, debugDescription: "Flag value is not an unkeyed container")
    )
  }

  func singleValueContainer() throws -> any SingleValueDecodingContainer {
    self
  }

  func decodeNil() -> Bool { false }

  func decode(_ type: Bool.Type) throws -> Bool {
    guard case .bool(let v) = value else { throw VivaceError.missingRequiredFlag }
    return v
  }

  func decode(_ type: String.Type) throws -> String {
    switch value {
    case .string(let v), .enumValue(let v):
      return v
    default:
      throw VivaceError.missingRequiredFlag
    }
  }

  func decode(_ type: Double.Type) throws -> Double {
    guard case .float(let v) = value else { throw VivaceError.missingRequiredFlag }
    return v
  }

  func decode(_ type: Float.Type) throws -> Float {
    Float(try decode(Double.self))
  }

  func decode(_ type: Int.Type) throws -> Int {
    guard case .int(let v) = value else { throw VivaceError.missingRequiredFlag }
    return Int(v)
  }

  func decode(_ type: Int8.Type) throws -> Int8 { Int8(try decode(Int64.self)) }
  func decode(_ type: Int16.Type) throws -> Int16 { Int16(try decode(Int64.self)) }
  func decode(_ type: Int32.Type) throws -> Int32 { Int32(try decode(Int64.self)) }

  func decode(_ type: Int64.Type) throws -> Int64 {
    guard case .int(let v) = value else { throw VivaceError.missingRequiredFlag }
    return v
  }

  func decode(_ type: UInt.Type) throws -> UInt { UInt(try decode(Int64.self)) }
  func decode(_ type: UInt8.Type) throws -> UInt8 { UInt8(try decode(Int64.self)) }
  func decode(_ type: UInt16.Type) throws -> UInt16 { UInt16(try decode(Int64.self)) }
  func decode(_ type: UInt32.Type) throws -> UInt32 { UInt32(try decode(Int64.self)) }
  func decode(_ type: UInt64.Type) throws -> UInt64 { UInt64(try decode(Int64.self)) }

  func decode<T: Decodable>(_ type: T.Type) throws -> T {
    try T(from: self)
  }
}

private func camelToKebab(_ name: String) -> String {
  var out = ""
  out.reserveCapacity(name.utf8.count + 4)
  var previousWasLowerOrDigit = false

  for scalar in name.unicodeScalars {
    let isUpper = scalar.value >= 0x41 && scalar.value <= 0x5A
    let isLowerOrDigit =
      (scalar.value >= 0x61 && scalar.value <= 0x7A)
      || (scalar.value >= 0x30 && scalar.value <= 0x39)
    if isUpper {
      if previousWasLowerOrDigit {
        out.append("-")
      }
      out.append(Character(UnicodeScalar(scalar.value + 32)!))
      previousWasLowerOrDigit = false
    } else if scalar == "_" {
      out.append("-")
      previousWasLowerOrDigit = false
    } else {
      out.unicodeScalars.append(scalar)
      previousWasLowerOrDigit = isLowerOrDigit
    }
  }

  return out
}
