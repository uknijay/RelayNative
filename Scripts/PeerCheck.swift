import WebKit
import RelayCore

@main
struct Check {
    @MainActor static func main() async throws {
        _ = NSApplication.shared
        let renderer = MediaPeer()
        let window = NSWindow(contentRect: NSRect(x:0,y:0,width:320,height:180),styleMask:[.titled],backing:.buffered,defer:false)
        window.title = "Relay · Local video test"
        window.contentView = renderer.surface
        window.orderFront(nil)
        let offer = try await renderer.makeOffer()
        guard offer.contains("m=video"), offer.contains("m=application") else { exit(1) }
        print("Audio/video peer offer created")
        let answer = try await renderer.surface.callAsyncJavaScript("""
        const sender = window.sender = new RTCPeerConnection();
        await sender.setRemoteDescription({type:'offer',sdp:offer});
        const canvas = document.createElement('canvas');
        canvas.width = 320; canvas.height = 180;
        const ctx = canvas.getContext('2d');
        setInterval(() => {
          ctx.fillStyle = '#005636'; ctx.fillRect(0,0,320,180);
          ctx.fillStyle = 'white'; ctx.fillRect(Math.floor(performance.now()/10)%320,60,10,60);
        },33);
        const track = canvas.captureStream(30).getVideoTracks()[0];
        const video = sender.getTransceivers().find(t=>t.receiver.track.kind==='video');
        video.direction = 'sendonly';
        await video.sender.replaceTrack(track);
        await sender.setLocalDescription(await sender.createAnswer());
        for(let i=0;i<60 && sender.iceGatheringState!=='complete';i++) await new Promise(r=>setTimeout(r,80));
        return sender.localDescription.sdp;
        """,arguments:["offer":offer],in:nil,contentWorld:.page)
        guard let answer = answer as? String else { exit(2) }
        try await renderer.accept(answer:answer)
        let ice = try await renderer.gatherCandidates()
        let data = String(decoding:try JSONEncoder().encode(ice),as:UTF8.self)
        _ = try await renderer.surface.callAsyncJavaScript("for(const c of JSON.parse(list)) await sender.addIceCandidate(c);return true;",arguments:["list":data],in:nil,contentWorld:.page)
        for _ in 0..<60 {
            let result = try await renderer.surface.evaluateJavaScript("document.querySelector('video').videoWidth===320 && document.querySelector('video').currentTime>0.15")
            if result as? Bool == true {
                print("Local WebRTC media received and playing at 320 pixels wide")
                await renderer.close()
                return
            }
            try await Task.sleep(for:.milliseconds(150))
        }
        print("No local video")
        exit(3)
    }
}
