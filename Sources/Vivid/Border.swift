/// Glyphs used to frame a rendered block or table grid.
public struct Border: Sendable, Equatable, Hashable {
  public var top: String
  public var right: String
  public var bottom: String
  public var left: String
  public var topLeft: String
  public var topRight: String
  public var bottomRight: String
  public var bottomLeft: String
  public var middleLeft: String
  public var middleRight: String
  public var middle: String
  public var middleTop: String
  public var middleBottom: String

  public init(
    top: String = "",
    right: String = "",
    bottom: String = "",
    left: String = "",
    topLeft: String = "",
    topRight: String = "",
    bottomRight: String = "",
    bottomLeft: String = "",
    middleLeft: String = "",
    middleRight: String = "",
    middle: String = "",
    middleTop: String = "",
    middleBottom: String = ""
  ) {
    self.top = top
    self.right = right
    self.bottom = bottom
    self.left = left
    self.topLeft = topLeft
    self.topRight = topRight
    self.bottomRight = bottomRight
    self.bottomLeft = bottomLeft
    self.middleLeft = middleLeft
    self.middleRight = middleRight
    self.middle = middle
    self.middleTop = middleTop
    self.middleBottom = middleBottom
  }

  /// A light box-drawing border.
  public static let normal = Border(
    top: "─",
    right: "│",
    bottom: "─",
    left: "│",
    topLeft: "┌",
    topRight: "┐",
    bottomRight: "┘",
    bottomLeft: "└",
    middleLeft: "├",
    middleRight: "┤",
    middle: "┼",
    middleTop: "┬",
    middleBottom: "┴"
  )

  /// A light border with rounded corners.
  public static let rounded = Border(
    top: "─",
    right: "│",
    bottom: "─",
    left: "│",
    topLeft: "╭",
    topRight: "╮",
    bottomRight: "╯",
    bottomLeft: "╰",
    middleLeft: "├",
    middleRight: "┤",
    middle: "┼",
    middleTop: "┬",
    middleBottom: "┴"
  )

  /// A solid block border.
  public static let block = Border(
    top: "█",
    right: "█",
    bottom: "█",
    left: "█",
    topLeft: "█",
    topRight: "█",
    bottomRight: "█",
    bottomLeft: "█",
    middleLeft: "█",
    middleRight: "█",
    middle: "█",
    middleTop: "█",
    middleBottom: "█"
  )

  /// A half-block border that sits outside the frame.
  public static let outerHalfBlock = Border(
    top: "▀",
    right: "▐",
    bottom: "▄",
    left: "▌",
    topLeft: "▛",
    topRight: "▜",
    bottomRight: "▟",
    bottomLeft: "▙"
  )

  /// A half-block border that sits inside the frame.
  public static let innerHalfBlock = Border(
    top: "▄",
    right: "▌",
    bottom: "▀",
    left: "▐",
    topLeft: "▗",
    topRight: "▖",
    bottomRight: "▘",
    bottomLeft: "▝"
  )

  /// A heavy box-drawing border.
  public static let thick = Border(
    top: "━",
    right: "┃",
    bottom: "━",
    left: "┃",
    topLeft: "┏",
    topRight: "┓",
    bottomRight: "┛",
    bottomLeft: "┗",
    middleLeft: "┣",
    middleRight: "┫",
    middle: "╋",
    middleTop: "┳",
    middleBottom: "┻"
  )

  /// A double-line box-drawing border.
  public static let double = Border(
    top: "═",
    right: "║",
    bottom: "═",
    left: "║",
    topLeft: "╔",
    topRight: "╗",
    bottomRight: "╝",
    bottomLeft: "╚",
    middleLeft: "╠",
    middleRight: "╣",
    middle: "╬",
    middleTop: "╦",
    middleBottom: "╩"
  )

  /// A seven-bit-safe ASCII border.
  public static let ascii = Border(
    top: "-",
    right: "|",
    bottom: "-",
    left: "|",
    topLeft: "+",
    topRight: "+",
    bottomRight: "+",
    bottomLeft: "+",
    middleLeft: "+",
    middleRight: "+",
    middle: "+",
    middleTop: "+",
    middleBottom: "+"
  )

  /// The border convention used by Markdown tables.
  public static let markdown = Border(
    top: "-",
    right: "|",
    bottom: "-",
    left: "|",
    topLeft: "|",
    topRight: "|",
    bottomRight: "|",
    bottomLeft: "|",
    middleLeft: "|",
    middleRight: "|",
    middle: "|",
    middleTop: "|",
    middleBottom: "|"
  )

  /// A space-filling border that preserves geometry.
  public static let hidden = Border(
    top: " ",
    right: " ",
    bottom: " ",
    left: " ",
    topLeft: " ",
    topRight: " ",
    bottomRight: " ",
    bottomLeft: " ",
    middleLeft: " ",
    middleRight: " ",
    middle: " ",
    middleTop: " ",
    middleBottom: " "
  )
}
