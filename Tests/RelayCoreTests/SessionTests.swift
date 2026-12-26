import Testing
@testable import RelayCore

private actor Fixture: HomeService {
    var states: [String]
    var connects = 0
    var stops = 0
    init(_ states: [String]) { self.states = states }
    func start(console: String) -> String { "session" }
    func state(session: String) -> String { states.isEmpty ? "Provisioning" : states.removeFirst() }
    func connect(session: String) { connects += 1 }
    func stop(session: String) throws {
        try Task.checkCancellation()
        stops += 1
    }
}

@Test func provisionsOnce() async throws {
    let api = Fixture(["WaitingForResources","ReadyToConnect","ReadyToConnect","Provisioned"])
    let session = HomeSession(service: api, limit: 4, interval: .zero)
    let value = try await session.withSession(console:"console") { $0 }
    #expect(value == "session")
    #expect(await api.connects == 1)
    #expect(await api.stops == 1)
}

@Test func failedProvisioningCloses() async {
    for (state, expected) in [("Failed",ProvisionError.failed),("unknown",.unexpectedState),("Provisioning",.pollLimit)] {
        let api = Fixture([state])
        let session = HomeSession(service: api, limit: 1, interval: .zero)
        await #expect(throws: expected) { try await session.withSession(console:"test") { _ in () } }
        #expect(await api.stops == 1)
    }
}

@Test func cancelledPlaybackCloses() async {
    let api = Fixture(["Provisioned"])
    let task = Task {
        try await HomeSession(service: api).withSession(console:"test") { _ in
            withUnsafeCurrentTask { $0?.cancel() }
            try Task.checkCancellation()
        }
    }
    await #expect(throws: CancellationError.self) { try await task.value }
    #expect(await api.stops == 1)
}
