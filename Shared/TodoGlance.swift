import Foundation
import Security

/// What the lock screen needs to know of the to-dos: everything that is open or will be, each from its
/// day on. So the widget can go on to the next day by itself, without the app.
struct TodoGlance: Codable, Equatable, Sendable {
    struct Item: Codable, Equatable, Sendable {
        let title: String
        /// "2026-12-29". Compares like the days themselves.
        let day: String
        /// "13:00"
        var time: String?
    }

    static let widgetKind = "com.leinadd26.personalos.todos"

    /// In the order of the lists.
    var items: [Item] = []
    /// The last day on which something was ticked off.
    var doneOn: String?
    /// The account was left, and its to-dos with it.
    var isSignedOut = false

    /// What is open on a day, as in the app's list, with what was left over.
    func open(on day: String) -> [Item] { items.filter { $0.day <= day } }

    /// How many of them have a line of their own. If not all of them do, the last line counts the rest.
    static func shown(of count: Int, lines: Int) -> Int { count > lines ? lines - 1 : count }
}

enum TodoLink {
    /// Opens the app at today's list.
    static let list = URL(string: "personal-os://todos")!
}

/// Hands the glance from the app to the widget, on this device only.
///
/// An App Group would be the usual way. A free Apple ID gets none, and asking for it anyway can stop the
/// extension from starting, with the Live Activity in it. The keychain needs nothing new: profiles of a
/// team allow all of its groups, and signing tools pass that on to the app and to the extension.
enum TodoGlanceNote {
    enum Reading: Equatable {
        case glance(TodoGlance)
        /// The app hasn't been opened since the widget exists.
        case missing
        /// The signature gives app and widget nothing in common.
        case unreachable
    }

    private static let service = "com.leinadd26.personalos.todo-glance"

    static func write(_ glance: TodoGlance) -> Bool {
        guard let group = sharedGroup, let data = try? JSONEncoder().encode(glance) else { return false }
        let query = item("glance", in: group)
        let values: [CFString: Any] = [kSecValueData: data, kSecAttrAccessible: kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly]
        let status = SecItemUpdate(query as CFDictionary, values as CFDictionary)
        guard status == errSecItemNotFound else { return status == errSecSuccess }
        return SecItemAdd(query.merging(values) { $1 } as CFDictionary, nil) == errSecSuccess
    }

    static func read() -> Reading {
        guard let group = sharedGroup else { return .unreachable }
        var result: CFTypeRef?
        let query = item("glance", in: group).merging([kSecReturnData: true]) { $1 }
        guard SecItemCopyMatching(query as CFDictionary, &result) == errSecSuccess, let data = result as? Data,
              let glance = try? JSONDecoder().decode(TodoGlance.self, from: data) else { return .missing }
        return .glance(glance)
    }

    /// Only the signature knows the team, so both sides find the group by trying, in the same order.
    private static var sharedGroup: String? {
        guard let team = ownGroup?.split(separator: ".").first else { return nil }
        return ["\(team).*", "\(team).com.leinadd26.personalos.shared"].first { group in
            let probe = item(probeName, in: group)
            let status = SecItemAdd(probe.merging([kSecValueData: Data()]) { $1 } as CFDictionary, nil)
            SecItemDelete(probe as CFDictionary)
            return status == errSecSuccess || status == errSecDuplicateItem
        }
    }

    /// Where the system puts an item by itself.
    private static var ownGroup: String? {
        var result: CFTypeRef?
        let probe = item(probeName + ".own", in: nil)
        SecItemDelete(probe as CFDictionary)
        let status = SecItemAdd(probe.merging([kSecValueData: Data(), kSecReturnAttributes: true]) { $1 } as CFDictionary, &result)
        SecItemDelete(probe as CFDictionary)
        guard status == errSecSuccess else { return nil }
        return (result as? [CFString: Any])?[kSecAttrAccessGroup] as? String
    }

    /// The app and the widget may look at the same time.
    private static var probeName: String { "probe." + (Bundle.main.bundleIdentifier ?? "") }

    private static func item(_ account: String, in group: String?) -> [CFString: Any] {
        var item: [CFString: Any] = [kSecClass: kSecClassGenericPassword, kSecAttrService: service, kSecAttrAccount: account]
        if let group { item[kSecAttrAccessGroup] = group }
        return item
    }
}
