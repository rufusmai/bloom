import Charts
import SwiftUI
import BloomKit

struct HistoryView: View {
    @Environment(\.cycleState) private var cycle

    private var model: LearnedCycleModel { cycle.forecast.model }
    private var completed: [Cycle] { cycle.forecast.cycles.filter { !$0.isCurrent } }
    private var symptomPatterns: [SymptomPattern] {
        SymptomPatterns.patterns(
            cycles: cycle.forecast.cycles,
            logs: Array(cycle.logsByDay.values),
            excluding: model.excludedCycleStarts
        )
    }

    var body: some View {
        NavigationStack {
            List {
                if !cycle.forecast.cycles.isEmpty {
                    Section {
                        LearnedSummary(model: model)
                    } header: {
                        Text("What bloom has learned")
                    } footer: {
                        // Until a cycle can be used, the numbers are priors, as Today's
                        // "Based on your settings" says; don't present them as learned.
                        if model.cyclesUsed == 0 {
                            Text("bloom has no complete cycle to learn from yet, so the cycle length is the one from Settings and the variability a typical value.")
                        } else if model.lutealObservations == 0 {
                            // Most people never log discharge, so the luteal phase is almost
                            // always the prior; don't present it as learned like the rest.
                            Text("Recent cycles count more. Unusual cycles, for example after a forgotten log, are left out. The luteal phase stays a typical value until you log egg-white discharge.")
                        } else {
                            Text("Recent cycles count more. Unusual cycles, for example after a forgotten log, are left out.")
                        }
                    }

                    if !completed.isEmpty {
                        Section("Cycle length") {
                            CycleLengthChart(cycles: completed, model: model)
                                .padding(.vertical, 8)
                        }
                    }

                    let patterns = symptomPatterns
                    if !patterns.isEmpty {
                        Section {
                            ForEach(patterns) { pattern in
                                SymptomPatternRow(pattern: pattern)
                            }
                        } header: {
                            Text("Symptom patterns")
                        } footer: {
                            Text("Symptoms you logged in at least two complete cycles since you started logging symptoms. The current cycle and unusual cycles are not counted.")
                        }
                    }

                    Section("Cycles") {
                        ForEach(cycle.forecast.cycles.reversed()) { item in
                            let length = cycle.forecast.observedLength(of: item)
                            CycleRow(
                                cycle: item,
                                length: length,
                                today: cycle.today,
                                // A filled-in period before the onboarding date ends where Today's
                                // cycle starts, but only logged periods feed the predictions.
                                isExcluded: model.excludedCycleStarts.contains(item.start)
                                    || (item.isCurrent && length != nil)
                            )
                        }
                    }
                }
            }
            .overlay {
                if cycle.forecast.cycles.isEmpty {
                    ContentUnavailableView(
                        "No cycles yet",
                        systemImage: "chart.bar.xaxis",
                        description: Text("Log your period in the calendar. Your cycle history appears here.")
                    )
                }
            }
            .navigationTitle("History")
        }
    }
}

private struct LearnedSummary: View {
    let model: LearnedCycleModel

    var body: some View {
        Grid(horizontalSpacing: 16, verticalSpacing: 16) {
            GridRow {
                stat("Cycle length", value: "\(Int(model.cycleLength.rounded())) days")
                stat("Variability", value: "± \(Int(model.cycleLengthDeviation.rounded())) days")
            }
            GridRow {
                stat("Period length", value: "\(Int(model.periodLength.rounded())) days")
                stat(
                    "Luteal phase",
                    value: "\(Int(model.lutealLength.rounded())) days",
                    // Without an ovulation marker, this is the prior, not something learned.
                    detail: model.lutealObservations == 0 ? "Typical value" : nil
                )
            }
        }
        .padding(.vertical, 4)
    }

    private func stat(_ title: LocalizedStringKey, value: LocalizedStringKey, detail: LocalizedStringKey? = nil) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(title)
                .font(.footnote)
                .foregroundStyle(.secondary)
            Text(value)
                .font(.title3.weight(.semibold))
            if let detail {
                Text(detail)
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .combine)
    }
}

private struct CycleLengthChart: View {
    let cycles: [Cycle]
    let model: LearnedCycleModel

    var body: some View {
        let longest = Double(cycles.compactMap(\.length).max() ?? 30)
        Chart {
            ForEach(cycles) { item in
                BarMark(
                    x: .value("Start", item.start.asDate, unit: .day),
                    y: .value("Days", Double(item.length ?? 0)),
                    width: .fixed(12)
                )
                .foregroundStyle(isExcluded(item) ? Color.gray.opacity(0.4) : BloomColor.period)
                .cornerRadius(4)
                .accessibilityLabel(Text(item.start.formatted(.dateTime.day().month(.abbreviated).year())))
                .accessibilityValue(lengthValue(item))
            }
            RuleMark(y: .value("Average", model.cycleLength))
                .foregroundStyle(BloomColor.accent)
                .lineStyle(StrokeStyle(lineWidth: 1.5, dash: [4, 4]))
                // Without a label nothing says what the dashed line is.
                .annotation(position: .top, alignment: .leading, spacing: 2) {
                    averageLabel
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                .accessibilityLabel(averageLabel)
        }
        .chartYScale(domain: 0...max(40, longest + 5))
        .frame(height: 200)
    }

    /// The line is the cycle length predictions use: learned from the cycles,
    /// or the one from Settings while no cycle can be used.
    private var averageLabel: Text {
        let days = Int(model.cycleLength.rounded())
        return model.cyclesUsed == 0
            ? Text("Settings: \(days) days")
            : Text("Average: \(days) days")
    }

    private func isExcluded(_ item: Cycle) -> Bool {
        model.excludedCycleStarts.contains(item.start)
    }

    /// The grey of a left-out bar is invisible to VoiceOver, so its value says it.
    private func lengthValue(_ item: Cycle) -> Text {
        let length = item.length ?? 0
        return isExcluded(item)
            ? Text("\(length) days, not used for predictions")
            : Text("\(length) days")
    }
}

private struct SymptomPatternRow: View {
    let pattern: SymptomPattern

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            // Side by side, or stacked when large text doesn't fit on one line.
            ViewThatFits(in: .horizontal) {
                HStack(alignment: .firstTextBaseline) {
                    title
                    Spacer()
                    count
                }
                VStack(alignment: .leading, spacing: 2) {
                    title
                    count
                }
            }
            windowText
                .font(.footnote)
                .foregroundStyle(.secondary)
        }
        // Read as one sentence: "Cramps, in 3 of 4 cycles, usually on days 1–2 of your cycle".
        .accessibilityElement(children: .combine)
    }

    private var title: some View {
        Text(pattern.symptom.title)
            .font(.body.weight(.medium))
    }

    private var count: some View {
        Text("In \(pattern.cycleCount) of \(pattern.cyclesConsidered) cycles")
            .foregroundStyle(.secondary)
    }

    /// Offsets below 0 are days before a period, 0 is cycle day 1.
    private var windowText: Text {
        let lower = pattern.window.lower
        let upper = pattern.window.upper
        if upper < 0 {
            let nearest = -upper
            let farthest = -lower
            if farthest == 1 { return Text("Usually the day before your period") }
            if nearest == farthest { return Text("Usually \(farthest) days before your period") }
            return Text("Usually \(nearest)–\(farthest) days before your period")
        }
        if lower >= 0 {
            if lower == upper { return Text("Usually on day \(lower + 1) of your cycle") }
            return Text("Usually on days \(lower + 1)–\(upper + 1) of your cycle")
        }
        if lower == -1 { return Text("Usually from the day before your period to day \(upper + 1) of your cycle") }
        return Text("Usually from \(-lower) days before your period to day \(upper + 1) of your cycle")
    }
}

private struct CycleRow: View {
    let cycle: Cycle
    /// The cycle's length, or `nil` while it is the one still running.
    let length: Int?
    let today: CalendarDay
    let isExcluded: Bool

    var body: some View {
        HStack {
            VStack(alignment: .leading, spacing: 2) {
                Text(cycle.start.formatted(.dateTime.day().month(.abbreviated).year()))
                    .font(.body.weight(.medium))
                Text("Period: \(cycle.period.length) days")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            }
            Spacer()
            VStack(alignment: .trailing, spacing: 2) {
                if let length {
                    Text("\(length) days")
                } else {
                    Text("Current · day \(today.days(since: cycle.start) + 1)")
                }
                if isExcluded {
                    Text("Not used for predictions")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }
        }
        .accessibilityElement(children: .combine)
    }
}

#Preview {
    HistoryView()
        .environment(\.cycleState, PreviewData.cycleState)
}
