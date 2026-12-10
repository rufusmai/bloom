import BloomKit
import WidgetKit

/// Hands the widgets the current prediction. Called by `RootView` whenever the forecast or the
/// widget setting changes; reloads the widgets only when the snapshot changed.
enum WidgetSync {
    static func update(_ snapshot: WidgetSnapshot) {
        guard WidgetSnapshotStore.write(snapshot, to: WidgetSnapshotStore.shared) else { return }
        WidgetCenter.shared.reloadTimelines(ofKind: WidgetSnapshotStore.widgetKind)
    }
}
