/// String suggestion helpers used for typo hints.
public enum Suggest {
  /// Returns the closest candidate to `needle` using Levenshtein edit distance.
  public static func closest(_ needle: String, in candidates: [String]) -> String? {
    guard !needle.isEmpty, !candidates.isEmpty else { return nil }

    var best: String?
    var bestScore = Int.max
    for candidate in candidates {
      let score = levenshtein(needle, candidate)
      if score < bestScore {
        bestScore = score
        best = candidate
      }
    }

    guard let match = best else { return nil }
    let length = needle.utf8.count
    let threshold = length <= 4 ? 1 : max(2, length / 3)
    return bestScore <= threshold ? match : nil
  }

  /// Computes Levenshtein edit distance over UTF-8 bytes.
  static func levenshtein(_ a: String, _ b: String) -> Int {
    let aBytes = Array(a.utf8)
    let bBytes = Array(b.utf8)
    if aBytes.isEmpty { return bBytes.count }
    if bBytes.isEmpty { return aBytes.count }

    var previous = Array(0...bBytes.count)
    var current = Array(repeating: 0, count: bBytes.count + 1)

    for i in 0..<aBytes.count {
      current[0] = i + 1
      for j in 0..<bBytes.count {
        let cost = aBytes[i] == bBytes[j] ? 0 : 1
        let deletion = previous[j + 1] + 1
        let insertion = current[j] + 1
        let substitution = previous[j] + cost
        current[j + 1] = min(min(deletion, insertion), substitution)
      }
      swap(&previous, &current)
    }

    return previous[bBytes.count]
  }
}
