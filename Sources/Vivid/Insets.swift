/// Four non-negative terminal-cell offsets.
public struct Insets: Sendable, Equatable, Hashable {
  public var top: Int
  public var right: Int
  public var bottom: Int
  public var left: Int

  public init(top: Int = 0, right: Int = 0, bottom: Int = 0, left: Int = 0) {
    self.top = top
    self.right = right
    self.bottom = bottom
    self.left = left
  }

  public static let zero = Insets()

  /// Creates equal offsets on every edge.
  public static func all(_ value: Int) -> Insets {
    Insets(top: value, right: value, bottom: value, left: value)
  }

  /// Creates vertical and horizontal offsets.
  public static func symmetric(vertical: Int, horizontal: Int) -> Insets {
    Insets(top: vertical, right: horizontal, bottom: vertical, left: horizontal)
  }

  /// Creates equal left and right offsets with zero top and bottom.
  public static func horizontal(_ value: Int) -> Insets {
    Insets(top: 0, right: value, bottom: 0, left: value)
  }

  /// Creates equal top and bottom offsets with zero left and right.
  public static func vertical(_ value: Int) -> Insets {
    Insets(top: value, right: 0, bottom: value, left: 0)
  }

  /// Total horizontal offset (`left + right`).
  public var horizontal: Int { left + right }

  /// Total vertical offset (`top + bottom`).
  public var vertical: Int { top + bottom }
}
