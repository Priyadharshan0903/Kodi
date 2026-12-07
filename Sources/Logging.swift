import Foundation
import os

/// Unified logging, readable in Console.app under Kodi's subsystem. Interpolated values are private
/// in release logs unless marked public. Mark only fixed, non-personal values (shortcut symbols,
/// status codes) as public; file names, paths, and error descriptions stay private.
enum Log {
    static let subsystem = Bundle.main.bundleIdentifier ?? "local.kodi"
    static let app = Logger(subsystem: subsystem, category: "app")
    static let shortcuts = Logger(subsystem: subsystem, category: "shortcuts")
    static let preferences = Logger(subsystem: subsystem, category: "preferences")
}
