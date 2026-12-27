import Foundation
import Testing
@testable import RelayCore

private actor XHomeFixture {
    private var responses: [(Int, String)]
    private(set) var requests: [URLRequest] = []

    init(_ responses: [(Int, String)]) {
        self.responses = responses
    }

    func send(_ request: URLRequest) throws -> (Data, Int) {
        requests.append(request)
        guard !responses.isEmpty else { throw XHomeError.invalidResponse }
        let (status, body) = responses.removeFirst()
        return (Data(body.utf8), status)
    }

    nonisolated func service(exchangeAttempts: Int = 3) throws -> XHomeService {
        try XHomeService(
            baseURL: #require(URL(string: "https://xhome.gssv-play-prod.xboxlive.com/")),
            locale: "en-GB",
            streamingToken: { "stream-fixture" },
            userToken: { "user-fixture" },
            exchangeAttempts: exchangeAttempts,
            exchangeInterval: .zero,
            transport: { try await self.send($0) }
        )
    }
}

@Test func xHomeLifecycleAndNegotiation() async throws {
    let fixture = XHomeFixture([
        (200, #"{"results":[{"serverId":"console","name":"Living Room","powerState":"On"}]}"#),
        (200, #"{"sessionPath":"/v5/sessions/session-id"}"#),
        (200, #"{"state":"ReadyToConnect"}"#),
        (204, ""),
        (200, #"{"state":"Provisioned"}"#),
        (202, ""),
        (204, ""),
        (200, #"{"exchangeResponse":"{\"sdp\":\"test-answer\"}"}"#),
        (202, ""),
        (200, #"{"exchangeResponse":null}"#),
        (200, #"{"exchangeResponse":"[{\"candidate\":\"test-remote\",\"sdpMid\":\"0\",\"sdpMLineIndex\":\"0\"}]"}"#),
        (204, ""),
        (204, "")
    ])
    let service = try fixture.service()
    let consoles = try await service.discover()
    let console = try #require(consoles.first)
    #expect(console.name == "Living Room")
    let session = HomeSession(service: service, limit: 2, interval: .zero)
    try await session.withSession(console: console.id) { id in
        #expect(try await service.exchangeSDP(session: id, offer: "test-offer") == "test-answer")
        let candidate = XHomeICECandidate(candidate: "test-local", sdpMid: "0", sdpMLineIndex: 0)
        let remote = try await service.exchangeICE(session: id, candidates: [candidate])
        #expect(remote == [.init(candidate: "test-remote", sdpMid: "0", sdpMLineIndex: 0)])
        try await service.keepalive(session: id)
    }

    let requests = await fixture.requests
    let base = "/v5/sessions/home"
    let current = base + "/session-id"
    let paths = [
        "/v6/servers/home", base + "/play", current + "/state", current + "/connect",
        current + "/state", current + "/sdp", current + "/sdp", current + "/sdp",
        current + "/ice", current + "/ice", current + "/ice", current + "/keepalive", current
    ]
    #expect(requests.map { $0.url?.path } == paths)
    #expect(requests.map(\.httpMethod) == ["GET", "POST", "GET", "POST", "GET", "POST", "GET",
                                           "GET", "POST", "GET", "GET", "POST", "DELETE"])
    #expect(requests.first?.url?.query == "mr=50")
    #expect(requests.allSatisfy { $0.value(forHTTPHeaderField: "Authorization") == "Bearer stream-fixture" })
    #expect(requests.first?.value(forHTTPHeaderField: "X-MS-Device-Info") != nil)

    func json(_ index: Int) throws -> [String: Any] {
        let data = try #require(requests[index].httpBody)
        return try #require(JSONSerialization.jsonObject(with: data) as? [String: Any])
    }
    let play = try json(1)
    #expect(play["serverId"] as? String == "console")
    let settings = try #require(play["settings"] as? [String: Any])
    #expect(settings["locale"] as? String == "en-GB")
    #expect(settings["nanoVersion"] as? String == "V3;WebrtcTransport.dll")
    #expect(try json(3)["userToken"] as? String == "user-fixture")
    #expect(try json(5)["sdp"] as? String == "test-offer")
    let ice = try #require(try json(8)["candidate"] as? [[String: Any]])
    #expect(ice.first?["candidate"] as? String == "test-local")
}

@Test func xHomeRejectsUntrustedEndpointsAndSessionIdentifiers() async throws {
    let fixture = XHomeFixture([])
    for endpoint in [
        "http://xhome.gssv-play-prod.xboxlive.com",
        "https://xhome.gssv-play-prod.xboxlive.com.invalid",
        "https://uks.core.gssv-play-prodxhome.xboxlive.com.invalid",
        "https://uks.core.gssv-play-prodxhome.xboxlive.com@evil.invalid",
        "https://uks.gssv-play-prodxhome.xboxlive.com",
        "https://evil.invalid",
        "https://xhome.gssv-play-prod.xboxlive.com:8443",
        "https://user@xhome.gssv-play-prod.xboxlive.com",
        "https://xhome.gssv-play-prod.xboxlive.com/other"
    ] {
        let url = try #require(URL(string: endpoint))
        #expect(throws: XHomeError.invalidEndpoint) {
            try XHomeService(baseURL: url, streamingToken: { "stream" }, userToken: { "user" })
        }
    }
    let service = try fixture.service()
    await #expect(throws: XHomeError.invalidSession) { try await service.stop(session: "../side-path") }
    #expect(await fixture.requests.isEmpty)
}

@Test func xHomePollingIsBoundedAndRejectsRedirectStatus() async throws {
    let fixture = XHomeFixture([(200, ""), (204, ""), (204, ""), (307, "")])
    let service = try fixture.service(exchangeAttempts: 2)
    await #expect(throws: XHomeError.exchangeTimedOut) {
        try await service.exchangeSDP(session: "session", offer: "offer")
    }
    await #expect(throws: XHomeError.httpStatus(307)) { try await service.discover() }
    #expect(await fixture.requests.count == 4)
}

@Test func discoveryIncludesApplicationAndDevice() async throws {
    let host = XHomeFixture([(503,""),(200,#"{"results":[]}"#)])
    let api = try host.service()
    await #expect(throws:XHomeError.httpStatus(503)) { _ = try await api.discover() }
    let consoles = try await api.discover()
    #expect(consoles.isEmpty)
    let requests = await host.requests
    for request in requests {
        let header = try #require(request.value(forHTTPHeaderField:"X-MS-Device-Info"))
        let info = try #require(try JSONSerialization.jsonObject(with: Data(header.utf8)) as? [String:Any])
        #expect(info["appInfo"] != nil)
        #expect(info["dev"] != nil)
    }
}

@Test func relativeSessionPathsAndPendingState() async throws {
    for path in ["v5/sessions/home/abc", "/sessions/home/abc", "sessions/home/abc"] {
        let fixture = XHomeFixture([(200, "{\"sessionPath\":\"\(path)\"}"), (204,"")])
        let api = try fixture.service()
        let id = try await api.start(console:"fixture")
        #expect(id == "abc")
        #expect(try await api.state(session:id) == "Provisioning")
        #expect(await fixture.requests.last?.url?.path == "/v5/sessions/home/abc/state")
    }
}

@Test func rejectForeignSessionPath() async throws {
    let api = try XHomeFixture([(200, #"{"sessionPath":"https://example.org/sessions/home/id"}"#)]).service()
    await #expect(throws:XHomeError.malformedReply("session path")) { _ = try await api.start(console:"fixture") }
}

@Test func provisioningKeepsOnlyTheServiceCode() async throws {
    let api = try XHomeFixture([
        (200, #"{"state":"Failed","errorDetails":{"code":"ConsoleOffline","message":"private details"}}"#),
        (200, #"{"state":"Failed","errorDetails":{"code":123}}"#),
        (200, #"{"state":"Failed","errorDetails":{"code":"unsafe value"}}"#)
    ]).service()
    await #expect(throws:ProvisionError.serviceCode("ConsoleOffline")) { _ = try await api.state(session:"test") }
    await #expect(throws:ProvisionError.serviceCode("123")) { _ = try await api.state(session:"test") }
    #expect(try await api.state(session:"test") == "Failed")
}
