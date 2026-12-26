import Foundation
import Testing
@testable import RelayCore

private actor ExchangeFixture {
    private var responses: [(Int, String)]
    private(set) var requests: [URLRequest] = []

    init(_ responses: [(Int, String)]) {
        self.responses = responses
    }

    func send(_ request: URLRequest) throws -> (Data, Int) {
        requests.append(request)
        guard !responses.isEmpty else { throw XboxExchangeError.requestFailed }
        let (status, body) = responses.removeFirst()
        return (Data(body.utf8), status)
    }
}

@Test func xboxExchangePostsTokensToTheExpectedHosts() async throws {
    let fixture = ExchangeFixture([
        (200, #"{"Token":"fixture-user"}"#),
        (200, #"{"Token":"fixture-xsts"}"#),
        (200, #"{"gsToken":"fixture-stream","offeringSettings":{"regions":[{"isDefault":false,"baseUri":"https://unused.invalid"},{"isDefault":true,"baseUri":"https://uks.core.gssv-play-prodxhome.xboxlive.com"}]}}"#)
    ])
    _ = try await XboxExchange.service(accessToken: "fixture-access", transferToken: {
        Issue.record("The transfer token should be requested at session connect")
        return "fixture-transfer"
    }, transport: { try await fixture.send($0) })

    let requests = await fixture.requests
    #expect(requests.compactMap { $0.url?.absoluteString } == [
        "https://user.auth.xboxlive.com/user/authenticate",
        "https://xsts.auth.xboxlive.com/xsts/authorize",
        "https://xhome.gssv-play-prod.xboxlive.com/v2/login/user"
    ])
    #expect(requests.allSatisfy { $0.httpMethod == "POST" })
    let bodies = try requests.map { request in
        let data = try #require(request.httpBody)
        return try #require(JSONSerialization.jsonObject(with: data) as? [String: Any])
    }
    #expect((bodies[0]["Properties"] as? [String: String])?["RpsTicket"] == "d=fixture-access")
    #expect((bodies[1]["Properties"] as? [String: Any])?["UserTokens"] as? [String] == ["fixture-user"])
    #expect(bodies[1]["RelyingParty"] as? String == "http://gssv.xboxlive.com/")
    #expect(bodies[2]["token"] as? String == "fixture-xsts")
    #expect(bodies[2]["offeringId"] as? String == "xhome")
}

@Test func xboxExchangeRejectsAnUntrustedRegionAndRedirectStatus() async throws {
    let region = ExchangeFixture([
        (200, #"{"Token":"fixture-user"}"#),
        (200, #"{"Token":"fixture-xsts"}"#),
        (200, #"{"gsToken":"fixture-stream","offeringSettings":{"regions":[{"isDefault":true,"baseUri":"https://untrusted.invalid"}]}}"#)
    ])
    await #expect(throws: XHomeError.invalidEndpoint) {
        try await XboxExchange.service(accessToken: "fixture-access", transferToken: { "unused" },
                                       transport: { try await region.send($0) })
    }

    let redirect = ExchangeFixture([(307, "untrusted-body")])
    await #expect(throws: XboxExchangeError.httpStatus(307)) {
        try await XboxExchange.service(accessToken: "fixture-access", transferToken: { "unused" },
                                       transport: { try await redirect.send($0) })
    }
    #expect(await redirect.requests.count == 1)
}
