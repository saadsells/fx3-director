import Foundation

/// Sony's PTP extension: codes, the property blob, and human-readable values.
enum Op {
    static let getObject: UInt16 = 0x1009
    static let sdioConnect: UInt16 = 0x9201
    static let getExtDeviceInfo: UInt16 = 0x9202
    static let setProp: UInt16 = 0x9205
    static let control: UInt16 = 0x9207
    static let getAllProps: UInt16 = 0x9209
}
enum Code {
    static let battery: UInt16 = 0xD218
    static let recState: UInt16 = 0xD21D
    static let mediaTime: UInt16 = 0xD24A
    static let overheat: UInt16 = 0xD251
    static let priority: UInt16 = 0xD25A
    static let movieButton: UInt16 = 0xD2C8
    static let liveViewHandle: UInt32 = 0xFFFF_C002
}

/// Settings the app exposes. Order matters: later ones can depend on earlier ones.
enum Setting: String, CaseIterable, Codable {
    case mode, profile, wb, kelvin, iris, shutter, iso, focus
    var code: UInt16 {
        switch self {
        case .mode: return 0x500E
        case .profile: return 0xD23F
        case .wb: return 0x5005
        case .kelvin: return 0xD20F
        case .iris: return 0x5007
        case .shutter: return 0xD20D
        case .iso: return 0xD21E
        case .focus: return 0x500A
        }
    }
    var title: String {
        switch self {
        case .mode: return "Mode"
        case .profile: return "Profile"
        case .wb: return "White bal."
        case .kelvin: return "Kelvin"
        case .iris: return "Iris"
        case .shutter: return "Shutter"
        case .iso: return "ISO"
        case .focus: return "Focus"
        }
    }

    func label(_ v: Int64) -> String {
        switch self {
        case .iso:
            let base = v & 0xFFFFFF
            return base == 0xFFFFFF ? "Auto" : "\(base)"
        case .shutter:
            let n = (v >> 16) & 0xFFFF, d = v & 0xFFFF
            if v == 0 || d == 0 { return "Auto" }
            if n == 1 { return "1/\(d)" }
            if n % d == 0 { return "\(n / d)s" }
            if d == 10 { return String(format: "%.1fs", Double(n) / 10) }
            return "\(n)/\(d)"
        case .iris:
            if v <= 0 || v >= 0xFFFD { return "--" }
            return v % 100 == 0 ? "f/\(v / 100)" : String(format: "f/%g", Double(v) / 100)
        case .kelvin: return "\(v)K"
        case .profile:
            if v == 0 { return "Off" }
            if v <= 11 { return "PP\(v)" }
            return (0x41...0x50).contains(v) ? "PPLUT\(v - 0x40)" : "0x\(String(v, radix: 16))"
        case .wb:
            return Self.wbNames[v] ?? "WB 0x\(String(v, radix: 16))"
        case .focus:
            return [1: "MF", 2: "AF-S", 0x8004: "AF-C", 0x8005: "AF-A", 0x8006: "DMF"][v]
                ?? "0x\(String(v, radix: 16))"
        case .mode:
            return [0x8050: "Movie P", 0x8051: "Movie A", 0x8052: "Movie S", 0x8053: "Movie M",
                    // Seen on an FX3A, where one movie mode covers auto and manual.
                    0x8090: "Movie", 0x8091: "S&Q", 0x8000: "Photo auto", 1: "Photo M", 2: "Photo P", 3: "Photo A", 4: "Photo S"][v & 0xFFFF]
                ?? "0x\(String(v, radix: 16))"
        }
    }
    static let wbNames: [Int64: String] = [
        2: "Auto", 4: "Daylight", 6: "Tungsten", 0x8001: "Fluor. warm", 0x8002: "Fluor. cool",
        0x8003: "Fluor. day white", 0x8004: "Fluor. daylight", 0x8010: "Cloudy", 0x8011: "Shade",
        0x8012: "Kelvin", 0x8020: "Custom 1", 0x8021: "Custom 2", 0x8022: "Custom 3", 0x8030: "Underwater"]

    /// Numeric meaning of a label, for nearest-value matching. nil for names.
    static func number(_ label: String) -> Double? {
        var s = label.lowercased().trimmingCharacters(in: .whitespaces)
        for junk in ["f/", "iso", "k", "s"] { s = s.replacingOccurrences(of: junk, with: "") }
        s = s.trimmingCharacters(in: .whitespaces)
        let p = s.split(separator: "/")
        if p.count == 2, let a = Double(p[0]), let b = Double(p[1]), b != 0 { return a / b }
        return Double(s)
    }
}

struct SonyProp {
    var code: UInt16
    var type: UInt16
    var writable: Bool
    var current: Int64
    var options: [Int64]

    /// The camera's own allowed value that best fits a requested label.
    func match(_ wanted: String, for setting: Setting) -> Int64? {
        let usable = options.filter { setting != .iso || ($0 >> 24) & 0xF == 0 }
        if let exact = usable.first(where: { setting.label($0).caseInsensitiveCompare(wanted) == .orderedSame }) { return exact }
        guard [.iso, .shutter, .iris, .kelvin].contains(setting),
              let w = Setting.number(wanted), w > 0 else { return nil }
        let near = usable.compactMap { v in Setting.number(setting.label(v)).map { (v, abs(log2(max($0, 1e-6) / w))) } }
            .min { $0.1 < $1.1 }
        // Within a third of a stop or so; anything further is not what was asked for.
        guard let n = near, n.1 <= (setting == .kelvin ? 0.1 : 0.4) else { return nil }
        return n.0
    }

    func encode(_ v: Int64) -> Data {
        let n = PTP.size(type) ?? 4
        return withUnsafeBytes(of: v.littleEndian) { Data($0.prefix(n)) }
    }
}

enum PTP {
    static func command(_ op: UInt16, _ params: [UInt32], tid: UInt32) -> Data {
        var d = Data()
        func put<T: FixedWidthInteger>(_ v: T) { withUnsafeBytes(of: v.littleEndian) { d.append(contentsOf: $0) } }
        put(UInt32(12 + params.count * 4)); put(UInt16(1)); put(op); put(tid)
        params.forEach { put($0) }
        return d
    }

    static func size(_ type: UInt16) -> Int? {
        switch type {
        case 1, 2: return 1
        case 3, 4: return 2
        case 5, 6: return 4
        case 7, 8: return 8
        case 9, 10: return 16
        default: return nil
        }
    }

    struct Reader {
        let b: [UInt8]; var i = 0
        var left: Int { b.count - i }
        mutating func uint(_ n: Int) -> UInt64? {
            guard left >= n else { return nil }
            var v: UInt64 = 0
            for k in 0..<min(n, 8) { v |= UInt64(b[i + k]) << (8 * UInt64(k)) }
            i += n
            return v
        }
        /// Reads one value. Strings and arrays are skipped and come back as 0.
        mutating func value(_ type: UInt16) -> Int64? {
            if type == 0xFFFF {
                guard let n = uint(1), left >= Int(n) * 2 else { return nil }
                i += Int(n) * 2
                return 0
            }
            if type & 0x4000 != 0 {
                guard let s = PTP.size(type & 0xFF), let n = uint(4), n < 100_000, left >= Int(n) * s else { return nil }
                i += Int(n) * s
                return 0
            }
            guard let s = PTP.size(type), let u = uint(s) else { return nil }
            switch type {
            case 1: return Int64(Int8(truncatingIfNeeded: u))
            case 3: return Int64(Int16(truncatingIfNeeded: u))
            case 5: return Int64(Int32(truncatingIfNeeded: u))
            default: return Int64(truncatingIfNeeded: u)
            }
        }
    }

    /// Parses the reply to 0x9209. Stops, keeping what it has, at anything it can't read.
    static func parseProps(_ data: Data) -> [UInt16: SonyProp] {
        var r = Reader(b: [UInt8](data)), out: [UInt16: SonyProp] = [:]
        guard r.uint(8) != nil else { return out }
        while r.left >= 6 {
            guard let code = r.uint(2), let t = r.uint(2), let getSet = r.uint(1), let enabled = r.uint(1) else { break }
            let type = UInt16(t)
            guard r.value(type) != nil, let cur = r.value(type), let form = r.uint(1) else { break }
            var opts: [Int64] = []
            if form == 1 {
                guard let lo = r.value(type), let hi = r.value(type), let step = r.value(type) else { break }
                if step > 0, hi >= lo, (hi - lo) / step <= 2000 { opts = Array(stride(from: lo, through: hi, by: Int64.Stride(step))) }
            } else if form == 2 {
                guard let list = readList(&r, type) else { break }
                opts = list
                // Newer bodies append a second list. Property codes are all >= 0x5000, so a small number is a count.
                var peek = r
                if let n = peek.uint(2), n < 0x200 {
                    guard let second = readList(&r, type) else { break }
                    if opts.isEmpty { opts = second }
                }
            }
            out[UInt16(code)] = SonyProp(code: UInt16(code), type: type, writable: getSet & 1 == 1 && enabled == 1, current: cur, options: opts)
        }
        return out
    }
    private static func readList(_ r: inout Reader, _ type: UInt16) -> [Int64]? {
        guard let n = r.uint(2) else { return nil }
        var a: [Int64] = []
        for _ in 0..<Int(n) { guard let v = r.value(type) else { return nil }; a.append(v) }
        return a
    }

    /// Live view objects carry a small header; the first word is the JPEG's offset.
    static func jpeg(in data: Data) -> Data? {
        let d = Data(data)
        guard d.count > 4 else { return nil }
        let off = Int(d[0]) | Int(d[1]) << 8 | Int(d[2]) << 16 | Int(d[3]) << 24
        if off >= 0, off + 1 < d.count, d[off] == 0xFF, d[off + 1] == 0xD8 { return Data(d[off...]) }
        guard let s = d.range(of: Data([0xFF, 0xD8, 0xFF])) else { return nil }
        return Data(d[s.lowerBound...])
    }
}
