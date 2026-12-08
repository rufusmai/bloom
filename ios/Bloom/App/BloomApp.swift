import SwiftUI
import SwiftData

@main
struct BloomApp: App {
    private let container: ModelContainer
    @State private var appLock = AppLockController()

    init() {
        do {
            container = try BloomStore.makeContainer()
        } catch {
            fatalError("Could not open the bloom database: \(error)")
        }
    }

    var body: some Scene {
        WindowGroup {
            RootView()
                .modifier(AppLockGate(controller: appLock))
        }
        .modelContainer(container)
    }
}
