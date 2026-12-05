import Charts
import MarkdownCore
import SwiftUI

/// A bar per task on a date axis, coloured by section; critical tasks are red, done ones faded.
struct GanttDiagramView: View {
    let gantt: GanttDiagram

    private struct Row: Identifiable {
        let id: Int
        let section: String
        let task: GanttTask
    }

    private var rows: [Row] {
        var out: [Row] = []
        for section in gantt.sections {
            for task in section.tasks { out.append(Row(id: out.count, section: section.name, task: task)) }
        }
        return out
    }

    var body: some View {
        let rows = rows
        VStack(alignment: .leading, spacing: 10) {
            if let title = gantt.title { Text(title).font(.headline) }
            Chart(rows) { row in
                if row.task.isMilestone {
                    PointMark(x: .value("Date", row.task.start), y: .value("Row", position(row, of: rows.count)))
                        .symbol(.diamond)
                        .symbolSize(120)
                        .foregroundStyle(row.task.isCritical ? Color.red : Color.primary)
                } else {
                    BarMark(xStart: .value("Start", row.task.start),
                            xEnd: .value("End", max(row.task.end, row.task.start.addingTimeInterval(1))),
                            y: .value("Row", position(row, of: rows.count)),
                            height: .fixed(18))
                        .cornerRadius(4)
                        .foregroundStyle(color(row))
                        .opacity(row.task.isDone ? 0.45 : 1)
                }
            }
            // Numeric rows (first task at the top) so each label sits exactly beside its bar.
            .chartYScale(domain: -0.6...(Double(rows.count) - 0.4))
            .chartYAxis {
                AxisMarks(preset: .extended, position: .leading, values: rows.map { position($0, of: rows.count) }) { value in
                    AxisValueLabel {
                        if let y = value.as(Double.self) {
                            Text(rows[rows.count - 1 - Int(y.rounded())].task.name).font(.caption)
                        }
                    }
                }
            }
            .frame(height: CGFloat(rows.count) * 30 + 40)
            legend
        }
    }

    private func position(_ row: Row, of count: Int) -> Double {
        Double(count - 1 - row.id)
    }

    private var sectionNames: [String] { gantt.sections.map(\.name).filter { !$0.isEmpty } }

    /// Section colour; critical tasks are red, active ones a deeper shade.
    private func color(_ row: Row) -> Color {
        if row.task.isCritical { return .red }
        let index = sectionNames.firstIndex(of: row.section) ?? 0
        let base = TimelineDiagramView.color(index)
        return row.task.isActive ? base : base.opacity(0.75)
    }

    @ViewBuilder
    private var legend: some View {
        let names = sectionNames
        let hasCritical = gantt.sections.contains { $0.tasks.contains(where: \.isCritical) }
        if names.count > 1 || hasCritical {
            HStack(spacing: 14) {
                ForEach(Array(names.enumerated()), id: \.offset) { index, name in
                    Label { Text(name) } icon: { Circle().fill(TimelineDiagramView.color(index)).frame(width: 8, height: 8) }
                }
                if hasCritical {
                    Label { Text("Critical") } icon: { Circle().fill(Color.red).frame(width: 8, height: 8) }
                }
                if gantt.sections.contains(where: { $0.tasks.contains(where: \.isDone) }) {
                    Label { Text("Done (faded)") } icon: { Circle().fill(Color.secondary.opacity(0.45)).frame(width: 8, height: 8) }
                }
            }
            .font(.caption)
            .foregroundStyle(.secondary)
        }
    }

}

/// Periods down the left, their events beside them, grouped under section headings.
struct TimelineDiagramView: View {
    let timeline: TimelineDiagram

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            if let title = timeline.title { Text(title).font(.headline) }
            ForEach(Array(timeline.sections.enumerated()), id: \.offset) { index, section in
                VStack(alignment: .leading, spacing: 8) {
                    if let name = section.name {
                        Text(name).font(.subheadline.weight(.semibold)).foregroundStyle(Self.color(index))
                    }
                    ForEach(Array(section.periods.enumerated()), id: \.offset) { _, period in
                        HStack(alignment: .firstTextBaseline, spacing: 12) {
                            Text(period.label)
                                .font(.callout.weight(.semibold))
                                .padding(.horizontal, 8)
                                .padding(.vertical, 3)
                                .background(Self.color(index).opacity(0.18), in: Capsule())
                            VStack(alignment: .leading, spacing: 3) {
                                ForEach(Array(period.events.enumerated()), id: \.offset) { _, event in
                                    Text(event).font(.callout)
                                }
                            }
                            .fixedSize(horizontal: false, vertical: true)
                        }
                    }
                }
                .padding(.leading, 10)
                .overlay(alignment: .leading) {
                    Rectangle().fill(Self.color(index)).frame(width: 3)
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    static func color(_ index: Int) -> Color {
        [Color.blue, .purple, .orange, .green, .pink, .teal][index % 6]
    }
}

/// Each task with a 1–5 satisfaction score (face and bar) and its actors.
struct JourneyDiagramView: View {
    let journey: JourneyDiagram

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            if let title = journey.title { Text(title).font(.headline) }
            ForEach(Array(journey.sections.enumerated()), id: \.offset) { index, section in
                VStack(alignment: .leading, spacing: 6) {
                    if !section.name.isEmpty {
                        Text(section.name).font(.subheadline.weight(.semibold))
                            .foregroundStyle(TimelineDiagramView.color(index))
                    }
                    ForEach(Array(section.tasks.enumerated()), id: \.offset) { _, task in
                        HStack(spacing: 10) {
                            Image(systemName: Self.face(task.score))
                                .foregroundStyle(Self.tint(task.score))
                                .font(.title3)
                                .accessibilityLabel("Score \(task.score) of 5")
                            VStack(alignment: .leading, spacing: 3) {
                                Text(task.name).font(.callout)
                                if !task.actors.isEmpty {
                                    Text(task.actors.joined(separator: ", "))
                                        .font(.caption).foregroundStyle(.secondary)
                                }
                            }
                            Spacer(minLength: 8)
                            HStack(spacing: 2) {
                                ForEach(1...5, id: \.self) { level in
                                    RoundedRectangle(cornerRadius: 2)
                                        .fill(level <= task.score ? Self.tint(task.score) : Color.hairline)
                                        .frame(width: 10, height: 10)
                                }
                            }
                            .accessibilityHidden(true)
                        }
                    }
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    static func face(_ score: Int) -> String {
        score >= 4 ? "face.smiling" : score == 3 ? "face.dashed" : "face.dashed.fill"
    }

    static func tint(_ score: Int) -> Color {
        switch score {
        case 5: .green
        case 4: .mint
        case 3: .yellow
        case 2: .orange
        default: .red
        }
    }
}
