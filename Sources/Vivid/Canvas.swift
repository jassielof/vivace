/// A cell-addressed terminal drawing surface.
public struct Canvas: Sendable, Equatable {
  public let width: Int
  public let height: Int
  private var cells: [String?]

  /// Creates a blank canvas with the requested dimensions.
  public init(width: Int, height: Int) {
    self.width = max(0, width)
    self.height = max(0, height)
    self.cells = Array(repeating: nil, count: self.width * self.height)
  }

  /// Sets a cell value when `(x, y)` lies inside the canvas.
  public mutating func set(x: Int, y: Int, _ value: String) throws(VividError) {
    guard x >= 0, y >= 0, x < width, y < height else {
      throw .outOfBounds
    }
    cells[y * width + x] = value
  }

  /// Removes all drawn cells.
  public mutating func clear() {
    for index in cells.indices {
      cells[index] = nil
    }
  }

  /// Renders the canvas as newline-delimited terminal text.
  public func render() -> String {
    var rows: [String] = []
    rows.reserveCapacity(height)
    for y in 0..<height {
      var row = ""
      for x in 0..<width {
        row.append(cells[y * width + x] ?? " ")
      }
      rows.append(row)
    }
    return rows.joined(separator: "\n")
  }
}
