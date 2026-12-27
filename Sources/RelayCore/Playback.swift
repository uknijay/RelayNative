/// A media implementation owns its peer connection, tracks and input channels.
/// All waits must respond to task cancellation. Never log session descriptions.
public protocol PlaybackPeer: Sendable {
    func makeOffer() async throws -> String
    func accept(answer: String) async throws
    func gatherCandidates() async throws -> [XHomeICECandidate]
    func install(candidates: [XHomeICECandidate]) async throws
    func playUntilClosed() async throws
    func close() async
}

extension XHomeService {
    /// Use the console ID from authenticated discovery, never the local SmartGlass UUID.
    public func play(consoleID: String, peer: some PlaybackPeer, report: @escaping @Sendable (String) -> Void = { _ in }) async throws {
        try await HomeSession(service: self).withSession(console: consoleID, report: report) { id in
            do {
                report("Preparing video receiver…")
                let offer = try await peer.makeOffer()
                report("Requesting video format…")
                let answer = try await exchangeSDP(session: id, offer: offer)
                report("Setting video format…")
                try await peer.accept(answer: answer)
                report("Finding network routes…")
                let local = try await peer.gatherCandidates()
                report("Waiting for Xbox network routes…")
                let remote = try await exchangeICE(session: id, candidates: local)
                report("Connecting video receiver…")
                try await peer.install(candidates: remote)
                try await withThrowingTaskGroup(of: Void.self) { group in
                    group.addTask { try await peer.playUntilClosed() }
                    group.addTask {
                        while true {
                            try await Task.sleep(for: .seconds(30))
                            report("keepalive started")
                            do {
                                try await keepalive(session: id)
                                report("keepalive accepted")
                            } catch {
                                if !Task.isCancelled {
                                    let status = (error as? XHomeError).map { String(describing: $0) } ?? "transport error"
                                    report("keepalive failed: " + status)
                                }
                                throw error
                            }
                        }
                    }
                    defer { group.cancelAll() }
                    try await group.next()
                }
            } catch {
                await peer.close()
                throw error
            }
            await peer.close()
        }
    }
}
