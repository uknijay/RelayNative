import Darwin
import Foundation

/// A local ICE candidate for WebKit versions that gather only the default interface.
/// A connected UDP socket leaves routing to macOS. Only local clients can send
/// to the loopback endpoint. The media and ICE datagrams remain opaque.
public final class BridgePath: @unchecked Sendable {
    public let candidate: XHomeICECandidate
    private let sources: [DispatchSourceRead]

    private static func address(_ ip: String, _ port: UInt16) -> sockaddr_in {
        var value = sockaddr_in()
        value.sin_family = sa_family_t(AF_INET)
        value.sin_len = UInt8(MemoryLayout<sockaddr_in>.size)
        value.sin_port = port.bigEndian
        value.sin_addr.s_addr = inet_addr(ip)
        return value
    }

    private static func onBridge(_ ip: String) -> Bool {
        var head: UnsafeMutablePointer<ifaddrs>?
        guard getifaddrs(&head) == 0, let head else { return false }
        defer { freeifaddrs(head) }
        let target = inet_addr(ip)
        for item in sequence(first:head,next:{ $0.pointee.ifa_next }) {
            let row = item.pointee
            guard String(cString:row.ifa_name).hasPrefix("bridge"),
                  let addr = row.ifa_addr, addr.pointee.sa_family == AF_INET,
                  let mask = row.ifa_netmask else { continue }
            let local = addr.withMemoryRebound(to:sockaddr_in.self,capacity:1) { $0.pointee.sin_addr.s_addr }
            let bits = mask.withMemoryRebound(to:sockaddr_in.self,capacity:1) { $0.pointee.sin_addr.s_addr }
            if local != target && (local & bits) == (target & bits) && target & ~bits != ~bits { return true }
        }
        return false
    }

    public init?(_ remote: XHomeICECandidate) {
        var fields = remote.candidate.split(separator:" ").map(String.init)
        guard fields.count >= 8, fields[2].lowercased() == "udp", fields[5] == "9002",
              fields[4].hasPrefix("192.168."), IPv4AddressCheck.valid(fields[4]),
              Self.onBridge(fields[4]) else { return nil }
        let front = socket(AF_INET,SOCK_DGRAM,IPPROTO_UDP)
        let back = socket(AF_INET,SOCK_DGRAM,IPPROTO_UDP)
        var success = false
        defer { if !success { if front >= 0 { Darwin.close(front) }; if back >= 0 { Darwin.close(back) } } }
        guard front >= 0, back >= 0 else { return nil }
        var local = Self.address("127.0.0.1",0)
        var xbox = Self.address(fields[4],9002)
        var length = socklen_t(MemoryLayout<sockaddr_in>.size)
        guard withUnsafePointer(to:&local, { p in p.withMemoryRebound(to:sockaddr.self,capacity:1) { bind(front,$0,length) } }) == 0,
              withUnsafeMutablePointer(to:&local, { p in p.withMemoryRebound(to:sockaddr.self,capacity:1) { getsockname(front,$0,&length) } }) == 0,
              withUnsafePointer(to:&xbox, { p in p.withMemoryRebound(to:sockaddr.self,capacity:1) { connect(back,$0,length) } }) == 0 else { return nil }
        fields[0] = "candidate:889901"
        fields[3] = "16777215"
        fields[4] = "127.0.0.1"
        fields[5] = String(UInt16(bigEndian:local.sin_port))
        candidate = XHomeICECandidate(candidate:fields.prefix(8).joined(separator:" "),sdpMid:remote.sdpMid,sdpMLineIndex:remote.sdpMLineIndex)
        let queue = DispatchQueue(label:"Relay.bridge",qos:.userInteractive)
        let downstream = DispatchSource.makeReadSource(fileDescriptor:front,queue:queue)
        let upstream = DispatchSource.makeReadSource(fileDescriptor:back,queue:queue)
        var client = sockaddr_in()
        var buffer = [UInt8](repeating:0,count:65536)
        downstream.setEventHandler {
            var source = sockaddr_in()
            let count = withUnsafeMutablePointer(to:&source) { p in
                p.withMemoryRebound(to:sockaddr.self,capacity:1) { recvfrom(front,&buffer,65536,MSG_DONTWAIT,$0,&length) }
            }
            guard count > 0 else { return }
            client = source
            _ = send(back,buffer,count,MSG_DONTWAIT)
        }
        upstream.setEventHandler {
            let count = recv(back,&buffer,65536,MSG_DONTWAIT)
            guard count > 0, client.sin_port != 0 else { return }
            _ = withUnsafePointer(to:&client) { p in
                p.withMemoryRebound(to:sockaddr.self,capacity:1) { sendto(front,buffer,count,MSG_DONTWAIT,$0,length) }
            }
        }
        downstream.setCancelHandler { Darwin.close(front) }
        upstream.setCancelHandler { Darwin.close(back) }
        sources = [downstream,upstream]
        success = true
        sources.forEach { $0.resume() }
    }

    deinit { sources.forEach { $0.cancel() } }
}

private enum IPv4AddressCheck {
    static func valid(_ ip:String) -> Bool {
        var value = in_addr()
        return inet_pton(AF_INET,ip,&value) == 1
    }
}
