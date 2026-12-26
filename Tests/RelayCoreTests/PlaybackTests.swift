import Testing
import struct Foundation.Data
import struct Foundation.URL
import struct Foundation.URLRequest
@testable import RelayCore

private actor FakePeer: PlaybackPeer {
    var steps = [String]()
    func makeOffer() -> String { steps.append("offer"); return "local" }
    func accept(answer: String) { steps.append(answer) }
    func gatherCandidates() -> [XHomeICECandidate] { steps.append("gather"); return [] }
    func install(candidates: [XHomeICECandidate]) { steps.append("install") }
    func playUntilClosed() { steps.append("play") }
    func close() { steps.append("close") }
}

private actor SimulatedHost {
    var stopped = false
    func send(_ r: URLRequest) -> (Data, Int) {
        let path = r.url!.lastPathComponent
        let payload: String
        switch (r.httpMethod, path) {
        case ("POST","play"): payload = #"{"sessionPath":"/v5/sessions/home/abc"}"#
        case ("GET","state"): payload = #"{"state":"Provisioned"}"#
        case ("GET","sdp"): payload = #"{"exchangeResponse":"{\"sdp\":\"answer\"}"}"#
        case ("GET","ice"): payload = #"{"exchangeResponse":"[]"}"#
        case ("DELETE","abc"): stopped = true; payload = "{}"
        case ("POST","ice"), ("POST","sdp"): payload = "{}"
        default: return (Data(),400)
        }
        return (Data(payload.utf8),200)
    }
}

@Test func completePlaybackLifecycle() async throws {
    let host = SimulatedHost()
    let service = try XHomeService(baseURL: URL(string:"https://test.gssv-play-prod.xboxlive.com")!,
        streamingToken: { "fixture" }, userToken: { "fixture" }, transport: { await host.send($0) })
    let peer = FakePeer()
    try await service.play(consoleID:"test",peer:peer)
    #expect(await peer.steps == ["offer","answer","gather","install","play","close"])
    #expect(await host.stopped)
}
