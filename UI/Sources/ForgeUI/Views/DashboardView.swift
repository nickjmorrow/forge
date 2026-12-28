import Charts
import ForgeCore
import SharedUI
import SwiftUI

/// Mac home: this week at a glance, training calendar, recent records, sleep against training.
public struct DashboardView: View {
    @Environment(AppModel.self) private var model
    @State private var records: [RecordItem] = []
    @State private var recoveries: [Recovery] = []
    private let now: Date
    private let calendar: Calendar

    public init(now: Date = Date(), calendar: Calendar = .current) {
        self.now = now
        var c = calendar
        c.firstWeekday = 2
        self.calendar = c
    }

    public var body: some View {
        NavigationStack {
            ScrollView {
                DashboardContent(records: records, recoveries: recoveries, now: now, calendar: calendar)
                    .padding(Space.xl)
            }
            .screenSurface()
            .navigationTitle("Dashboard")
            .task(id: model.workouts.count) { load() }
        }
    }

    private func load() {
        records = (try? DashboardStats.recentRecords(forge: model.forge, now: now, days: 30)) ?? []
        recoveries = (try? model.forge.recoveries()) ?? []
    }
}

/// The dashboard's cards, with their data passed in so they can be rendered without a navigation container.
struct DashboardContent: View {
    @Environment(AppModel.self) private var model
    let records: [RecordItem]
    var recoveries: [Recovery] = []
    let now: Date
    let calendar: Calendar

    private var week: WeekSummary { DashboardStats.thisWeek(workouts: model.workouts, now: now, calendar: calendar) }

    var body: some View {
        VStack(alignment: .leading, spacing: Space.xl) {
            let today = model.today(now: now, calendar: calendar)
            if !today.items.isEmpty {
                card("Today") { todayRows(today) }.fixedSize(horizontal: false, vertical: true)
            }
            VStack(alignment: .leading, spacing: Space.xs) {
                Text("This week").textRole(.title).foregroundStyle(ThemeColor.text).accessibilityAddTraits(.isHeader)
                Text(DisplayFormat.summary(["\(week.workouts) \(week.workouts == 1 ? "workout" : "workouts")", "\(week.sets) sets",
                                            Format.volume(kg: week.volumeKg, unit: model.unit)]))
                    .textRole(.secondary).monospacedDigit().foregroundStyle(ThemeColor.dim)
            }
            ViewThatFits(in: .horizontal) {
                HStack(alignment: .top, spacing: Space.l) {
                    card("Training") { TrainingCalendar(now: now, calendar: calendar) }.fixedSize(horizontal: true, vertical: false)
                    card("Recent records") { recordList }.frame(minWidth: 280)
                }
                VStack(spacing: Space.l) {
                    card("Training") { TrainingCalendar(now: now, calendar: calendar) }
                    card("Recent records") { recordList }
                }
            }
            if !recoveries.isEmpty {
                card("Sleep and training, last 3 weeks") { SleepChart(recoveries: recoveries, now: now, calendar: calendar) }
            }
        }
    }

    /// The same Today as the phone's Workout tab: the day's session (started on the phone), its circle filled once done, and the
    /// routines to check off.
    private func todayRows(_ today: AppModel.Today) -> some View {
        VStack(alignment: .leading, spacing: Space.m) {
            if today.allDone { TodayDoneBanner(count: today.items.count) }
            ForEach(today.items) { item in
                switch item.source {
                case let .guide(guide):
                    HStack(spacing: Space.s) {
                        GuideRow(guide: guide)
                        GuideDoneButton(guide: guide)
                    }
                case .routine:
                    HStack(spacing: Space.m) {
                        IconTile(systemImage: item.icon).accessibilityHidden(true)
                        Text(item.label).textRole(.headline).foregroundStyle(ThemeColor.text)
                        Spacer(minLength: 0)
                        // Filled once the session is logged today; sessions start on the phone, so it is a mark, not a button.
                        CheckCircle(isDone: item.isDone)
                            .frame(minWidth: Target.minimum, minHeight: Target.minimum)
                    }
                    .accessibilityElement(children: .ignore)
                    .accessibilityLabel(item.isDone ? "\(item.label), done today" : item.label)
                }
            }
            if today.otherWorkoutDone { Label("Done today", systemImage: "checkmark").textRole(.secondary).foregroundStyle(ThemeColor.dim) }
        }
    }

    @ViewBuilder private var recordList: some View {
        if records.isEmpty {
            Text("No new records in the last 30 days.").foregroundStyle(ThemeColor.dim)
        } else {
            VStack(alignment: .leading, spacing: Space.m) {
                ForEach(records) { r in
                    HStack(alignment: .firstTextBaseline, spacing: Space.s) {
                        Image(systemName: "trophy.fill").textRole(.caption).foregroundStyle(ThemeColor.record).accessibilityHidden(true)
                        VStack(alignment: .leading, spacing: Space.xxs) {
                            Text(r.name).lineLimit(1).foregroundStyle(ThemeColor.text)
                            Text(DisplayFormat.summary(["1RM ≈ " + Format.volume(kg: r.e1RMKg, unit: model.unit),
                                                        DisplayFormat.day(r.date, now: now, calendar: calendar)]))
                                .textRole(.caption).monospacedDigit().foregroundStyle(ThemeColor.dim)
                        }
                    }
                    .accessibilityElement(children: .combine)
                }
            }
        }
    }

    private func card<Content: View>(_ title: String, @ViewBuilder content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: Space.m) {
            Text(title).textRole(.headline).foregroundStyle(ThemeColor.text).accessibilityAddTraits(.isHeader)
            content()
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .cardSurface()
    }
}

private struct TrainingCalendar: View {
    @Environment(AppModel.self) private var model
    let now: Date
    let calendar: Calendar
    private let weeks = 16

    var body: some View {
        let days = DashboardStats.calendarDays(weeks: weeks, now: now, calendar: calendar)
        let counts = DashboardStats.workoutDays(workouts: model.workouts, weeks: weeks, now: now, calendar: calendar)
        HStack(alignment: .top, spacing: Space.xs) {
            VStack(spacing: Space.xs) {
                ForEach(["M", "T", "W", "T", "F", "S", "S"].indices, id: \.self) { i in
                    Text(["M", "T", "W", "T", "F", "S", "S"][i]).font(.caption2).foregroundStyle(ThemeColor.dim).frame(width: 14, height: 18)
                }
            }
            ForEach(0..<weeks, id: \.self) { w in
                VStack(spacing: Space.xs) {
                    ForEach(0..<7, id: \.self) { d in
                        let day = days[w * 7 + d]
                        let n = counts[day] ?? 0
                        RoundedRectangle(cornerRadius: Radius.small, style: .continuous)
                            .fill(n == 0 ? AnyShapeStyle(ThemeColor.field.opacity(day > now ? 0.4 : 1))
                                : AnyShapeStyle(n > 1 ? ThemeColor.accentBright : ThemeColor.accent))   // hotter with more workouts
                            .frame(width: 18, height: 18)
                    }
                }
            }
        }
    }
}

private struct SleepChart: View {
    @Environment(AppModel.self) private var model
    let recoveries: [Recovery]
    let now: Date
    let calendar: Calendar

    private struct Night: Identifiable { let date: Date; let hours: Double; let trained: Bool; var id: Date { date } }

    private var nights: [Night] {
        let f = DateFormatter()
        f.dateFormat = "yyyy-MM-dd"
        f.timeZone = calendar.timeZone
        f.locale = Locale(identifier: "en_US_POSIX")
        let trainedDays = Set(model.workouts.map { f.string(from: Format.date($0.startedAt)) })
        let cutoff = now.addingTimeInterval(-21 * 86_400)
        // One bar per day; prefer Eight Sleep over Apple Health when both exist.
        var best: [String: Recovery] = [:]
        for r in recoveries where r.sleepSeconds != nil {
            if best[r.date] == nil || r.source == "eight_sleep" { best[r.date] = r }
        }
        return best.values.compactMap { r -> Night? in
            guard let day = f.date(from: r.date), day >= cutoff, let s = r.sleepSeconds else { return nil }
            return Night(date: day, hours: Double(s) / 3600, trained: trainedDays.contains(r.date))
        }.sorted { $0.date < $1.date }
    }

    var body: some View {
        Chart(nights) {
            BarMark(x: .value("Day", $0.date, unit: .day), y: .value("Hours", $0.hours))
                .foregroundStyle($0.trained ? AnyShapeStyle(ThemeColor.accent) : AnyShapeStyle(ThemeColor.dim.opacity(0.5)))
        }
        .chartYScale(domain: 0...10)
        .frame(height: 140)
        Text("Orange bars are mornings you trained that day.").textRole(.caption).foregroundStyle(ThemeColor.dim)
    }
}
