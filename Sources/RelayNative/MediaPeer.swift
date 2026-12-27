import WebKit
import RelayCore

/// Standalone peer for authorized signaling. Never attach this to the Xbox sign-in view.
@MainActor
final class MediaPeer: NSObject, PlaybackPeer {
    enum Failure: Error { case invalidResult, disconnected, timeout }
    var report: (String) -> Void = { _ in }
    var onStats: ((String) -> Void)?
    private var bridge: BridgePath?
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
        const bus = channels.message;
        const uuid = () => {
            const bytes = crypto.getRandomValues(new Uint8Array(16));
            bytes[6] = (bytes[6]&15)|64;
            bytes[8] = (bytes[8]&63)|128;
            return Array.from(bytes,(v,i)=>([4,6,8,10].includes(i)?'-':'')+v.toString(16).padStart(2,'0')).join('');
        };
        const correlation = uuid().replaceAll('-','');
        let serial = 0, acknowledged = false;
        const send = fields => bus.send(JSON.stringify({...fields,id:uuid(),cv:correlation+'.'+(++serial)}));
        bus.onopen = () => send({type:'Handshake',version:bus.protocol});
        const input = channels.input;
        const sendInputMetadata = () => {
            if (!acknowledged || input.readyState !== 'open') return;
            const metadata = new DataView(new ArrayBuffer(15));
            metadata.setUint16(0,8,true);
            metadata.setFloat64(6,performance.now(),true);
            input.send(metadata.buffer);
        };
        input.onopen = sendInputMetadata;
        const control = channels.control;
        let keyframeTimer;
        const stopKeyframes = () => {
            clearInterval(keyframeTimer);
            keyframeTimer = undefined;
        };
        const startControl = () => {
            if (!acknowledged || control.readyState !== 'open' || keyframeTimer !== undefined) return;
            keyframeTimer = setInterval(() => {
                if (control.readyState !== 'open' || bus.readyState !== 'open') {
                    stopKeyframes();
                    return;
                }
                control.send(JSON.stringify({message:'videoKeyframeRequested',ifrRequested:true}));
            },5000);
        };
        control.onopen = startControl;
        control.onclose = stopKeyframes;
        bus.onclose = stopKeyframes;
        const observedMessages = window.observedMessages = Object.create(null);
        bus.onmessage = event => {
            if (typeof event.data !== 'string' || event.data.length > 4096) return;
            let ack;
            try { ack = JSON.parse(event.data); } catch { return; }
            const category = ['HandshakeAck','Message','TransactionStart','TransactionComplete',
                'TransactionCancel','TransactionError'].includes(ack?.type) ? ack.type : 'other';
            observedMessages[category] = (observedMessages[category] || 0) + 1;
            if (acknowledged || ack?.type !== 'HandshakeAck' || ack.version !== bus.protocol) return;
            acknowledged = true;
            startControl();
            sendInputMetadata();
            const publish = (path,value) => send({type:'Message',target:'/streaming/'+path,content:JSON.stringify(value)});
            publish('systemUi/configuration',{version:[0,2,0],systemUis:[]});
            publish('properties/clientappinstallidchanged',{clientAppInstallId:uuid()});
            const characteristic = (name,value) => publish('characteristics/'+name,value);
            characteristic('orientationchanged',{orientation:0});
            characteristic('touchinputenabledchanged',{touchInputEnabled:false});
            characteristic('clientdevicecapabilities',{});
            const width = 1920, height = 1080;
            characteristic('dimensionschanged',{horizontal:width,vertical:height,preferredWidth:width,
                preferredHeight:height,safeAreaLeft:0,safeAreaTop:0,safeAreaRight:width,
                safeAreaBottom:height,supportsCustomResolution:true});
        };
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
        bridge = candidates.lazy.compactMap(BridgePath.init).first
        report("Remote candidates: \(candidates.count), bridge fallback: \(bridge != nil)")
        var routes = candidates
        if let bridge { routes.insert(bridge.candidate,at:0) }
        let json = String(decoding:try JSONEncoder().encode(routes),as:UTF8.self)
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
        var previous = ""
        var previousMessages = ""
        while true {
            let state = try await run("""
            const connection = peer.connectionState;
            const video = document.querySelector('video');
            const state = [connection,peer.iceConnectionState,channels.control.readyState,channels.message.readyState].join('/');
            const messages = JSON.stringify(window.observedMessages);
            if (['closed','failed','disconnected'].includes(connection) || video.readyState < 2)
                return state + '|' + messages + '|waiting';

            const parts = [video.videoWidth + ' × ' + video.videoHeight];
            try {
                const stats = await peer.getStats();
                stats.forEach(r => {
                    if (r.type !== 'inbound-rtp' || (r.kind || r.mediaType) !== 'video') return;
                    const old = window.previousVideo;
                    window.previousVideo = r;
                    if (old && old.id === r.id && r.timestamp > old.timestamp) {
                        const ms = r.timestamp - old.timestamp;
                        const fps = (r.framesDecoded - old.framesDecoded) * 1000 / ms;
                        const rate = (r.bytesReceived - old.bytesReceived) * 0.008 / ms;
                        if (Number.isFinite(fps) && fps >= 0) parts.push(fps.toFixed(1) + ' decoded fps');
                        if (Number.isFinite(rate) && rate >= 0) parts.push(rate.toFixed(1) + ' Mbps');
                    }
                    if (Number.isFinite(r.framesDropped)) parts.push(r.framesDropped + ' dropped total');
                });
            } catch {}
            return state + '|' + messages + '|playing:' + parts.join(' · ');
            """)
            let fields = state.split(separator:"|",maxSplits:2)
            guard fields.count == 3 else { throw Failure.invalidResult }
            let connection = String(fields[0])
            let messages = String(fields[1])
            if messages != previousMessages {
                report("message totals " + messages)
                previousMessages = messages
            }
            let playback = fields[2]
            if connection != previous {
                report("peer/ICE/control/message " + connection)
                previous = connection
            }
            if connection.hasPrefix("closed/") { return }
            if connection.hasPrefix("failed/") { throw Failure.disconnected }
            try Task.checkCancellation()
            if playback.hasPrefix("playing:") {
                if waiting > 0 { report("video resumed") }
                waiting = 0
                onStats?(String(playback.dropFirst(8)))
            } else {
                if waiting == 0 { report("waiting for video") }
                waiting += 1
                onStats?("Waiting for video…")
            }
            if waiting > 30 { report("video timeout"); throw Failure.timeout }
            try await Task.sleep(for:.seconds(1))
        }
    }

    func sendPad(_ pad: PadSample, sequence: UInt32, milliseconds: Double) async throws {
        let bytes = pad.packet(sequence: sequence, milliseconds: milliseconds)
        _ = try await run("""
        const channel = channels.input;
        if (channel.readyState !== 'open') throw Error('Input unavailable');
        channel.send(new Uint8Array(bytes));
        return 'ok';
        """, arguments: ["bytes": Array(bytes).map(Int.init)])
    }

    func close() async {
        bridge = nil
        _ = try? await surface.evaluateJavaScript("window.peer?.close(); document.body.replaceChildren();")
    }
}
