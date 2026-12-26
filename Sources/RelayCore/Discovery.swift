import Darwin
import Foundation

public struct Console: Identifiable, Sendable {
    public let id: String
    public let name: String
    public let address: String

    public init(id: String, name: String, address: String) {
        self.id = id
        self.name = name
        self.address = address
    }
}

/// Finds active consoles on the local IPv4 network using SmartGlass discovery.
public enum Discovery {
    private static let port: UInt16 = 5050

    // SmartGlass Simple Message header followed by flags, client type, and version range.
    // https://openxbox.org/smartglass-documentation/simple_message/
    static let request: [UInt8] = [
        0xdd, 0x00, 0x00, 0x0a, 0x00, 0x00,
        0x00, 0x00, 0x00, 0x00, 0x00, 0x03, 0x00, 0x00, 0x00, 0x02
    ]

    /// Broadcasts discovery requests and collects replies for two seconds.
    public static func scan() async throws -> [Console] {
        try Task.checkCancellation()

        let socket = Darwin.socket(AF_INET, SOCK_DGRAM, IPPROTO_UDP)
        guard socket >= 0 else { throw socketError() }
        defer { Darwin.close(socket) }

        var enabled: Int32 = 1
        guard setsockopt(socket, SOL_SOCKET, SO_BROADCAST, &enabled, socklen_t(MemoryLayout<Int32>.size)) == 0 else {
            throw socketError()
        }

        var destination = sockaddr_in()
        destination.sin_len = UInt8(MemoryLayout<sockaddr_in>.size)
        destination.sin_family = sa_family_t(AF_INET)
        destination.sin_port = port.bigEndian
        destination.sin_addr = in_addr(s_addr: INADDR_BROADCAST)

        // A limited broadcast can leave on Wi-Fi only when Internet Sharing is on.
        let targets = broadcastAddresses()
        func sendDiscovery() throws {
            var sent = false
            var failure: Error = socketError(ENETUNREACH)
            for target in targets {
                destination.sin_addr.s_addr = target
                do { try broadcast(from: socket, to: &destination); sent = true }
                catch { failure = error }
            }
            if !sent { throw failure }
        }
        let clock = ContinuousClock()
        let start = clock.now
        let deadline = start.advanced(by: .seconds(2))
        var retryAt: ContinuousClock.Instant? = start.advanced(by: .milliseconds(350))
        var consoles: [String: Console] = [:]
        var buffer = [UInt8](repeating: 0, count: 65_507)
        try sendDiscovery()

        while clock.now < deadline {
            try Task.checkCancellation()
            if let retry = retryAt, clock.now >= retry {
                try sendDiscovery()
                retryAt = nil
            }

            // Bound work per iteration so unrelated traffic cannot extend the scan.
            for _ in 0..<64 {
                var sender = sockaddr_in()
                var senderLength = socklen_t(MemoryLayout<sockaddr_in>.size)
                let count = buffer.withUnsafeMutableBytes { bytes in
                    withUnsafeMutablePointer(to: &sender) { pointer in
                        pointer.withMemoryRebound(to: sockaddr.self, capacity: 1) {
                            recvfrom(socket, bytes.baseAddress, bytes.count, MSG_DONTWAIT, $0, &senderLength)
                        }
                    }
                }
                if count < 0 {
                    let code = errno
                    if code == EAGAIN || code == EWOULDBLOCK { break }
                    if code == EINTR { continue }
                    throw socketError(code)
                }

                guard sender.sin_family == sa_family_t(AF_INET) else { continue }
                var host = [CChar](repeating: 0, count: Int(INET_ADDRSTRLEN))
                guard inet_ntop(AF_INET, &sender.sin_addr, &host, socklen_t(INET_ADDRSTRLEN)) != nil,
                      let console = parseResponse(buffer.prefix(count), address: String(decoding: host.prefix { $0 != 0 }.map { UInt8(bitPattern: $0) }, as: UTF8.self))
                else { continue }
                consoles[console.id] = console
            }

            try await clock.sleep(until: min(deadline, clock.now.advanced(by: .milliseconds(40))))
        }

        return consoles.values.sorted { ($0.name, $0.id) < ($1.name, $1.id) }
    }

    private static func broadcastAddresses() -> Set<UInt32> {
        var list: UnsafeMutablePointer<ifaddrs>?
        guard getifaddrs(&list) == 0, let first = list else { return [INADDR_BROADCAST] }
        defer { freeifaddrs(first) }
        var results = Set<UInt32>()
        var node = list
        while let entry = node?.pointee {
            node = entry.ifa_next
            let name = String(cString: entry.ifa_name)
            let flags = Int32(entry.ifa_flags)
            guard name.hasPrefix("en") || name.hasPrefix("bridge"),
                  flags & IFF_UP != 0, flags & IFF_BROADCAST != 0,
                  entry.ifa_addr?.pointee.sa_family == sa_family_t(AF_INET),
                  let target = entry.ifa_dstaddr, target.pointee.sa_family == sa_family_t(AF_INET) else { continue }
            let address = target.withMemoryRebound(to: sockaddr_in.self, capacity: 1) { $0.pointee.sin_addr.s_addr }
            results.insert(address)
        }
        return results.isEmpty ? [INADDR_BROADCAST] : results
    }

    static func parseResponse(_ bytes: ArraySlice<UInt8>, address: String) -> Console? {
        var reader = PacketReader(remaining: bytes)
        guard reader.uint16() == 0xdd01,
              let payloadLength = reader.uint16(),
              let version = reader.uint16(), version == 0 || version == 2,
              payloadLength == reader.remaining.count,
              reader.take(6) != nil, // Device flags and client type.
              let name = reader.string(), !name.isEmpty,
              let uuidText = reader.string(), let uuid = UUID(uuidString: uuidText),
              reader.take(4) != nil, // Last error.
              let certificateLength = reader.uint16(),
              certificateLength == reader.remaining.count
        else { return nil }

        return Console(id: uuid.uuidString.lowercased(), name: name, address: address)
    }

    private static func broadcast(from socket: Int32, to destination: inout sockaddr_in) throws {
        let count = request.withUnsafeBytes { bytes in
            withUnsafePointer(to: &destination) { pointer in
                pointer.withMemoryRebound(to: sockaddr.self, capacity: 1) {
                    sendto(socket, bytes.baseAddress, bytes.count, 0, $0, socklen_t(MemoryLayout<sockaddr_in>.size))
                }
            }
        }
        guard count >= 0 else { throw socketError() }
        guard count == request.count else { throw socketError(EIO) }
    }

    private static func socketError(_ code: Int32 = errno) -> POSIXError {
        POSIXError(POSIXErrorCode(rawValue: code) ?? .EIO)
    }
}

private struct PacketReader {
    var remaining: ArraySlice<UInt8>

    mutating func take(_ count: Int) -> ArraySlice<UInt8>? {
        guard count <= remaining.count else { return nil }
        let field = remaining.prefix(count)
        remaining = remaining.dropFirst(count)
        return field
    }

    mutating func uint16() -> Int? {
        guard let field = take(2) else { return nil }
        return (Int(field[field.startIndex]) << 8) | Int(field[field.startIndex + 1])
    }

    mutating func string() -> String? {
        guard let length = uint16(),
              let field = take(length), !field.contains(0),
              take(1)?.first == 0
        else { return nil }
        return String(bytes: field, encoding: .utf8)
    }
}
