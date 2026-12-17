import Foundation
import BloomKit

/// Where the app leaves the widget snapshot for the widget extension: the `UserDefaults` of the
/// shared App Group, the only thing app and widget share. The SwiftData store stays in the app's
/// own container. Compiled into both targets.
enum WidgetSnapshotStore {
    static let key = "widgetSnapshot"
    /// The widget kind, for reloading its timelines.
    static let widgetKind = "CycleWidget"

    /// `group.<app bundle id>`, also from inside the widget, whose bundle id is the app's plus
    /// `.widget`. Follows `BLOOM_BUNDLE_ID`, so a build with a personal bundle id gets its own group.
    static func appGroup(forBundleIdentifier bundleIdentifier: String?) -> String? {
        guard var identifier = bundleIdentifier, !identifier.isEmpty else { return nil }
        if identifier.hasSuffix(".widget") {
            identifier.removeLast(".widget".count)
        }
        return "group.\(identifier)"
    }

    /// The App Group's defaults, or `nil` when the group is not available (e.g. an unsigned build).
    static var shared: UserDefaults? {
        appGroup(forBundleIdentifier: Bundle.main.bundleIdentifier).flatMap(UserDefaults.init(suiteName:))
    }

    static func read(from defaults: UserDefaults?) -> WidgetSnapshot? {
        WidgetSnapshot.decode(defaults?.data(forKey: key))
    }

    /// Stores `snapshot`. Returns whether it differs from the stored one, i.e. whether the widgets
    /// need to reload.
    @discardableResult
    static func write(_ snapshot: WidgetSnapshot, to defaults: UserDefaults?) -> Bool {
        guard let defaults, let data = try? snapshot.encoded() else { return false }
        guard defaults.data(forKey: key) != data else { return false }
        defaults.set(data, forKey: key)
        return true
    }
}
