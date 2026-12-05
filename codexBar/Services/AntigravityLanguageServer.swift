import Darwin
import Foundation

nonisolated enum AntigravityLanguageServer {
    static func matches(_ pid: pid_t, in bundle: URL) -> Bool {
        var path = [CChar](repeating: 0, count: Int(MAXPATHLEN) * 4)
        guard proc_pidpath(pid, &path, UInt32(path.count)) > 0 else { return false }
        let executable = URL(fileURLWithFileSystemRepresentation: path, isDirectory: false, relativeTo: nil)
        let worker = bundle.appendingPathComponent("Contents/Resources/bin/language_server")
        return executable.resolvingSymlinksInPath() == worker.resolvingSymlinksInPath()
    }
}
