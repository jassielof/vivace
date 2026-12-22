import Foundation

/// Helpers for reading Git metadata (commit hash, branch, author, date) from the repository.
public enum GitMetadata {
  /// Returns the short commit hash of `HEAD`, or `""` when unavailable.
  public static func extractCommit(in directory: String? = nil) -> String {
    runGit(arguments: ["rev-parse", "--short", "HEAD"], in: directory) ?? ""
  }

  /// Returns the current branch name, falling back to the first branch ref when detached.
  public static func extractBranch(in directory: String? = nil) -> String {
    if let branch = runGit(arguments: ["rev-parse", "--abbrev-ref", "HEAD"], in: directory),
      branch != "HEAD"
    {
      return branch
    }
    if let refs = runGit(
      arguments: ["for-each-ref", "--format=%(refname:short)", "refs/heads"],
      in: directory
    ) {
      let first = refs.split(separator: "\n").first.map {
        $0.trimmingCharacters(in: .whitespacesAndNewlines)
      }
      if let first, !first.isEmpty {
        return first
      }
    }
    return ""
  }

  /// Returns the author name for `HEAD`.
  public static func commitAuthor(in directory: String? = nil) -> String? {
    runGit(arguments: ["show", "-s", "--format=%aN", "HEAD"], in: directory)
  }

  /// Returns the author email for `HEAD`.
  public static func commitEmail(in directory: String? = nil) -> String? {
    runGit(arguments: ["show", "-s", "--format=%aE", "HEAD"], in: directory)
  }

  /// Returns the commit date (`YYYY-MM-DD`) for `HEAD`.
  public static func commitDate(in directory: String? = nil) -> String? {
    runGit(arguments: ["show", "-s", "--format=%cs", "HEAD"], in: directory)
  }

  private static func runGit(arguments: [String], in directory: String?) -> String? {
    guard let gitPath = findExecutable("git") else { return nil }
    let process = Process()
    process.executableURL = URL(fileURLWithPath: gitPath)
    var args: [String] = []
    if let directory {
      args.append(contentsOf: ["-C", directory])
    }
    args.append(contentsOf: arguments)
    process.arguments = args

    let pipe = Pipe()
    process.standardOutput = pipe
    process.standardError = FileHandle.nullDevice

    do {
      try process.run()
    } catch {
      return nil
    }

    let data = pipe.fileHandleForReading.readDataToEndOfFile()
    process.waitUntilExit()
    guard process.terminationStatus == 0,
      let output = String(data: data, encoding: .utf8)
    else {
      return nil
    }

    let trimmed = output.trimmingCharacters(in: .whitespacesAndNewlines)
    return trimmed.isEmpty ? nil : trimmed
  }

  private static func findExecutable(_ name: String) -> String? {
    let env = ProcessInfo.processInfo.environment
    let pathValue = env["PATH"] ?? ""
    #if os(Windows)
      let separator: Character = ";"
      let extensions = (env["PATHEXT"] ?? ".EXE;.CMD;.BAT;.COM")
        .split(separator: ";")
        .map(String.init)
    #else
      let separator: Character = ":"
      let extensions = [""]
    #endif

    let fm = FileManager.default
    for dir in pathValue.split(separator: separator) {
      let dirURL = URL(fileURLWithPath: String(dir))
      for ext in extensions {
        let candidate = dirURL.appendingPathComponent(name + ext).path
        if fm.fileExists(atPath: candidate) && fm.isExecutableFile(atPath: candidate) {
          return candidate
        }
      }
    }
    return nil
  }
}
