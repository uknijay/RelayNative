import Testing
@testable import RelayCore

@Test func physicalReport() {
    var pad = PadSample()
    pad.pressed = [.a,.up,.rs]
    pad.left = [-2,1]
    pad.triggers = [.nan,2]
    let packet = Array(pad.packet(sequence: 258, milliseconds: 1))
    #expect(packet.count == 38)
    #expect(Array(packet.prefix(6)) == [2,0,2,1,0,0])
    #expect(Array(packet[12..<22]) == [240,63,1,0,16,129,1,128,255,127])
    #expect(Array(packet[26..<34]) == [0,0,255,255,129,16,14,0])
    #expect(packet.suffix(4).allSatisfy { $0 == 0 })
}
