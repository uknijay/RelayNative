import Testing
import Darwin
@testable import RelayCore
struct ProbeTests {
    @Test func testAddresses() {
        for ip in ["172.16.1.2","172.31.255.1","10.1.0.2","192.168.1.1"] { #expect(LinkProbe.local(ip)) }
        for ip in ["172.32.0.1","127.0.0.1","-f","8.8.8.8","10.0.1.1\0x","10.999.1.1"] { #expect(!LinkProbe.local(ip)) }
    }
    @Test func testDuplicateAndTimeout() {
        let r = LinkReport(output:"icmp_seq=1 ttl=64 time=2.15 ms\nicmp_seq=1 ttl=64 time=99 ms\nRequest timeout\nicmp_seq=3 ttl=64 time=45 ms",sent:4,interface:"en0")
        #expect(r.missing == 2)
        #expect(r.p95 == 45)
        #expect(r.values == [2.15,45])
        #expect(LinkReport(output:"",sent:20,interface:"en0").median == nil)
    }
    @Test func testLive() async throws {
        guard let raw = getenv("RELAY_TEST_XBOX") else { return }
        let ip = String(cString: raw)
        let result = try await LinkProbe.measure(ip)
        print(result.interface, result.values.count, result.median as Any, result.p95 as Any)
        #expect(result.median != nil)
    }
}
