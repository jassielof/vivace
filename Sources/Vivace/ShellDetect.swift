import Foundation

#if os(Windows)
  import WinSDK
#elseif canImport(Darwin)
  import Darwin
#elseif canImport(Glibc)
  import Glibc
#elseif canImport(Musl)
  import Musl
#endif

/// Finds the interactive shell that started the current process by walking up the process tree.
public enum ShellDetect {
  /// Outcome of looking for the running shell.
  public enum Detection: Sendable, Equatable {
    /// A supported shell spelling that `Shell.parse` accepts.
    case shell(String)
    /// The nearest shell has no completion script.
    case unsupported(String)
    /// No shell was found in the ancestry, or the process tree could not be read.
    case unknown
  }

  /// One entry of the process tree.
  public struct ProcessEntry: Sendable, Equatable {
    public let pid: UInt32
    public let parent: UInt32
    public let name: String

    public init(pid: UInt32, parent: UInt32, name: String) {
      self.pid = pid
      self.parent = parent
      self.name = name
    }
  }

  /// A custom process name to recognize as a shell beyond the built-in table.
  public struct ExtraShell: Sendable, Equatable {
    public let process: String
    public let spelling: String

    public init(process: String, spelling: String) {
      self.process = process
      self.spelling = spelling
    }
  }

  /// Source of process-tree entries for `walk(provider:ownPID:extra:)`.
  public protocol ProcessProvider {
    func find(pid: UInt32) -> ProcessEntry?
  }

  /// Static in-memory provider useful for testing.
  public struct TableProcessProvider: ProcessProvider, Sendable {
    public let processes: [ProcessEntry]

    public init(processes: [ProcessEntry]) {
      self.processes = processes
    }

    public func find(pid: UInt32) -> ProcessEntry? {
      processes.first { $0.pid == pid }
    }
  }

  enum Classification: Equatable {
    case shell(String)
    case blocker(String)
    case other
  }

  private static let supported: [(process: String, spelling: String)] = [
    ("bash", "bash"),
    ("zsh", "zsh"),
    ("fish", "fish"),
    ("pwsh", "powershell"),
    ("pwsh-preview", "powershell"),
    ("powershell", "powershell"),
    ("nu", "nushell"),
    ("nushell", "nushell"),
  ]

  private static let blockers: [String] = [
    "ksh", "mksh", "csh", "tcsh", "elvish", "xonsh", "ion", "osh", "yash",
  ]

  private static let maxDepth = 16

  /// Detects the shell that launched the current process.
  public static func detect(extra: [ExtraShell] = []) -> Detection {
    #if os(Windows)
      guard let provider = WindowsProcessProvider() else { return .unknown }
      return walk(provider: provider, ownPID: GetCurrentProcessId(), extra: extra)
    #elseif os(Linux)
      let provider = ProcProcessProvider()
      return walk(provider: provider, ownPID: UInt32(getpid()), extra: extra)
    #elseif os(macOS) || os(FreeBSD) || os(NetBSD) || os(OpenBSD) || os(DragonFly)
      let provider = PSProcessProvider()
      return walk(provider: provider, ownPID: UInt32(getpid()), extra: extra)
    #else
      return .unknown
    #endif
  }

  /// Walks up from `ownPID`'s parent through `provider`.
  public static func walk(
    provider: some ProcessProvider,
    ownPID: UInt32,
    extra: [ExtraShell] = []
  ) -> Detection {
    guard let own = provider.find(pid: ownPID) else { return .unknown }

    var current = own.parent
    for _ in 0..<maxDepth {
      guard let process = provider.find(pid: current) else { return .unknown }

      switch classify(process.name, extra: extra) {
      case .shell(let spelling):
        return .shell(spelling)
      case .blocker(let name):
        return .unsupported(name)
      case .other:
        break
      }

      if process.parent == 0 || process.parent == process.pid || process.parent == current {
        return .unknown
      }
      current = process.parent
    }

    return .unknown
  }

  static func classify(_ processName: String, extra: [ExtraShell] = []) -> Classification {
    let name = normalize(processName)
    if let match = supported.first(where: { $0.process == name }) {
      return .shell(match.spelling)
    }
    if let match = extra.first(where: { $0.process == name }) {
      return .shell(match.spelling)
    }
    if let blocker = blockers.first(where: { $0 == name }) {
      return .blocker(blocker)
    }
    return .other
  }

  /// Reduces an executable path to a comparable basename: no directory, no `.exe`, lowercase, no leading `-`.
  static func normalize(_ processName: String) -> String {
    var name = processName[...]
    if let slash = name.lastIndex(where: { $0 == "/" || $0 == "\\" }) {
      name = name[name.index(after: slash)...]
    }
    if name.first == "-" {
      name = name.dropFirst()
    }
    if name.count >= 4 && name.suffix(4).lowercased() == ".exe" {
      name = name.dropLast(4)
    }
    return name.lowercased()
  }

  /// Parses Linux `/proc/<pid>/stat`: `pid (comm) state ppid ...`.
  static func parseStat(_ text: String) -> (parent: UInt32, comm: String)? {
    guard let open = text.firstIndex(of: "("),
      let close = text.lastIndex(of: ")"),
      close >= open
    else {
      return nil
    }

    let comm = String(text[text.index(after: open)..<close])
    let rest = text[text.index(after: close)...]
    let fields = rest.split(separator: " ", omittingEmptySubsequences: true)
    guard fields.count >= 2 else { return nil }
    let parentText = fields[1].trimmingCharacters(in: CharacterSet(charactersIn: "\n\r"))
    guard let parent = UInt32(parentText) else { return nil }
    return (parent: parent, comm: comm)
  }

  /// Parses one line of `ps -o ppid=,comm=`.
  static func parsePS(_ text: String) -> (parent: UInt32, name: String)? {
    let line = text.trimmingCharacters(in: CharacterSet(charactersIn: " \t\r\n"))
    guard let split = line.firstIndex(where: { $0 == " " || $0 == "\t" }) else {
      return nil
    }
    guard let parent = UInt32(line[..<split]) else {
      return nil
    }
    let name = line[split...].trimmingCharacters(in: CharacterSet(charactersIn: " \t"))
    guard !name.isEmpty else { return nil }
    return (parent: parent, name: name)
  }

  #if os(Windows)
    private struct WindowsProcessProvider: ProcessProvider {
      let processes: [ProcessEntry]

      init?() {
        let snapshot = CreateToolhelp32Snapshot(DWORD(TH32CS_SNAPPROCESS), 0)
        if snapshot == INVALID_HANDLE_VALUE || snapshot == nil {
          return nil
        }
        defer { CloseHandle(snapshot) }

        var entries: [ProcessEntry] = []
        var entry = PROCESSENTRY32W()
        entry.dwSize = DWORD(MemoryLayout<PROCESSENTRY32W>.size)

        var more = Process32FirstW(snapshot, &entry)
        while more {
          let name = withUnsafePointer(to: &entry.szExeFile) { tuplePtr -> String in
            tuplePtr.withMemoryRebound(to: UInt16.self, capacity: Int(MAX_PATH)) { ptr in
              let length = (0..<Int(MAX_PATH)).first(where: { ptr[$0] == 0 }) ?? Int(MAX_PATH)
              let units = UnsafeBufferPointer(start: ptr, count: length)
              return String(decoding: units, as: UTF16.self)
            }
          }
          entries.append(
            ProcessEntry(
              pid: entry.th32ProcessID,
              parent: entry.th32ParentProcessID,
              name: name
            )
          )
          more = Process32NextW(snapshot, &entry)
        }

        self.processes = entries
      }

      func find(pid: UInt32) -> ProcessEntry? {
        processes.first { $0.pid == pid }
      }
    }
  #endif

  #if os(Linux)
    private struct ProcProcessProvider: ProcessProvider {
      func find(pid: UInt32) -> ProcessEntry? {
        let statPath = "/proc/\(pid)/stat"
        guard let handle = FileHandle(forReadingAtPath: statPath) else { return nil }
        defer { try? handle.close() }
        guard let data = try? handle.readToEnd(),
          let text = String(data: data, encoding: .utf8),
          let parsed = ShellDetect.parseStat(text)
        else {
          return nil
        }

        let exePath = "/proc/\(pid)/exe"
        let name =
          (try? FileManager.default.destinationOfSymbolicLink(atPath: exePath)) ?? parsed.comm
        return ProcessEntry(pid: pid, parent: parsed.parent, name: name)
      }
    }
  #endif

  #if os(macOS) || os(FreeBSD) || os(NetBSD) || os(OpenBSD) || os(DragonFly)
    private struct PSProcessProvider: ProcessProvider {
      func find(pid: UInt32) -> ProcessEntry? {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/bin/ps")
        process.arguments = ["-o", "ppid=,comm=", "-p", String(pid)]
        let pipe = Pipe()
        process.standardOutput = pipe
        process.standardError = FileHandle.nullDevice
        guard (try? process.run()) != nil else { return nil }
        let data = pipe.fileHandleForReading.readDataToEndOfFile()
        process.waitUntilExit()
        guard process.terminationStatus == 0,
          let text = String(data: data, encoding: .utf8),
          let parsed = ShellDetect.parsePS(text)
        else {
          return nil
        }
        return ProcessEntry(pid: pid, parent: parsed.parent, name: parsed.name)
      }
    }
  #endif
}
