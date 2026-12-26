import WebKit
import RelayCore

/// Standalone peer for authorized signaling. Never attach this to the Xbox sign-in view.
@MainActor
final class MediaPeer: NSObject, PlaybackPeer {
    enum Failure: Error { case invalidResult, disconnected, timeout }
    let surface: WKWebView
    override init() {
        let configuration = WKWebViewConfiguration()
        configuration.websiteDataStore = .nonPersistent()
        configuration.mediaTypesRequiringUserActionForPlayback = []
        surface = WKWebView(frame:.zero,configuration:configuration)
        super.init()
    }

    private func run(_ script: String, arguments: [String:Any] = [:]) async throws -> String {
        try Task.checkCancellation()
        let result = try await surface.callAsyncJavaScript(script, arguments:arguments, in:nil, contentWorld:.page)
        guard let value = result as? String else { throw Failure.invalidResult }
        return value
    }

    func makeOffer() async throws -> String {
        try await run("""
        document.body.style.cssText = 'background:black;margin:0';
        const video = document.createElement('video');
        video.autoplay = true;
        video.playsInline = true;
        video.style.cssText = 'display:block;width:100vw;height:100vh;object-fit:contain';
        document.body.replaceChildren(video);
        const stream = new MediaStream();
        video.srcObject = stream;
        const pc = window.peer = new RTCPeerConnection();
        window.gathered = [];
        pc.onicecandidate = e => { if (e.candidate) gathered.push(e.candidate.toJSON()); };
        pc.ontrack = e => stream.addTrack(e.track);
        window.channels = {};
        for (const [name,protocol] of Object.entries({input:'1.0',chat:'chatV1',control:'controlV1',message:'messageV1'})) {
            channels[name] = pc.createDataChannel(name,{protocol,ordered:true});
        }
        pc.addTransceiver('audio',{direction:'sendrecv'});
        pc.addTransceiver('video',{direction:'recvonly'});
        await pc.setLocalDescription(await pc.createOffer());
        return pc.localDescription.sdp;
        """)
    }

    func accept(answer: String) async throws {
        _ = try await run("await peer.setRemoteDescription({type:'answer',sdp:answer}); return 'ok';",
                          arguments:["answer":answer])
    }

    func gatherCandidates() async throws -> [XHomeICECandidate] {
        for _ in 0..<50 {
            if try await run("return peer.iceGatheringState;") == "complete" { break }
            try await Task.sleep(for:.milliseconds(100))
        }
        let json = try await run("return JSON.stringify(gathered);")
        let result = try JSONDecoder().decode([XHomeICECandidate].self,from:Data(json.utf8))
        guard !result.isEmpty else { throw Failure.timeout }
        return result
    }

    func install(candidates: [XHomeICECandidate]) async throws {
        let json = String(decoding:try JSONEncoder().encode(candidates),as:UTF8.self)
        _ = try await run("""
        for (const candidate of JSON.parse(json)) {
            if (candidate.candidate && candidate.candidate !== 'a=end-of-candidates')
                await peer.addIceCandidate(candidate);
        }
        return 'ok';
        """,arguments:["json":json])
    }

    func playUntilClosed() async throws {
        var waiting = 0
        while true {
            let state = try await run("""
            if (['closed','failed','disconnected'].includes(peer.connectionState)) return peer.connectionState;
            return document.querySelector('video').readyState >= 2 ? 'playing' : 'waiting';
            """)
            if state == "closed" { return }
            if state == "failed" { throw Failure.disconnected }
            waiting = state == "playing" ? 0 : waiting + 1
            if waiting > 30 { throw Failure.timeout }
            try await Task.sleep(for:.seconds(1))
        }
    }

    func close() async {
        _ = try? await surface.evaluateJavaScript("window.peer?.close(); document.body.replaceChildren();")
    }
}
