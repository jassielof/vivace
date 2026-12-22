import Foundation
import Synchronization

#if os(Windows)
  import WinSDK
#elseif canImport(Darwin)
  import Darwin
#elseif canImport(Glibc)
  import Glibc
#elseif canImport(Musl)
  import Musl
#endif

/// Terminal device queries: console setup, TTY detection, color profile, and width.
public enum Terminal {
  public enum StreamKind: Sendable {
    case stdout
    case stderr
  }

  public static let defaultWidth = 80

  #if os(Windows)
    private static let windowsConsoleUTF8Done = Mutex(false)
  #endif

  /// Reports whether `stream` is connected to a Windows console device.
  /// Always returns `false` on non-Windows platforms.
  public static func isWindowsConsole(_ stream: StreamKind = .stdout) -> Bool {
    #if os(Windows)
      guard let handle = standardHandle(for: stream) else {
        return false
      }
      var mode: DWORD = 0
      return GetConsoleMode(handle, &mode)
    #else
      return false
    #endif
  }

  /// Selects UTF-8 (code page 65001) once per process when `stream` is a Windows console.
  /// No-op on other OSes or non-console handles.
  public static func prepareWindowsConsoleIfNeeded(_ stream: StreamKind = .stdout) {
    #if os(Windows)
      guard isWindowsConsole(stream) else {
        return
      }
      windowsConsoleUTF8Done.withLock { done in
        guard !done else { return }
        done = true
        _ = SetConsoleOutputCP(UInt32(CP_UTF8))
      }
    #endif
  }

  /// Reports whether `stream` is connected to an interactive terminal.
  public static func isTTY(_ stream: StreamKind = .stdout) -> Bool {
    #if os(Windows)
      return isWindowsConsole(stream)
    #else
      return posixTTYSize(for: stream) != nil
    #endif
  }

  /// Returns the column count of `stream`, falling back to `COLUMNS`, then `80`.
  public static func terminalWidth(_ stream: StreamKind = .stdout) -> Int {
    prepareWindowsConsoleIfNeeded(stream)
    return ttyWidth(for: stream) ?? environmentWidth("COLUMNS") ?? defaultWidth
  }

  /// Detects the color capability of `stream`.
  ///
  /// Honors `NO_COLOR`, `FORCE_COLOR`, `CLICOLOR_FORCE`, `CLICOLOR`, pipes, dumb terminals,
  /// `COLORTERM`, and `TERM`.
  public static func colorProfile(_ stream: StreamKind = .stdout) -> ColorProfile {
    prepareWindowsConsoleIfNeeded(stream)
    return ColorProfile.detect(
      environment: ProcessInfo.processInfo.environment, isTTY: isTTY(stream))
  }

  private static func ttyWidth(for stream: StreamKind) -> Int? {
    #if os(Windows)
      guard let handle = standardHandle(for: stream) else {
        return nil
      }
      var info = CONSOLE_SCREEN_BUFFER_INFO()
      guard GetConsoleScreenBufferInfo(handle, &info) else {
        return nil
      }
      let width = Int(info.srWindow.Right) - Int(info.srWindow.Left) + 1
      return width > 0 ? width : nil
    #else
      guard let size = posixTTYSize(for: stream), size.ws_col > 0 else {
        return nil
      }
      return Int(size.ws_col)
    #endif
  }

  private static func environmentWidth(_ name: String) -> Int? {
    guard let value = ProcessInfo.processInfo.environment[name],
      let columns = Int(value), columns > 0
    else {
      return nil
    }
    return columns
  }

  #if os(Windows)
    private static func standardHandle(for stream: StreamKind) -> HANDLE? {
      let id: DWORD =
        switch stream {
        case .stdout: STD_OUTPUT_HANDLE
        case .stderr: STD_ERROR_HANDLE
        }
      let handle = GetStdHandle(id)
      if handle == nil || handle == INVALID_HANDLE_VALUE {
        return nil
      }
      return handle
    }
  #else
    private static func fileDescriptor(for stream: StreamKind) -> Int32 {
      switch stream {
      case .stdout: STDOUT_FILENO
      case .stderr: STDERR_FILENO
      }
    }

    private static func posixTTYSize(for stream: StreamKind) -> winsize? {
      var ws = winsize()
      let fd = fileDescriptor(for: stream)
      #if canImport(Glibc) || canImport(Musl)
        let request = UInt(TIOCGWINSZ)
      #else
        let request = UInt(TIOCGWINSZ)
      #endif
      guard ioctl(fd, request, &ws) == 0 else {
        return nil
      }
      return ws
    }
  #endif
}
