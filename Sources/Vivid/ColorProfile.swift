import Foundation

/// Describes the color capability of an output terminal.
public enum ColorProfile: Sendable, Equatable, Hashable, CaseIterable {
  /// Text attributes are available, but colors are not.
  case ascii
  /// Neither text attributes nor colors should be emitted.
  case none
  case ansi16
  case ansi256
  case trueColor

  /// Detects a terminal color profile from environment variables and TTY state.
  ///
  /// Honors `NO_COLOR` (non-empty per https://no-color.org/), `FORCE_COLOR` (`0`/`1`/`2`/`3`/`true`/`false`),
  /// `CLICOLOR_FORCE`, `CLICOLOR=0`, non-TTY streams, `TERM=dumb`, `COLORTERM`, and `TERM`.
  public static func detect(
    environment: [String: String],
    isTTY: Bool,
    isWindows: Bool = {
      #if os(Windows)
        return true
      #else
        return false
      #endif
    }()
  ) -> ColorProfile {
    if let noColor = environment["NO_COLOR"], !noColor.isEmpty {
      return .none
    }

    let term = environment["TERM"]
    let colorterm = environment["COLORTERM"]

    if let forceColor = environment["FORCE_COLOR"], !forceColor.isEmpty {
      switch forceColor.lowercased() {
      case "0", "false":
        return .none
      case "1":
        return .ansi16
      case "2":
        return .ansi256
      case "3":
        return .trueColor
      default:
        let detected = fromEnvironment(term: term, colorterm: colorterm, isWindows: isWindows)
        return detected == .none ? .ansi16 : detected
      }
    }

    if let cliColorForce = environment["CLICOLOR_FORCE"], !cliColorForce.isEmpty,
      cliColorForce != "0"
    {
      let detected = fromEnvironment(term: term, colorterm: colorterm, isWindows: isWindows)
      return detected == .none ? .ansi16 : detected
    }

    if environment["CLICOLOR"] == "0" {
      return .none
    }

    if !isTTY || term == "dumb" {
      return .none
    }

    return fromEnvironment(term: term, colorterm: colorterm, isWindows: isWindows)
  }

  /// Chooses a profile for an interactive terminal from its `TERM` and `COLORTERM` values.
  public static func fromEnvironment(
    term: String?,
    colorterm: String?,
    isWindows: Bool = {
      #if os(Windows)
        return true
      #else
        return false
      #endif
    }()
  ) -> ColorProfile {
    if term == "dumb" {
      return .none
    }

    if let colorterm {
      let lower = colorterm.lowercased()
      if lower.contains("truecolor") || lower.contains("24bit") {
        return .trueColor
      }
    }

    if let term, term.contains("256color") {
      return .ansi256
    }

    return isWindows ? .trueColor : .ansi16
  }
}
