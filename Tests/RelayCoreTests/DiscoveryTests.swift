import Testing
@testable import RelayCore

struct DiscoveryTests {
    @Test func testRequestEncoding() {
        #expect(
            Discovery.request ==
            [0xdd, 0x00, 0x00, 0x0a, 0x00, 0x00, 0, 0, 0, 0, 0, 3, 0, 0, 0, 2]
        )
    }

    @Test func testParsesResponseVersionsAndUTF8Name() throws {
        for version: UInt8 in [0, 2] {
            let response = responsePacket(version: version)
            let framed = [UInt8(0xff)] + response
            let console = try #require(Discovery.parseResponse(framed.dropFirst(), address: "192.0.2.40"))
            #expect(console.name == "Xbox salón")
            #expect(console.id == "de305d54-75b4-431b-adb2-eb6b9e546014")
            #expect(console.address == "192.0.2.40")
        }
    }

    @Test func testRejectsAllTruncatedPrefixesAndTrailingBytes() {
        let response = responsePacket()
        for count in 0..<response.count {
            #expect(Discovery.parseResponse(response.prefix(count), address: "192.0.2.40") == nil)
        }
        #expect(Discovery.parseResponse((response + [0])[...], address: "192.0.2.40") == nil)
    }

    @Test func testRejectsInvalidFields() {
        #expect(Discovery.parseResponse(responsePacket(version: 1)[...], address: "192.0.2.40") == nil)

        var response = responsePacket()
        response[1] = 0x00
        #expect(Discovery.parseResponse(response[...], address: "192.0.2.40") == nil)

        response = responsePacket()
        response[14] = 0xff
        #expect(Discovery.parseResponse(response[...], address: "192.0.2.40") == nil)

        response = responsePacket()
        response[14 + "Xbox salón".utf8.count] = 0x01
        #expect(Discovery.parseResponse(response[...], address: "192.0.2.40") == nil)

        response = responsePacket()
        response[17 + "Xbox salón".utf8.count] = 0x47
        #expect(Discovery.parseResponse(response[...], address: "192.0.2.40") == nil)

        response = responsePacket()
        response[response.count - 4] = 0x03
        #expect(Discovery.parseResponse(response[...], address: "192.0.2.40") == nil)
    }

    @Test func testCancelledScanThrowsCancellationError() async {
        let task = Task {
            withUnsafeCurrentTask { $0?.cancel() }
            return try await Discovery.scan()
        }
        await #expect(throws: CancellationError.self) {
            try await task.value
        }
    }

    private func responsePacket(version: UInt8 = 2) -> [UInt8] {
        let name = Array("Xbox salón".utf8)
        let uuid = Array("DE305D54-75B4-431B-ADB2-EB6B9E546014".utf8)
        var payload: [UInt8] = [0, 0, 0, 7, 0, 1, 0, UInt8(name.count)]
        payload += name
        payload += [0, 0, UInt8(uuid.count)]
        payload += uuid
        payload += [0, 0, 0, 0, 0, 0, 2, 0x30, 0x00]
        return [0xdd, 0x01, 0, UInt8(payload.count), 0, version] + payload
    }
}
