import Foundation

/// Constraints specific to the newline-delimited MCP transport. Foundation
/// accepts trailing commas and silently collapses duplicate object members.
/// Check these before decoding, and bound recursion into JSONValue.
enum MCPRequestValidation {
    static func decode(_ data: Data) -> JSONValue? {
        let decoder = JSONDecoder()
        guard !data.contains(0), String(data: data, encoding: .utf8) != nil else { return nil }
        var keys: [Set<String>] = []
        var index = data.startIndex
        var afterComma = false
        while index < data.endIndex {
            let start = index
            let byte = data[index]
            index += 1
            switch byte {
            case 9, 10, 13, 32:
                continue
            case 0x2C: // ,
                afterComma = true
                continue
            case 0x7B, 0x5B: // { [
                guard keys.count < 32 else { return nil }
                keys.append([])
            case 0x7D, 0x5D: // } ]
                guard !afterComma, keys.popLast() != nil else { return nil }
            case 0x22: // quoted string
                while index < data.endIndex {
                    let next = data[index]
                    index += 1
                    if next == 0x22 { break }
                    if next == 0x5C {
                        guard index < data.endIndex else { return nil }
                        index += 1
                    }
                }
                let end = index
                while index < data.endIndex, [9, 10, 13, 32].contains(data[index]) { index += 1 }
                if index < data.endIndex, data[index] == 0x3A {
                    // Decode escapes so "limit" and "\u006cimit" are the same key.
                    guard !keys.isEmpty,
                          let key = try? decoder.decode(String.self, from: data[start..<end]),
                          keys[keys.count - 1].insert(key).inserted else { return nil }
                }
            case 48...57, 45:
                // A long decimal can round to a valid integer in JSONValue.number(Double).
                // Bound precision before that conversion. Integer IDs are checked separately.
                var digits = 0
                var decimal = false
                index = start
                while index < data.endIndex {
                    let next = data[index]
                    if (48...57).contains(next) { digits += 1 }
                    else if next == 46 || next == 69 || next == 101 { decimal = true }
                    else if next != 45 && next != 43 { break }
                    index += 1
                }
                guard !decimal || digits <= 15 else { return nil }
            default:
                break
            }
            afterComma = false
        }
        guard keys.isEmpty else { return nil }
        return try? decoder.decode(JSONValue.self, from: data)
    }

    static func validID(_ id: JSONValue) -> Bool {
        switch id {
        case .string: return true
        case .number(let value):
            return value.rounded() == value && abs(value) <= 9_007_199_254_740_991
        default: return false
        }
    }

    static func validParams(_ params: [String: JSONValue], method: String) -> Bool {
        if let meta = params["_meta"] {
            guard let object = meta.objectValue else { return false }
            if let version = object["io.modelcontextprotocol/protocolVersion"],
               version != .string(ReadOnlyMCPServer.modernProtocolVersion) { return false }
        }

        let allowed: Set<String>
        switch method {
        case "initialize":
            allowed = ["protocolVersion", "capabilities", "clientInfo", "_meta"]
            guard params["capabilities"]?.objectValue != nil,
                  let client = params["clientInfo"]?.objectValue,
                  client["name"]?.stringValue?.isEmpty == false,
                  client["version"]?.stringValue?.isEmpty == false else { return false }
        case "tools/call":
            allowed = ["name", "arguments", "_meta"]
            if let arguments = params["arguments"], arguments.objectValue == nil { return false }
        case "server/discover", "ping", "tools/list":
            allowed = ["_meta"]
        default:
            return true
        }
        return allowed.isSuperset(of: params.keys)
    }

    /// The same properties published by tools/list gate dispatch. All current
    /// properties are optional. Unknown schema types fail closed.
    static func accepts(_ arguments: [String: JSONValue], for tool: ReadOnlyMCPToolDescriptor) -> Bool {
        guard tool.isReadOnly else { return false }
        return arguments.allSatisfy { key, value in
            guard let schema = tool.properties[key]?.objectValue else { return false }
            switch schema["type"]?.stringValue {
            case "integer":
                guard let number = value.numberValue, Int(exactly: number) != nil,
                      let minimum = schema["minimum"]?.numberValue,
                      let maximum = schema["maximum"]?.numberValue else { return false }
                return minimum <= number && number <= maximum
            case "boolean":
                return value.boolValue != nil
            case "string":
                guard value.stringValue != nil, case .array(let choices) = schema["enum"] else { return false }
                return choices.contains(value)
            default:
                return false
            }
        }
    }
}
