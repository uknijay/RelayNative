import Foundation
import Darwin

public struct LinkSample: Sendable {
    public let sequence: Int
    public let milliseconds: Double
    init?(_ line: Substring) {
        guard let seq = line.range(of: "icmp_seq="), let time = line.range(of: "time="),
              let number = Int(line[seq.upperBound...].prefix(while: { $0.isNumber })),
              let ms = Double(line[time.upperBound...].prefix(while: { $0.isNumber || $0 == "." })),
              ms.isFinite, ms >= 0 else { return nil }
        sequence = number
        milliseconds = ms
    }
}

public struct LinkReport: Sendable {
    public let values: [Double]
    public let sent: Int
    public let interface: String
    public var missing: Int { sent - values.count }
    public var median: Double? { percentile(0.5) }
    public var p95: Double? { percentile(0.95) }
    private func percentile(_ fraction: Double) -> Double? {
        guard !values.isEmpty else { return nil }
        return values.sorted()[Int(ceil(Double(values.count) * fraction)) - 1]
    }
    init(output: String, sent: Int, interface: String) {
        var seen = Set<Int>()
        self.sent = sent
        self.interface = interface
        var replies = [Double]()
        for line in output.split(separator: "\n") {
            guard let sample = LinkSample(line), sample.sequence < sent else { continue }
            if seen.insert(sample.sequence).inserted { replies.append(sample.milliseconds) }
        }
        values = replies
    }
}

public enum ProbeError: LocalizedError {
    case invalidAddress, unavailable
    public var errorDescription: String? {
        switch self {
        case .invalidAddress: return "Enter a private IPv4 address for your Xbox."
        case .unavailable: return "The network check could not run. Check your connection and try again."
        }
    }
}

public enum LinkProbe {
    public static func local(_ ip: String) -> Bool {
        var address = in_addr()
        guard !ip.utf8.contains(0), inet_pton(AF_INET, ip, &address) == 1 else { return false }
        let n = UInt32(bigEndian: address.s_addr)
        return n >> 24 == 10 || n >> 20 == 0xac1 || n >> 16 == 0xc0a8
    }
    public static func measure(_ ip: String) async throws -> LinkReport {
        guard local(ip) else { throw ProbeError.invalidAddress }
        return try await Task.detached(priority: .utility) {
            func run(_ name: String, _ arguments: [String]) throws -> String {
                let p = Process(), pipe = Pipe()
                p.executableURL = URL(fileURLWithPath: "/sbin/" + name)
                p.arguments = arguments
                p.environment = ["LC_ALL": "C"]
                p.standardOutput = pipe
                p.standardError = FileHandle.nullDevice
                try p.run()
                let data = pipe.fileHandleForReading.readDataToEndOfFile()
                p.waitUntilExit()
                guard p.terminationStatus == 0 || (name == "ping" && p.terminationStatus == 2)
                    else { throw ProbeError.unavailable }
                return String(decoding: data, as: UTF8.self)
            }
            let route = try run("route", ["-n","get",ip])
            var device = "Unknown"
            for line in route.components(separatedBy: "\n") where line.contains("interface:") {
                device = String(line.split(separator: " ").last ?? "Unknown")
            }
            let output = try run("ping", ["-n","-c","20","-i","0.5","-W","1000","-t","13",ip])
            guard output.contains("20 packets transmitted") else { throw ProbeError.unavailable }
            return LinkReport(output: output, sent: 20, interface: device)
        }.value
    }
}
