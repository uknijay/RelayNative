import Foundation

/// Only fixed event names, connection states and status codes. No account or network identifiers.
final class SessionLog: @unchecked Sendable {
    private let lock = NSLock()
    private let start = ContinuousClock.now
    private let file: FileHandle?

    init() {
        let folder = FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Library/Logs/RelayBench")
        let url = folder.appendingPathComponent("session-" + UUID().uuidString + ".log")
        try? FileManager.default.createDirectory(at:folder,withIntermediateDirectories:true)
        if FileManager.default.createFile(atPath:url.path,contents:nil,attributes:[.posixPermissions:0o600]) {
            file = try? FileHandle(forWritingTo:url)
        } else {
            file = nil
        }
    }

    func write(_ event: String) {
        lock.lock()
        defer { lock.unlock() }
        let elapsed = start.duration(to:.now).components.seconds
        try? file?.write(contentsOf:Data("\(elapsed)s \(event)\n".utf8))
    }
}
