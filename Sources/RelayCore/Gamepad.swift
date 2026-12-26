import Foundation

/// One physical pad. Axes use positive up, matching Apple's Game Controller framework.
public struct PadSample: Sendable {
    public enum Button: Int, Sendable, CaseIterable {
        case guide = 1, menu, view, a, b, x, y, up, down, left, right, lb, rb, ls, rs
        var physicalBit: Int { [10,4,5,12,13,14,15,0,1,2,3,8,9,6,7][rawValue-1] }
    }
    public var pressed: Set<Button> = []
    public var left = SIMD2<Float>.zero
    public var right = SIMD2<Float>.zero
    public var triggers = SIMD2<Float>.zero
    public init() {}

    public func packet(sequence: UInt32, milliseconds: Double) -> Data {
        var bytes = Data(capacity: 38)
        func append<T: FixedWidthInteger>(_ value: T) {
            withUnsafeBytes(of: value.littleEndian) { bytes.append(contentsOf: $0) }
        }
        append(UInt16(2))
        append(sequence)
        append(milliseconds.bitPattern)
        append(UInt8(1))
        append(UInt8(0))
        var buttons: UInt16 = 0
        var physical: UInt32 = 0
        for key in pressed {
            buttons |= 1 << key.rawValue
            physical |= 1 << key.physicalBit
        }
        append(buttons)
        for (i,axis) in [left.x,left.y,right.x,right.y].enumerated() {
            let value = Int16(axis.isFinite ? max(-1,min(1,axis))*32767 : 0)
            if value != 0 { physical |= 1 << (18+i) }
            append(value)
        }
        for (i,trigger) in [triggers.x,triggers.y].enumerated() {
            let value = UInt16(trigger.isFinite ? max(0,min(1,trigger))*65535 : 0)
            if value != 0 { physical |= 1 << (16+i) }
            append(value)
        }
        append(physical)
        append(UInt32(0))
        return bytes
    }
}
