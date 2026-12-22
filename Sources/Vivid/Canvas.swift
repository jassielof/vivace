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

  /// Draws a layer over this canvas, clipping to the destination bounds.
  /// Unset cells are transparent. Explicit spaces erase underlying cells.
  /// Each stored string occupies one grid slot, as with `set(x:y:_:)`.
  public mutating func overlay(_ layer: Canvas, x: Int = 0, y: Int = 0) {
    guard x < width, y < height, x > -layer.width, y > -layer.height else { return }
    let sourceX = max(0, -x)
    let sourceY = max(0, -y)
    let targetX = max(0, x)
    let targetY = max(0, y)
    let columns = min(width - targetX, layer.width - sourceX)
    let rows = min(height - targetY, layer.height - sourceY)
    for row in 0..<rows {
      let source = (sourceY + row) * layer.width + sourceX
      let target = (targetY + row) * width + targetX
      for column in 0..<columns {
        if let value = layer.cells[source + column] {
          cells[target + column] = value
        }
      }
    }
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
