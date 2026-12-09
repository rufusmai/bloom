import SwiftUI

/// Hides bloom while the app lock is on and bloom is locked or not in the foreground.
struct LockCoverView: View {
    let controller: AppLockController

    @ScaledMetric(relativeTo: .largeTitle) private var iconSize = 64

    var body: some View {
        ViewThatFits(in: .vertical) {
            content
            ScrollView {
                content
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(BloomColor.groupedBackground)
        .tint(BloomColor.accent)
    }

    private var content: some View {
        VStack(spacing: 32) {
            VStack(spacing: 12) {
                Image(systemName: "camera.macro")
                    .font(.system(size: iconSize))
                    .foregroundStyle(BloomColor.accent)
                    .accessibilityHidden(true)
                Text("bloom is locked")
                    .font(.title.bold())
                    .multilineTextAlignment(.center)
                    .accessibilityAddTraits(.isHeader)
                Text("Your data stays hidden until you unlock bloom.")
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
            }
            if controller.isLocked {
                Button {
                    Task { await controller.unlock() }
                } label: {
                    Label("Unlock", systemImage: controller.method.systemImage)
                        .font(.headline)
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(.glassProminent)
                .controlSize(.large)
                .disabled(controller.isAuthenticating)
            }
        }
        .frame(maxWidth: 420)
        .padding(32)
        .frame(maxWidth: .infinity)
    }
}

#Preview {
    LockCoverView(controller: AppLockController())
}
