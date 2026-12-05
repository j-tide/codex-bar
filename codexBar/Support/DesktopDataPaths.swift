import Foundation

/// Roots shared with the desktop clients. Sandboxed caches and helper IPC have separate locations.
nonisolated struct DesktopDataPaths {
    static let current: Self = {
        if let directory = getpwuid(getuid())?.pointee.pw_dir {
            return Self(home: URL(fileURLWithPath: String(cString: directory), isDirectory: true))
        }
        return Self(home: FileManager.default.homeDirectoryForCurrentUser)
    }()

    let home: URL
    var codex: URL { home.appendingPathComponent(".codex", isDirectory: true) }
    var hookDirectory: URL { codex.appendingPathComponent("codexbar", isDirectory: true) }
    var sessions: URL { codex.appendingPathComponent("sessions", isDirectory: true) }
    var antigravity: URL { home.appendingPathComponent(".gemini/antigravity", isDirectory: true) }
    var brain: URL { antigravity.appendingPathComponent("brain", isDirectory: true) }
}
