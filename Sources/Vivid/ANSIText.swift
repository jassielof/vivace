/// Returns a copy of `text` without recognized ANSI control sequences.
public func stripANSI(_ text: String) -> String {
  let bytes = Array(text.utf8)
  var out: [UInt8] = []
  out.reserveCapacity(bytes.count)

  var index = 0
  while index < bytes.count {
    let sequenceLength = ANSI.sequenceLength(bytes, from: index)
    if sequenceLength != 0 {
      index += sequenceLength
      continue
    }

    let unit = displayUnitAt(bytes, index: index)
    out.append(contentsOf: bytes[index..<(index + unit.length)])
    index += unit.length
  }

  return String(decoding: out, as: UTF8.self)
}

/// Returns at most `cells` visible terminal cells from the first line of `text`.
public func cutANSI(_ text: String, cells: Int) -> String {
  let bytes = Array(text.utf8)
  var out: [UInt8] = []
  out.reserveCapacity(bytes.count)

  var index = 0
  var used = 0
  var wroteSequence = false
  var didCut = false

  while index < bytes.count {
    let sequenceLength = ANSI.sequenceLength(bytes, from: index)
    if sequenceLength != 0 {
      out.append(contentsOf: bytes[index..<(index + sequenceLength)])
      wroteSequence = true
      index += sequenceLength
      continue
    }

    let unit = displayUnitAt(bytes, index: index)
    if bytes[index] == UInt8(ascii: "\n") || used + unit.displayWidth > cells {
      didCut = true
      break
    }

    out.append(contentsOf: bytes[index..<(index + unit.length)])
    used += unit.displayWidth
    index += unit.length
  }

  if didCut && wroteSequence {
    out.append(contentsOf: ANSI.reset.utf8)
  }

  return String(decoding: out, as: UTF8.self)
}

/// Cuts text to `cells` and appends `ellipsis` when content was omitted.
public func truncateANSI(_ text: String, cells: Int, ellipsis: String = "…") -> String {
  if ansiDisplayWidth(text) <= cells && !text.contains("\n") {
    return text
  }
  let ellipsisWidth = utf8DisplayWidth(ellipsis)
  if ellipsisWidth >= cells {
    return cutANSI(ellipsis, cells: cells)
  }
  let prefix = cutANSI(text, cells: cells - ellipsisWidth)
  return prefix + ellipsis
}

/// Splits `text` into lines while ensuring active SGR styles and OSC 8 hyperlinks are closed
/// at each line end and re-opened on the next line so styles never bleed across columns.
public func normalizeANSILines(_ text: String) -> [String] {
  guard text.utf8.contains(0x1B) else {
    return text.split(separator: "\n", omittingEmptySubsequences: false).map(String.init)
  }

  let bytes = Array(text.utf8)
  var lines: [String] = []
  var current: [UInt8] = []
  var activeSGR: [String] = []
  var activeOSC8: String?
  var index = 0

  while index < bytes.count {
    let byte = bytes[index]
    if byte == UInt8(ascii: "\n") {
      if !activeSGR.isEmpty {
        current.append(contentsOf: ANSI.reset.utf8)
      }
      if activeOSC8 != nil {
        current.append(contentsOf: ANSI.osc8Close.utf8)
      }
      lines.append(String(decoding: current, as: UTF8.self))
      current.removeAll(keepingCapacity: true)
      if let osc8 = activeOSC8 {
        current.append(contentsOf: osc8.utf8)
      }
      for sgr in activeSGR {
        current.append(contentsOf: sgr.utf8)
      }
      index += 1
      continue
    }

    if byte == 0x1B {
      let length = ANSI.sequenceLength(bytes, from: index)
      if length > 0 {
        let slice = bytes[index..<(index + length)]
        current.append(contentsOf: slice)
        let seq = String(decoding: slice, as: UTF8.self)
        updateANSIState(seq, activeSGR: &activeSGR, activeOSC8: &activeOSC8)
        index += length
        continue
      }
    }

    current.append(byte)
    index += 1
  }

  lines.append(String(decoding: current, as: UTF8.self))
  return lines
}

private func updateANSIState(
  _ sequence: String,
  activeSGR: inout [String],
  activeOSC8: inout String?
) {
  if sequence.hasPrefix("\u{1B}[") && sequence.hasSuffix("m") {
    let params = sequence.dropFirst(2).dropLast()
    if params.isEmpty || params == "0" {
      activeSGR.removeAll(keepingCapacity: true)
      return
    }
    let parts = params.split(separator: ";", omittingEmptySubsequences: false)
    if let first = parts.first, first == "0" || first.isEmpty {
      activeSGR.removeAll(keepingCapacity: true)
    }
    activeSGR.append(sequence)
    return
  }

  if sequence.hasPrefix("\u{1B}]8;") {
    let isTerminatedByBEL = sequence.hasSuffix("\u{07}")
    let bodyEnd =
      isTerminatedByBEL
      ? sequence.index(before: sequence.endIndex)
      : sequence.index(sequence.endIndex, offsetBy: -2)
    let body = sequence[sequence.index(sequence.startIndex, offsetBy: 4)..<bodyEnd]
    if let semi = body.firstIndex(of: ";") {
      let url = body[body.index(after: semi)...]
      activeOSC8 = url.isEmpty ? nil : sequence
    }
  }
}
