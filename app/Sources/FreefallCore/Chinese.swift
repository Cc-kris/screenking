import Foundation

/// Dynamic SwiftUI labels and AppKit menus do not localize string variables automatically.
public func zh(_ key: String) -> String {
    Bundle.main.localizedString(forKey: key, value: key, table: nil)
}

/// Resolve the template before inserting host names, app names or other runtime values.
public func zhFormat(_ key: String, _ values: String...) -> String {
    String(format: zh(key), arguments: values)
}
