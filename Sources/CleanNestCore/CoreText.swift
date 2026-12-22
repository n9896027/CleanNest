import Foundation

/// Keep interpolation values as opaque text, even when they contain percent
/// signs. Command-line tools and tests without a catalog retain the source.
enum CoreText {
    static func format(_ key: String, _ arguments: String...) -> String {
        let template = Bundle.main.localizedString(forKey: key, value: key, table: nil)
        return ProLocalizedMessage.interpolate(template: template, arguments: arguments)
    }
}
