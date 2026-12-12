import Foundation
import Testing
import BloomKit
@testable import Bloom

struct WidgetSnapshotStoreTests {
    private func makeDefaults() throws -> UserDefaults {
        let name = "WidgetSnapshotStoreTests-\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: name))
        defaults.removePersistentDomain(forName: name)
        return defaults
    }

    private let snapshot = WidgetSnapshot(
        day: CalendarDay(year: 2026, month: 11, day: 1),
        cycleStart: CalendarDay(year: 2026, month: 10, day: 22),
        periodEnd: nil,
        expectedPeriodStart: CalendarDay(year: 2026, month: 11, day: 19),
        showsDetails: true
    )

    @Test func appAndWidgetShareOneGroup() {
        #expect(WidgetSnapshotStore.appGroup(forBundleIdentifier: "com.rufusmai.bloom") == "group.com.rufusmai.bloom")
        #expect(WidgetSnapshotStore.appGroup(forBundleIdentifier: "com.rufusmai.bloom.widget") == "group.com.rufusmai.bloom")
        #expect(WidgetSnapshotStore.appGroup(forBundleIdentifier: nil) == nil)
    }

    @Test func writesOnlyWhenTheSnapshotChanges() throws {
        let defaults = try makeDefaults()
        #expect(WidgetSnapshotStore.read(from: defaults) == nil)
        #expect(WidgetSnapshotStore.write(snapshot, to: defaults))
        #expect(WidgetSnapshotStore.read(from: defaults) == snapshot)
        #expect(!WidgetSnapshotStore.write(snapshot, to: defaults))

        var hidden = snapshot
        hidden.showsDetails = false
        #expect(WidgetSnapshotStore.write(hidden, to: defaults))
        #expect(WidgetSnapshotStore.read(from: defaults)?.showsDetails == false)
    }

    @Test func withoutTheGroupNothingIsWritten() {
        #expect(!WidgetSnapshotStore.write(snapshot, to: nil))
        #expect(WidgetSnapshotStore.read(from: nil) == nil)
    }
}
