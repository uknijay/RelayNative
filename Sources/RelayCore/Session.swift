/// Implementations own authentication and the service's wire format.
/// Each operation must respect cancellation and have its own network timeout.
public protocol HomeService: Sendable {
    func start(console: String) async throws -> String
    func state(session: String) async throws -> String
    func connect(session: String) async throws
    func stop(session: String) async throws
}

public enum ProvisionError: Error, Equatable {
    case failed, unexpectedState, pollLimit
    case serviceCode(String)
}

public struct HomeSession<Service: HomeService>: Sendable {
    let service: Service
    let limit: Int
    let interval: Duration

    public init(service: Service) {
        self.init(service: service, limit: 60, interval: .seconds(1))
    }

    init(service: Service, limit: Int, interval: Duration) {
        self.service = service
        self.limit = limit
        self.interval = interval
    }

    /// The body owns negotiation and playback until it returns. Cleanup runs
    /// outside the cancelled task. Preserve the first failure if cleanup also fails.
    public func withSession<T: Sendable>(console: String, report: @Sendable (String) -> Void = { _ in }, body: @Sendable (String) async throws -> T) async throws -> T {
        try Task.checkCancellation()
        report("Requesting Xbox session…")
        let id = try await service.start(console: console)
        let result: T
        do {
            try await provision(id, report:report)
            try Task.checkCancellation()
            result = try await body(id)
        } catch {
            _ = try? await Task.detached { try await service.stop(session: id) }.value
            throw error
        }
        try await Task.detached { try await service.stop(session: id) }.value
        return result
    }

    private func provision(_ id: String, report: @Sendable (String) -> Void) async throws {
        var submitted = false
        for attempt in 0..<limit {
            try Task.checkCancellation()
            if attempt % 5 == 0 { report("Waiting for Xbox readiness · check \(attempt + 1) of \(limit)…") }
            let state = try await service.state(session: id)
            try Task.checkCancellation()
            switch state {
            case "WaitingForResources", "Provisioning": break
            case "ReadyToConnect":
                if !submitted {
                    report("Authorizing console transfer…")
                    try await service.connect(session: id)
                    submitted = true
                }
            case "Provisioned": return
            case "Failed": throw ProvisionError.failed
            default: throw ProvisionError.unexpectedState
            }
            if attempt + 1 < limit { try await Task.sleep(for: interval) }
        }
        throw ProvisionError.pollLimit
    }
}
