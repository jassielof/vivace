/// Errors surfaced by Vivace configuration, parsing, and documentation APIs.
public enum VivaceError: Error, Equatable, Sendable {
  // Parse errors
  case unknownFlag
  case unknownCommand
  case missingFlagValue
  case missingRequiredFlag
  case missingRequiredPositional
  case tooManyPositionals
  case invalidInt
  case invalidFloat
  case invalidBool
  case invalidEnumValue
  case keyValueMissingEquals
  case keyValueEmptyKey
  case keyValueEmptyValue
  case invalidAllowedKey
  case invalidAllowedValue
  case unexpectedValueForBool
  case mutuallyExclusiveFlags

  // Configuration and I/O errors
  case duplicateFlag
  case duplicateShortFlag
  case duplicateAlias
  case multipleVariadicPositionals
  case variadicMustBeLast
  case invalidFlagConfiguration
  case frozenCommand
  case pathAlreadyExists

  /// Reports whether this error represents a user-facing parse failure that can produce a diagnostic.
  public var isParseError: Bool {
    switch self {
    case .unknownFlag, .unknownCommand, .missingFlagValue, .missingRequiredFlag,
      .missingRequiredPositional, .tooManyPositionals, .invalidInt, .invalidFloat,
      .invalidBool, .invalidEnumValue, .keyValueMissingEquals, .keyValueEmptyKey,
      .keyValueEmptyValue, .invalidAllowedKey, .invalidAllowedValue,
      .unexpectedValueForBool, .mutuallyExclusiveFlags:
      return true
    case .duplicateFlag, .duplicateShortFlag, .duplicateAlias,
      .multipleVariadicPositionals, .variadicMustBeLast, .invalidFlagConfiguration,
      .frozenCommand, .pathAlreadyExists:
      return false
    }
  }
}
