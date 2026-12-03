import Darwin
import Foundation

nonisolated enum AntigravityQuotaCapture {
    static let argument = "--antigravity-quota-sample"
    static let filename = "status-line.json"

    static func command(for executable: URL, directory: URL) -> String {
        [executable.path, argument, directory.lastPathComponent].map { "'" + $0.replacingOccurrences(of: "'", with: "'\\''") + "'" }.joined(separator: " ")
    }

    static func receive(directoryName: String, input: FileHandle = .standardInput,
                        temporaryRoot: URL = FileManager.default.temporaryDirectory) throws {
        let prefix = "codexbar-usage-"
        guard directoryName.hasPrefix(prefix), let id = UUID(uuidString: String(directoryName.dropFirst(prefix.count))),
              directoryName == prefix + id.uuidString else { throw CocoaError(.fileWriteNoPermission) }
        let folder = temporaryRoot.appendingPathComponent(directoryName)
        var info = stat()
        guard lstat(folder.path,&info) == 0, info.st_uid == getuid(), (info.st_mode & S_IFMT) == S_IFDIR,
              (info.st_mode & 0o077) == 0 else { throw CocoaError(.fileWriteNoPermission) }
        var bytes = Data()
        while let chunk = try input.read(upToCount: 16384), !chunk.isEmpty {
            guard bytes.count + chunk.count <= 262144 else { throw AntigravityQuotaReadError.unavailable }
            bytes.append(chunk)
        }
        let projection = try AntigravityNativeQuota.projectStatusLine(bytes)
        try projection.write(to: folder.appendingPathComponent(filename), options: .atomic)
    }
}
