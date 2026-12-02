import SwiftUI
import UIKit

/// 回顾页：月历上打点，选中的日子把当天用掉的凭证排成票根。
/// 对应浮屏的「回顾日历 / 票根」。
@MainActor
struct PassHistoryView: View {
    @EnvironmentObject private var store: PassStore
    @EnvironmentObject private var tabs: TabModel
    @State private var displayedMonth: Date
    @State private var selectedDay: Date
    @State private var searchText = ""
    @State private var typeFilter: PassType?
    @State private var calendarCollapsed = false

    private let calendar = Calendar.current

    init() {
        let now = Date()
        let startOfMonth = Calendar.current.dateInterval(of: .month, for: now)?.start ?? now
        _displayedMonth = State(initialValue: startOfMonth)
        _selectedDay = State(initialValue: Calendar.current.startOfDay(for: now))
    }

    var body: some View {
        // Not a List: the month arrows and 35 day cells are all buttons, and
        // List row recycling made the arrows stop responding after the first
        // month switch on device. A plain ScrollView keeps hit-testing honest.
        ScrollView {
            VStack(spacing: 12) {
                card {
                    VStack(spacing: 6) {
                        monthHeader
                        if !calendarCollapsed {
                            weekdayHeader
                            monthGrid
                        }
                        collapseHandle
                        Text("本月共 \(monthCount) 张票根")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .frame(maxWidth: .infinity, alignment: .center)
                            .padding(.top, 2)
                    }
                }
                card {
                    VStack(alignment: .leading, spacing: 8) {
                        Text(dayHeader)
                            .font(.title3.weight(.semibold))
                        if visibleItems.isEmpty {
                            emptyDayContent
                        } else {
                            ForEach(Array(visibleItems.enumerated()), id: \.element.id) { index, item in
                                NavigationLink {
                                    PassDetailView(passId: item.pass.id)
                                } label: {
                                    TimelineRow(item: item,
                                                isFirst: index == 0,
                                                isLast: index == visibleItems.count - 1)
                                }
                                .buttonStyle(.plain)
                            }
                        }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 12)
        }
        .background(Color(.systemGroupedBackground))
        .navigationTitle("朝夕")
        .navigationBarTitleDisplayMode(.inline)
        .searchable(text: $searchText, prompt: "搜索这一天的凭证")
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                filterMenu
            }
        }
    }

    /// 浮屏's drag handle under the calendar: collapses the month grid so the
    /// day rail gets the whole screen.
    private var collapseHandle: some View {
        Button {
            withAnimation(.snappy(duration: 0.25)) { calendarCollapsed.toggle() }
        } label: {
            VStack(spacing: 3) {
                Capsule()
                    .fill(Color.secondary.opacity(0.35))
                    .frame(width: 36, height: 4)
                Image(systemName: calendarCollapsed ? "chevron.down" : "chevron.up")
                    .font(.caption2.weight(.semibold))
                    .foregroundStyle(.secondary)
            }
            .frame(maxWidth: .infinity)
            .frame(height: 26)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    /// Filter menu with per-type counts over the displayed month, mirroring
    /// 浮屏's 所有类型 / 票务·N / 取货·N menu.
    private var filterMenu: some View {
        Menu {
            Button {
                typeFilter = nil
            } label: {
                if typeFilter == nil {
                    Label("所有类型", systemImage: "checkmark")
                } else {
                    Text("所有类型")
                }
            }
            ForEach(monthTypeCounts, id: \.type) { entry in
                Button {
                    typeFilter = entry.type
                } label: {
                    if typeFilter == entry.type {
                        Label("\(entry.type.label)·\(entry.count)", systemImage: "checkmark")
                    } else {
                        Text("\(entry.type.label)·\(entry.count)")
                    }
                }
            }
        } label: {
            Image(systemName: typeFilter == nil
                  ? "line.3.horizontal.decrease.circle"
                  : "line.3.horizontal.decrease.circle.fill")
        }
    }

    @ViewBuilder
    private var emptyDayContent: some View {
        if typeFilter != nil || !searchText.isEmpty {
            Text("没有符合条件的凭证。")
                .font(.footnote)
                .foregroundStyle(.secondary)
            Button("清除筛选") {
                typeFilter = nil
                searchText = ""
            }
            .font(.footnote)
        } else {
            Text("这一天没有凭证。")
                .font(.footnote)
                .foregroundStyle(.secondary)
            Button {
                tabs.tab = .passes
            } label: {
                Label("去加一张凭证", systemImage: "plus")
                    .font(.footnote.weight(.medium))
            }
        }
    }

    private func card<Content: View>(@ViewBuilder _ content: () -> Content) -> some View {
        content()
            .padding(14)
            .frame(maxWidth: .infinity)
            .background(Color(.secondarySystemGroupedBackground),
                        in: RoundedRectangle(cornerRadius: 16, style: .continuous))
    }

    // MARK: - Calendar

    private var monthHeader: some View {
        HStack {
            Button {
                shiftMonth(-1)
            } label: {
                Image(systemName: "chevron.left")
                    .frame(width: 44, height: 44)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            Spacer()
            Text(PassHistoryModel.monthLabel(displayedMonth, calendar: calendar))
                .font(.subheadline.weight(.semibold))
                .monospacedDigit()
            Spacer()
            Button {
                shiftMonth(1)
            } label: {
                Image(systemName: "chevron.right")
                    .frame(width: 44, height: 44)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            // Completed passes are always in the past; there is nothing to see
            // in a future month.
            .disabled(isCurrentMonth)
        }
        .padding(.vertical, 2)
    }

    private var weekdayHeader: some View {
        let symbols = orderedWeekdaySymbols
        return HStack(spacing: 0) {
            ForEach(symbols, id: \.self) { symbol in
                Text(symbol)
                    .font(.caption2)
                    .foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity)
            }
        }
    }

    private var monthGrid: some View {
        let grouped = PassHistoryModel.completedByDay(store.completedPasses, calendar: calendar)
        let upcoming = PassHistoryModel.scheduledByDay(store.passes, calendar: calendar)
        let cells = PassHistoryModel.monthGrid(month: displayedMonth, calendar: calendar)
        return LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 0), count: 7),
                         spacing: 4) {
            ForEach(Array(cells.enumerated()), id: \.offset) { _, cellDate in
                if let day = cellDate {
                    let dayStart = calendar.startOfDay(for: day)
                    dayCell(day,
                            passes: (grouped[dayStart] ?? []) + (upcoming[dayStart] ?? []))
                } else {
                    Color.clear
                        .frame(height: 46)
                }
            }
        }
    }

    private func dayCell(_ day: Date, passes: [Pass]) -> some View {
        let isSelected = calendar.isDate(day, inSameDayAs: selectedDay)
        let isToday = calendar.isDateInToday(day)
        return Button {
            selectedDay = day
        } label: {
            VStack(spacing: 3) {
                Text("\(calendar.component(.day, from: day))")
                    .font(.footnote.monospacedDigit())
                    .fontWeight(isToday ? .bold : .regular)
                    .foregroundStyle(isSelected ? Color.white : Color.primary)
                    .frame(width: 26, height: 26)
                    .background(isSelected ? Color.accentColor : Color.clear, in: Circle())
                HStack(spacing: 3) {
                    if passes.isEmpty {
                        Circle().fill(Color.clear).frame(width: 5, height: 5)
                    } else {
                        ForEach(Array(Set(passes.map(\.type))).prefix(3), id: \.self) { type in
                            Circle()
                                .fill(type.tint)
                                .frame(width: 5, height: 5)
                        }
                    }
                }
                .frame(height: 5)
            }
            .frame(maxWidth: .infinity)
            .frame(height: 46)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    private func shiftMonth(_ delta: Int) {
        if let shifted = calendar.date(byAdding: .month, value: delta, to: displayedMonth) {
            displayedMonth = shifted
        }
    }

    private var isCurrentMonth: Bool {
        calendar.isDate(displayedMonth, equalTo: Date(), toGranularity: .month)
    }

    private var monthCount: Int {
        let startOfMonth = calendar.dateInterval(of: .month, for: displayedMonth)?.start ?? displayedMonth
        return store.completedPasses.filter { pass in
            guard let completedAt = pass.completedAt else { return false }
            return calendar.isDate(completedAt, equalTo: startOfMonth, toGranularity: .month)
        }.count
    }

    private var orderedWeekdaySymbols: [String] {
        let symbols = calendar.veryShortStandaloneWeekdaySymbols
        let shift = calendar.firstWeekday - 1
        return Array(symbols[shift...] + symbols[..<shift])
    }

    private var stubs: [Pass] {
        let grouped = PassHistoryModel.completedByDay(store.completedPasses, calendar: calendar)
        return (grouped[calendar.startOfDay(for: selectedDay)] ?? [])
            .sorted { ($0.completedAt ?? .distantPast) > ($1.completedAt ?? .distantPast) }
    }

    private var scheduled: [Pass] {
        let grouped = PassHistoryModel.scheduledByDay(store.passes, calendar: calendar)
        return (grouped[calendar.startOfDay(for: selectedDay)] ?? [])
            .sorted {
                ($0.presentation.countdownEnd ?? .distantFuture)
                    < ($1.presentation.countdownEnd ?? .distantFuture)
            }
    }

    /// 浮屏's 朝夕 reads as one time-ordered rail per day: upcoming events and
    /// used stubs share the same timeline.
    private var timelineItems: [TimelineItem] {
        let upcoming = scheduled.map {
            TimelineItem(pass: $0,
                         time: $0.presentation.countdownEnd ?? .distantFuture,
                         label: $0.presentation.countdownLabel)
        }
        let used = stubs.map {
            TimelineItem(pass: $0,
                         time: $0.completedAt ?? .distantPast,
                         label: $0.type.completionVerb)
        }
        return (upcoming + used).sorted { $0.time < $1.time }
    }

    /// timelineItems after the type filter and the search box — what the day
    /// card actually renders.
    private var visibleItems: [TimelineItem] {
        var items = timelineItems
        if let typeFilter {
            items = items.filter { $0.pass.type == typeFilter }
        }
        if !searchText.isEmpty {
            let keep = Set(PassSearch.filter(items.map(\.pass), query: searchText).map(\.id))
            items = items.filter { keep.contains($0.id) }
        }
        return items
    }

    /// Types present in the displayed month with their counts, for the filter
    /// menu — a type with zero passes this month is not offered.
    private var monthTypeCounts: [TypeCount] {
        let startOfMonth = calendar.dateInterval(of: .month, for: displayedMonth)?.start ?? displayedMonth
        var counts: [PassType: Int] = [:]
        for pass in store.passes {
            let day = pass.completedAt ?? pass.presentation.countdownEnd
            guard let day,
                  calendar.isDate(day, equalTo: startOfMonth, toGranularity: .month) else { continue }
            counts[pass.type, default: 0] += 1
        }
        return counts
            .map { TypeCount(type: $0.key, count: $0.value) }
            .sorted { $0.count > $1.count || ($0.count == $1.count && $0.type.rawValue < $1.type.rawValue) }
    }

    private struct TypeCount: Identifiable {
        let type: PassType
        let count: Int
        var id: PassType { type }
    }

    private var dayHeader: String {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "zh_CN")
        formatter.dateFormat = "M月d日EEEE"
        return formatter.string(from: selectedDay)
    }
}

struct TimelineItem: Identifiable {
    let pass: Pass
    let time: Date
    /// 发车 / 开场 / 已取餐 … shown under the clock time on the rail.
    let label: String?
    var id: UUID { pass.id }
}

/// 时间轨 + 圆点 + 内容，对着浮屏朝夕的当日视图画。
struct TimelineRow: View {
    let item: TimelineItem
    let isFirst: Bool
    let isLast: Bool

    var body: some View {
        HStack(alignment: .top, spacing: 8) {
            VStack(alignment: .trailing, spacing: 1) {
                Text(PassFormatter.clock(item.time))
                    .font(.caption2.monospacedDigit())
                    .foregroundStyle(.secondary)
                if let label = item.label {
                    Text(label)
                        .font(.caption2)
                        .foregroundStyle(.tertiary)
                }
            }
            .frame(width: 46)

            rail

            HStack(spacing: 9) {
                ZStack {
                    Circle()
                        .fill(item.pass.type.tint.opacity(0.15))
                        .frame(width: 32, height: 32)
                    Image(systemName: item.pass.type.symbolName)
                        .font(.system(size: 14, weight: .semibold))
                        .foregroundStyle(item.pass.type.tint)
                }
                VStack(alignment: .leading, spacing: 1) {
                    HStack(spacing: 5) {
                        Text(item.pass.presentation.title)
                            .font(.footnote.weight(.semibold))
                            .lineLimit(1)
                        if item.pass.hasReminder {
                            Image(systemName: "bell.badge.fill")
                                .font(.system(size: 9))
                                .foregroundStyle(item.pass.type.tint)
                                .accessibilityLabel("已开启提醒")
                        }
                    }
                    Text(item.pass.presentation.primary)
                        .font(.subheadline.weight(.bold).monospacedDigit())
                        .lineLimit(1)
                        .minimumScaleFactor(0.6)
                    if !item.pass.presentation.secondary.isEmpty {
                        Text(item.pass.presentation.secondary)
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                    }
                }
                Spacer(minLength: 0)
            }
            .padding(.vertical, 4)
        }
        .padding(.vertical, 2)
    }

    private var rail: some View {
        VStack(spacing: 0) {
            Rectangle()
                .fill(Color.secondary.opacity(0.3))
                .frame(width: 1, height: isFirst ? 6 : nil)
            Circle()
                .fill(item.pass.type.tint)
                .frame(width: 7, height: 7)
            Rectangle()
                .fill(Color.secondary.opacity(0.3))
                .frame(width: 1, height: isLast ? 6 : nil)
        }
        .frame(width: 12)
    }
}
