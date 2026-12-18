import Foundation

/* What the collector would refuse is left out or cut here, with a warning, so one bad property
   never costs the whole event. Lengths count UTF-16 units, as the collector's checks do. */
enum Sanitize {
    typealias Problem = (String) -> Void

    static func screenName(_ raw: String, _ problem: Problem) -> String? {
        let name = clip(printable(raw), Limits.screenNameMaxLength)
        if name.isEmpty { problem("A screen name must not be empty.") }
        return name.isEmpty ? nil : name
    }

    static func eventName(_ raw: String, _ problem: Problem) -> String? {
        if raw.utf16.count <= Limits.eventNameMaxLength,
           matches(raw, first: alnum, rest: alnum.union(["_", ".", ":", "-"])) {
            return raw
        }
        problem(
            "\"\(raw)\" is not an event name: up to \(Limits.eventNameMaxLength) letters, digits, _ . : or -, starting with a letter or digit."
        )
        return nil
    }

    static func propertyKey(_ raw: String, _ problem: Problem) -> Bool {
        let letters = Set("abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ_")
        if raw.utf16.count <= Limits.propertyKeyMaxLength,
           matches(raw, first: letters, rest: alnum.union(["_", ".", "-"])),
           !raw.lowercased().hasPrefix("invisit_") {
            return true
        }
        problem("Property \"\(raw)\" was left out: its name is not allowed.")
        return false
    }

    static func properties(_ raw: [String: any InvisitValue]?, _ problem: Problem) -> Properties? {
        guard let raw, !raw.isEmpty else { return nil }
        var kept: Properties = [:]
        // Sorted, so which properties survive the cap does not depend on dictionary order.
        for key in raw.keys.sorted() {
            guard propertyKey(key, problem), let value = propertyValue(key, raw[key]!, problem) else {
                continue
            }
            if kept.count == Limits.maxProperties {
                problem("Only \(Limits.maxProperties) properties are kept.")
                break
            }
            kept[key] = value
        }
        return kept.isEmpty ? nil : kept
    }

    static func propertyValue(_ key: String, _ raw: any InvisitValue, _ problem: Problem) -> PropertyValue? {
        switch PropertyValue(raw) {
        case nil:
            problem("Property \"\(key)\" was left out: only strings, numbers, booleans, dates and nil are kept.")
            return nil
        case .double(let number) where !number.isFinite:
            problem("Property \"\(key)\" was left out: \(number) is not a finite number.")
            return nil
        case .string(let string):
            return .string(clip(string, Limits.propertyValueMaxLength))
        case let value:
            return value
        }
    }

    static func userId(_ raw: String, _ problem: Problem) -> String? {
        if !raw.isEmpty, raw.utf16.count <= Limits.userIdMaxLength { return raw }
        problem("A user id must be 1 to \(Limits.userIdMaxLength) characters.")
        return nil
    }

    /* A version or model is shown as text: control characters go, and it is cut to fit. */
    static func label(_ raw: String?, _ maxLength: Int) -> String? {
        guard let raw else { return nil }
        let value = clip(printable(raw), maxLength)
        return value.isEmpty ? nil : value
    }

    /* com.example.app, as the contract's pattern has it, or nothing. */
    static func bundleId(_ raw: String?) -> String? {
        guard let raw, raw.utf16.count <= Limits.bundleIdMaxLength else { return nil }
        let parts = raw.split(separator: ".", omittingEmptySubsequences: false)
        let allowed = alnum.union(["_", "-"])
        let valid = parts.count >= 2 && parts.allSatisfy { !$0.isEmpty && $0.allSatisfy(allowed.contains) }
        return valid ? raw : nil
    }

    /* tr-TR or en_US; anything else is left out rather than refused with the batch. */
    static func locale(_ raw: String?) -> String? {
        guard let raw, raw.utf16.count <= Limits.localeMaxLength else { return nil }
        let parts = raw.split(separator: "-", omittingEmptySubsequences: false)
            .flatMap { $0.split(separator: "_", omittingEmptySubsequences: false) }
        guard let language = parts.first, (2...8).contains(language.count),
              language.allSatisfy({ $0.isASCII && $0.isLetter }) else { return nil }
        let valid = parts.dropFirst().allSatisfy { (1...8).contains($0.count) && $0.allSatisfy(alnum.contains) }
        return valid ? raw : nil
    }

    static func timezone(_ raw: String?) -> String? {
        guard let raw, raw.utf16.count <= Limits.timezoneMaxLength else { return nil }
        let allowed = alnum.union(["_", "+", "-"])
        let parts = raw.split(separator: "/", omittingEmptySubsequences: false)
        return parts.allSatisfy({ !$0.isEmpty && $0.allSatisfy(allowed.contains) }) ? raw : nil
    }

    /* Cut to at most `maxUTF16` units without splitting a character. */
    static func clip(_ value: String, _ maxUTF16: Int) -> String {
        guard value.utf16.count > maxUTF16 else { return value }
        var count = 0
        var end = value.startIndex
        for index in value.indices {
            let width = value[index].utf16.count
            if count + width > maxUTF16 { break }
            count += width
            end = value.index(after: index)
        }
        return String(value[..<end])
    }

    static func printable(_ value: String) -> String {
        let kept = value.unicodeScalars.filter { $0.value >= 0x20 && $0.value != 0x7f }
        return String(String.UnicodeScalarView(kept)).trimmingCharacters(in: .whitespaces)
    }

    private static let alnum = Set("abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789")

    private static func matches(_ value: String, first: Set<Character>, rest: Set<Character>) -> Bool {
        guard let head = value.first, first.contains(head) else { return false }
        return value.dropFirst().allSatisfy(rest.contains)
    }
}
