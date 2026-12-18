import Foundation

enum IDs {
    /* A UUIDv7: the first 48 bits are the instant, so the server reads when a session started from
       its id, and ids sort by time. Lowercase, as the contract's pattern requires. */
    static func uuidv7(at date: Date) -> String {
        var generator = SystemRandomNumberGenerator()
        var bytes = [UInt8](repeating: 0, count: 16)
        let ms = UInt64(max(0, (date.timeIntervalSince1970 * 1_000).rounded(.down)))
        for i in 0..<6 { bytes[i] = UInt8(truncatingIfNeeded: ms >> (8 * (5 - UInt64(i)))) }
        for i in 6..<16 { bytes[i] = generator.next() }
        bytes[6] = (bytes[6] & 0x0f) | 0x70
        bytes[8] = (bytes[8] & 0x3f) | 0x80
        let hex = bytes.map { byte in
            let digits = String(byte, radix: 16)
            return digits.count == 1 ? "0" + digits : digits
        }.joined()
        let parts = [0..<8, 8..<12, 12..<16, 16..<20, 20..<32].map { range in
            let start = hex.index(hex.startIndex, offsetBy: range.lowerBound)
            let end = hex.index(hex.startIndex, offsetBy: range.upperBound)
            return String(hex[start..<end])
        }
        return parts.joined(separator: "-")
    }

    private static let crockford = Array("0123456789ABCDEFGHJKMNPQRSTVWXYZ")

    /* A UUID the invisit SDKs minted, or the ULID a Phase SDK minted. */
    static func isInstallId(_ value: String) -> Bool {
        let chars = Array(value)
        if chars.count == 26 {
            guard let first = chars.first, ("0"..."7").contains(first) else { return false }
            return chars.allSatisfy { crockford.contains($0) }
        }
        guard chars.count == 36 else { return false }
        for (i, char) in chars.enumerated() {
            switch i {
            case 8, 13, 18, 23: if char != "-" { return false }
            case 14: if !("1"..."8").contains(char) { return false }
            case 19: if !"89ab".contains(char) { return false }
            default: if !char.isHexDigit || char.isUppercase { return false }
            }
        }
        return true
    }

    /* When an install id was minted: a UUIDv7's or a ULID's own timestamp. nil for a UUIDv4. */
    static func createdAt(installId: String) -> Date? {
        let chars = Array(installId)
        var ms: UInt64 = 0
        if chars.count == 26 {
            for char in chars.prefix(10) {
                guard let digit = crockford.firstIndex(of: char) else { return nil }
                ms = ms << 5 | UInt64(digit)
            }
        } else if chars.count == 36, chars[14] == "7" {
            for char in chars.prefix(13) where char != "-" {
                guard let digit = char.hexDigitValue else { return nil }
                ms = ms << 4 | UInt64(digit)
            }
        } else {
            return nil
        }
        return Date(timeIntervalSince1970: TimeInterval(ms) / 1_000)
    }
}

enum Timestamp {
    /* 2026-12-17T09:00:00.000Z, computed rather than formatted so no locale or calendar setting of
       the device can change it. */
    static func iso(_ date: Date) -> String {
        let totalMs = Int64((date.timeIntervalSince1970 * 1_000).rounded(.down))
        let ms = ((totalMs % 1_000) + 1_000) % 1_000
        let seconds = (totalMs - ms) / 1_000
        var days = seconds / 86_400
        var rest = seconds - days * 86_400
        if rest < 0 { rest += 86_400; days -= 1 }
        let (year, month, day) = civil(days: days)
        return String(
            format: "%04lld-%02lld-%02lldT%02lld:%02lld:%02lld.%03lldZ",
            year, month, day, rest / 3_600, rest % 3_600 / 60, rest % 60, ms
        )
    }

    /* Howard Hinnant's days-to-civil: the proleptic Gregorian date of a day since 1970-01-01. */
    private static func civil(days: Int64) -> (Int64, Int64, Int64) {
        let z = days + 719_468
        let era = (z >= 0 ? z : z - 146_096) / 146_097
        let doe = z - era * 146_097
        let yoe = (doe - doe / 1_460 + doe / 36_524 - doe / 146_096) / 365
        let doy = doe - (365 * yoe + yoe / 4 - yoe / 100)
        let mp = (5 * doy + 2) / 153
        let day = doy - (153 * mp + 2) / 5 + 1
        let month = mp < 10 ? mp + 3 : mp - 9
        return (yoe + era * 400 + (month <= 2 ? 1 : 0), month, day)
    }
}
