import Foundation

/* Plain JSON, with numbers as Double so 4 and 4.0 compare equal. */
indirect enum JSONValue: Equatable, Decodable {
    case null, bool(Bool), number(Double), string(String), array([JSONValue]), object([String: JSONValue])

    init(from decoder: any Decoder) throws {
        let value = try decoder.singleValueContainer()
        if value.decodeNil() { self = .null }
        else if let bool = try? value.decode(Bool.self) { self = .bool(bool) }
        else if let number = try? value.decode(Double.self) { self = .number(number) }
        else if let string = try? value.decode(String.self) { self = .string(string) }
        else if let array = try? value.decode([JSONValue].self) { self = .array(array) }
        else { self = .object(try value.decode([String: JSONValue].self)) }
    }

    static func parse(_ data: Data) throws -> JSONValue { try JSONDecoder().decode(JSONValue.self, from: data) }

    subscript(key: String) -> JSONValue? {
        if case .object(let object) = self { return object[key] }
        return nil
    }

    var string: String? { if case .string(let value) = self { return value }; return nil }
    var array: [JSONValue]? { if case .array(let value) = self { return value }; return nil }
    var object: [String: JSONValue]? { if case .object(let value) = self { return value }; return nil }

    func data() throws -> Data {
        try JSONSerialization.data(withJSONObject: foundation, options: [.fragmentsAllowed])
    }

    private var foundation: Any {
        switch self {
        case .null: NSNull()
        case .bool(let value): value
        case .number(let value): value
        case .string(let value): value
        case .array(let value): value.map(\.foundation)
        case .object(let value): value.mapValues(\.foundation)
        }
    }
}

/* The subset of JSON Schema the exported app contract uses; enough to say a batch is one the
   collector's schema accepts. Unknown keywords fail loudly, so the contract cannot outgrow it. */
struct JSONSchema {
    let root: JSONValue

    func errors(_ value: JSONValue) -> [String] {
        var errors: [String] = []
        check(value, root, "$", &errors)
        return errors
    }

    private static let known: Set<String> = [
        "$schema", "$id", "title", "type", "const", "enum", "pattern", "format", "minLength", "maxLength",
        "minimum", "maximum", "required", "properties", "additionalProperties", "patternProperties",
        "items", "minItems", "maxItems", "anyOf",
    ]

    private func check(_ value: JSONValue, _ schema: JSONValue, _ path: String, _ errors: inout [String]) {
        guard let rules = schema.object else { return }
        for keyword in rules.keys where !Self.known.contains(keyword) {
            errors.append("\(path): the test does not know the keyword \(keyword)")
        }
        if let options = rules["anyOf"]?.array {
            let matches = options.contains { option in
                var inner: [String] = []
                check(value, option, path, &inner)
                return inner.isEmpty
            }
            if !matches { errors.append("\(path): matches none of anyOf") }
        }
        if let type = rules["type"]?.string, !Self.matches(value, type) {
            errors.append("\(path): not a \(type)")
            return
        }
        if let constant = rules["const"], constant != value { errors.append("\(path): not \(constant)") }
        if let allowed = rules["enum"]?.array, !allowed.contains(value) { errors.append("\(path): not in enum") }
        switch value {
        case .string(let string): checkString(string, rules, path, &errors)
        case .number(let number):
            if case .number(let min) = rules["minimum"], number < min { errors.append("\(path): below \(min)") }
            if case .number(let max) = rules["maximum"], number > max { errors.append("\(path): above \(max)") }
        case .array(let items):
            if case .number(let min) = rules["minItems"], Double(items.count) < min { errors.append("\(path): too few") }
            if case .number(let max) = rules["maxItems"], Double(items.count) > max { errors.append("\(path): too many") }
            if let item = rules["items"] {
                for (i, element) in items.enumerated() { check(element, item, "\(path)[\(i)]", &errors) }
            }
        case .object(let object): checkObject(object, rules, path, &errors)
        default: break
        }
    }

    private func checkString(_ string: String, _ rules: [String: JSONValue], _ path: String, _ errors: inout [String]) {
        let length = Double(string.utf16.count)
        if case .number(let min) = rules["minLength"], length < min { errors.append("\(path): too short") }
        if case .number(let max) = rules["maxLength"], length > max { errors.append("\(path): too long") }
        if let pattern = rules["pattern"]?.string, !Self.test(pattern, string) {
            errors.append("\(path): \"\(string)\" does not match \(pattern)")
        }
        if rules["format"]?.string == "date-time", !Self.test(
            #"^\d{4}-\d{2}-\d{2}T\d{2}:\d{2}:\d{2}(\.\d+)?(Z|[+-]\d{2}:\d{2})$"#, string) {
            errors.append("\(path): not a date-time")
        }
    }

    private func checkObject(_ object: [String: JSONValue], _ rules: [String: JSONValue], _ path: String, _ errors: inout [String]) {
        let properties = rules["properties"]?.object ?? [:]
        let patterns = rules["patternProperties"]?.object ?? [:]
        for case .string(let key) in rules["required"]?.array ?? [] where object[key] == nil {
            errors.append("\(path): missing \(key)")
        }
        for (key, child) in object {
            var known = false
            if let schema = properties[key] {
                known = true
                check(child, schema, "\(path).\(key)", &errors)
            }
            for (pattern, schema) in patterns where Self.test(pattern, key) {
                known = true
                check(child, schema, "\(path).\(key)", &errors)
            }
            if !known, rules["additionalProperties"] == .bool(false) {
                errors.append("\(path): unknown property \(key)")
            }
        }
    }

    private static func matches(_ value: JSONValue, _ type: String) -> Bool {
        switch (type, value) {
        case ("null", .null), ("boolean", .bool), ("number", .number), ("string", .string),
             ("array", .array), ("object", .object): true
        case ("integer", .number(let number)): number.rounded() == number
        default: false
        }
    }

    private static func test(_ pattern: String, _ value: String) -> Bool {
        guard let regex = try? NSRegularExpression(pattern: pattern) else { return false }
        return regex.firstMatch(in: value, range: NSRange(value.startIndex..., in: value)) != nil
    }
}
