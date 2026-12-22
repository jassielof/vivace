/// Errors thrown by Vivid styling, layout, and component APIs.
public enum VividError: Error, Equatable, Sendable {
  case invalidColor
  case noColorStops
  case indentExceedsWidth
  case outOfBounds
  case inputContainsANSI
  case tableColumnCountMismatch
}
