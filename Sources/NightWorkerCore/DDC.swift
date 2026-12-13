import Foundation
import IOKit

/// DDC/CI over the Apple Silicon display port service. Lets us read and set
/// brightness (VCP 0x10) and power mode (VCP 0xD6) of an external monitor.
public enum DDC {
    public static let brightness: UInt8 = 0x10
    public static let powerMode: UInt8 = 0xD6

    private typealias CreateFn = @convention(c) (CFAllocator?, io_service_t) -> Unmanaged<AnyObject>?
    private typealias I2CFn = @convention(c) (AnyObject, UInt32, UInt32, UnsafeMutableRawPointer, UInt32) -> Int32

    private static let rtldDefault = UnsafeMutableRawPointer(bitPattern: -2)
    private static let createFn: CreateFn? = {
        guard let s = dlsym(rtldDefault, "IOAVServiceCreateWithService") else { return nil }
        return unsafeBitCast(s, to: CreateFn.self)
    }()
    private static let writeFn: I2CFn? = {
        guard let s = dlsym(rtldDefault, "IOAVServiceWriteI2C") else { return nil }
        return unsafeBitCast(s, to: I2CFn.self)
    }()
    private static let readFn: I2CFn? = {
        guard let s = dlsym(rtldDefault, "IOAVServiceReadI2C") else { return nil }
        return unsafeBitCast(s, to: I2CFn.self)
    }()

    /// One AV service per external display, in registry order.
    public static func externalServices() -> [AnyObject] {
        guard let create = createFn else { return [] }
        var iter: io_iterator_t = 0
        guard IOServiceGetMatchingServices(kIOMainPortDefault, IOServiceMatching("DCPAVServiceProxy"), &iter) == KERN_SUCCESS else { return [] }
        defer { IOObjectRelease(iter) }
        var out: [AnyObject] = []
        while case let entry = IOIteratorNext(iter), entry != 0 {
            defer { IOObjectRelease(entry) }
            let loc = IORegistryEntryCreateCFProperty(entry, "Location" as CFString, kCFAllocatorDefault, 0)?.takeRetainedValue() as? String
            guard loc == "External", let svc = create(kCFAllocatorDefault, entry)?.takeRetainedValue() else { continue }
            out.append(svc)
        }
        return out
    }

    public static func writePacket(vcp: UInt8, value: UInt16) -> [UInt8] {
        var p: [UInt8] = [0x84, 0x03, vcp, UInt8(value >> 8), UInt8(value & 0xFF)]
        p.append(p.reduce(UInt8(0x6E ^ 0x51), ^))
        return p
    }

    public static func readRequestPacket(vcp: UInt8) -> [UInt8] {
        var p: [UInt8] = [0x82, 0x01, vcp]
        p.append(p.reduce(UInt8(0x6E ^ 0x51), ^))
        return p
    }

    /// Parses an 11-byte "get VCP" reply. Returns nil when it is not a valid reply for `vcp`.
    public static func parseReply(_ r: [UInt8], vcp: UInt8) -> (current: Int, max: Int)? {
        guard r.count >= 11, r[2] == 0x02, r[3] == 0x00, r[4] == vcp else { return nil }
        guard r[0..<10].reduce(UInt8(0x50), ^) == r[10] else { return nil }
        return (Int(r[8]) << 8 | Int(r[9]), Int(r[6]) << 8 | Int(r[7]))
    }

    @discardableResult
    public static func write(_ service: AnyObject, vcp: UInt8, value: UInt16) -> Bool {
        guard let write = writeFn else { return false }
        var ok = false
        for _ in 0..<2 {
            var p = writePacket(vcp: vcp, value: value)
            usleep(10_000)
            if write(service, 0x37, 0x51, &p, UInt32(p.count)) == 0 { ok = true }
        }
        return ok
    }

    public static func read(_ service: AnyObject, vcp: UInt8) -> (current: Int, max: Int)? {
        guard let write = writeFn, let read = readFn else { return nil }
        for _ in 0..<4 {
            var req = readRequestPacket(vcp: vcp)
            usleep(10_000)
            guard write(service, 0x37, 0x51, &req, UInt32(req.count)) == 0 else { continue }
            usleep(50_000)
            var reply = [UInt8](repeating: 0, count: 11)
            guard read(service, 0x37, 0x51, &reply, 11) == 0 else { continue }
            if let v = parseReply(reply, vcp: vcp) { return v }
        }
        return nil
    }
}
