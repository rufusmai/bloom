import SwiftUI
import WidgetKit
import BloomKit

@main
struct BloomWidgets: WidgetBundle {
    var body: some Widget {
        CycleWidget()
    }
}

/// Days until the next period, the day of a running period, or how late it is: the Today
/// headline, on the Home Screen and the Lock Screen. Reads only the snapshot the app leaves in
/// the App Group, never the logs.
struct CycleWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: WidgetSnapshotStore.widgetKind, provider: CycleTimelineProvider()) { entry in
            CycleWidgetView(entry: entry)
        }
        .configurationDisplayName("Cycle")
        .description("Days until your next period, or the day of your period.")
        .supportedFamilies([.systemSmall, .accessoryRectangular, .accessoryCircular])
    }
}

struct CycleEntry: TimelineEntry {
    let date: Date
    let status: WidgetStatus
    let showsDetails: Bool
}

struct CycleTimelineProvider: TimelineProvider {
    func placeholder(in context: Context) -> CycleEntry {
        CycleEntry(date: .now, status: .upcoming(daysUntil: 5, cycleDay: 23), showsDetails: true)
    }

    func getSnapshot(in context: Context, completion: @escaping @Sendable (CycleEntry) -> Void) {
        // The widget gallery shows an example, not the user's cycle.
        guard !context.isPreview else {
            completion(placeholder(in: context))
            return
        }
        completion(entries(count: 1).first ?? placeholder(in: context))
    }

    func getTimeline(in context: Context, completion: @escaping @Sendable (Timeline<CycleEntry>) -> Void) {
        let week = entries(count: 7)
        // The app reloads the timeline whenever the prediction changes; otherwise the entries run
        // out after a week, and the next timeline continues from the same snapshot.
        completion(Timeline(entries: week, policy: .atEnd))
    }

    /// One entry per day from today on, each at the start of its day.
    private func entries(count: Int) -> [CycleEntry] {
        let today = CalendarDay.today()
        guard let snapshot = WidgetSnapshotStore.read(from: WidgetSnapshotStore.shared) else {
            return [CycleEntry(date: .now, status: .noData, showsDetails: true)]
        }
        return snapshot.timelineDays(from: today, count: count).map { day in
            CycleEntry(
                date: day == today ? .now : day.date(),
                status: snapshot.status(on: day),
                showsDetails: snapshot.showsDetails
            )
        }
    }
}

struct CycleWidgetView: View {
    let entry: CycleEntry
    @Environment(\.widgetFamily) private var family

    var body: some View {
        Group {
            if !entry.showsDetails {
                BloomMark()
            } else {
                switch family {
                case .accessoryCircular: circular
                case .accessoryRectangular: rectangular
                default: small
                }
            }
        }
        .containerBackground(for: .widget) {
            Color(.systemBackground)
        }
    }

    private var small: some View {
        VStack(alignment: .leading, spacing: 4) {
            Image(systemName: entry.status.systemImage)
                .font(.title3)
                .foregroundStyle(Color("Period"))
                .accessibilityHidden(true)
            Spacer(minLength: 0)
            Text(entry.status.headline)
                .font(.headline)
                .minimumScaleFactor(0.8)
            if let cycleDay = entry.status.cycleDay {
                Text("Cycle day \(cycleDay)")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
        .accessibilityElement(children: .combine)
    }

    private var rectangular: some View {
        VStack(alignment: .leading, spacing: 2) {
            Label {
                Text(entry.status.headline)
                    .font(.headline)
                    .widgetAccentable()
            } icon: {
                Image(systemName: entry.status.systemImage)
            }
            if let cycleDay = entry.status.cycleDay {
                Text("Cycle day \(cycleDay)")
                    .foregroundStyle(.secondary)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .combine)
    }

    private var circular: some View {
        ZStack {
            AccessoryWidgetBackground()
            VStack(spacing: 0) {
                Image(systemName: entry.status.systemImage)
                    .font(.caption)
                    .widgetAccentable()
                if let number = entry.status.number {
                    Text(number)
                        .font(.title3.weight(.semibold))
                        .minimumScaleFactor(0.6)
                }
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text(entry.status.headline))
    }
}

/// bloom's flower alone, for a widget that should reveal nothing.
private struct BloomMark: View {
    var body: some View {
        Image(systemName: "camera.macro")
            .font(.title)
            .foregroundStyle(Color("Period"))
            .widgetAccentable()
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .accessibilityLabel(Text(verbatim: "bloom"))
    }
}

extension WidgetStatus {
    /// The same wording as the headline on the Today screen.
    var headline: LocalizedStringResource {
        switch self {
        case .noData:
            return "Log your period in bloom"
        case .period(let day):
            return "Day \(day) of your period"
        case .late(let days, _):
            return "Period \(days) days late"
        case .upcoming(let days, _):
            switch days {
            case ...0: return "Period expected today"
            case 1: return "Period expected tomorrow"
            default: return "Period in \(days) days"
            }
        }
    }

    var cycleDay: Int? {
        switch self {
        case .noData, .period: nil
        case .upcoming(_, let cycleDay), .late(_, let cycleDay): cycleDay
        }
    }

    var systemImage: String {
        switch self {
        case .noData: "camera.macro"
        case .period: "drop.fill"
        case .upcoming: "drop"
        case .late: "clock"
        }
    }

    /// The one number for the round Lock Screen widget.
    var number: String? {
        switch self {
        case .noData: nil
        case .period(let day): day.formatted()
        case .upcoming(let days, _): days.formatted()
        case .late(let days, _): "+\(days.formatted())"
        }
    }
}

#Preview(as: .systemSmall) {
    CycleWidget()
} timeline: {
    CycleEntry(date: .now, status: .upcoming(daysUntil: 5, cycleDay: 23), showsDetails: true)
    CycleEntry(date: .now, status: .period(day: 2), showsDetails: true)
    CycleEntry(date: .now, status: .late(days: 3, cycleDay: 31), showsDetails: true)
    CycleEntry(date: .now, status: .upcoming(daysUntil: 5, cycleDay: 23), showsDetails: false)
}

#Preview(as: .accessoryRectangular) {
    CycleWidget()
} timeline: {
    CycleEntry(date: .now, status: .upcoming(daysUntil: 1, cycleDay: 27), showsDetails: true)
}

#Preview(as: .accessoryCircular) {
    CycleWidget()
} timeline: {
    CycleEntry(date: .now, status: .upcoming(daysUntil: 5, cycleDay: 23), showsDetails: true)
}
