import SwiftUI
import UIKit

/// 回顾页：月历上打点，选中的日子把当天用掉的凭证排成票根。
/// 对应浮屏的「回顾日历 / 票根」。
@MainActor
struct PassHistoryView: View {
    @EnvironmentObject private var store: PassStore
    @State private var displayedMonth: Date
    @State private var selectedDay: Date

    private let calendar = Calendar.current

    init() {
        let now = Date()
        let startOfMonth = Calendar.current.dateInterval(of: .month, for: now)?.start ?? now
        _displayedMonth = State(initialValue: startOfMonth)
        _selectedDay = State(initialValue: Calendar.current.startOfDay(for: now))
    }

    var body: some View {
        List {
            Section {
                monthHeader
                weekdayHeader
                monthGrid
                Text("本月共 \(monthCount) 张票根")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, alignment: .center)
                    .padding(.top, 4)
            }
            if !scheduled.isEmpty {
                Section("已安排 · 即将发生") {
                    ForEach(scheduled) { pass in
                        NavigationLink {
                            PassDetailView(passId: pass.id)
                        } label: {
                            ScheduledPassRow(pass: pass)
                        }
                    }
                }
            }
            Section(dayHeader) {
                if stubs.isEmpty {
                    Text("这一天没有已完成的凭证。")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                } else {
                    ForEach(stubs) { pass in
                        NavigationLink {
                            PassDetailView(passId: pass.id)
                        } label: {
                            TicketStubView(pass: pass)
                        }
                        .buttonStyle(.plain)
                    }
                }
            }
        }
        .listStyle(.insetGrouped)
        .navigationTitle("回顾")
        .navigationBarTitleDisplayMode(.inline)
    }

    // MARK: - Calendar

    private var monthHeader: some View {
        HStack {
            Button {
                shiftMonth(-1)
            } label: {
                Image(systemName: "chevron.left")
            }
            Spacer()
            Text(PassHistoryModel.monthLabel(displayedMonth, calendar: calendar))
                .font(.subheadline.weight(.semibold))
                .monospacedDigit()
            Spacer()
            Button {
                shiftMonth(1)
            } label: {
                Image(systemName: "chevron.right")
            }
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

    private var dayHeader: String {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "zh_CN")
        formatter.dateFormat = "M月d日EEEE"
        return formatter.string(from: selectedDay)
    }
}

/// 票根：左侧色块 + 打孔虚线 + 右侧信息，样子对着实体票根画。
struct TicketStubView: View {
    let pass: Pass

    var body: some View {
        HStack(spacing: 0) {
            VStack(spacing: 4) {
                Image(systemName: pass.type.symbolName)
                    .font(.system(size: 18, weight: .semibold))
                    .foregroundStyle(pass.type.tint)
                if let completedAt = pass.completedAt {
                    Text(stubTime(completedAt))
                        .font(.caption2.monospacedDigit())
                        .foregroundStyle(.secondary)
                }
            }
            .frame(width: 62)
            .frame(maxHeight: .infinity)
            .background(pass.type.tint.opacity(0.12))

            perforation

            VStack(alignment: .leading, spacing: 3) {
                Text(pass.presentation.title)
                    .font(.subheadline.weight(.semibold))
                    .lineLimit(1)
                Text(pass.presentation.primary)
                    .font(.title3.weight(.bold).monospacedDigit())
                    .lineLimit(1)
                    .minimumScaleFactor(0.6)
                Text(pass.type.completionVerb)
                    .font(.caption2)
                    .foregroundStyle(.tertiary)
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 10)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .background(Color(.secondarySystemGroupedBackground))
        .overlay(alignment: .topLeading) {
            notch.offset(x: 62, y: -6)
        }
        .overlay(alignment: .bottomLeading) {
            notch.offset(x: 62, y: 6)
        }
        .clipShape(RoundedRectangle(cornerRadius: 14))
        .overlay(
            RoundedRectangle(cornerRadius: 14)
                .strokeBorder(pass.type.tint.opacity(0.25), lineWidth: 1)
        )
    }

    /// The notch circles sit centered on the card edge and are clipped by the
    /// rounded rect, leaving two half-moon bites like a torn ticket.
    private var notch: some View {
        Circle()
            .fill(Color(.systemGroupedBackground))
            .frame(width: 12, height: 12)
    }

    private var perforation: some View {
        Rectangle()
            .stroke(style: StrokeStyle(lineWidth: 1, dash: [3, 4]))
            .foregroundStyle(Color.secondary.opacity(0.4))
            .frame(width: 1)
            .padding(.vertical, 8)
            .frame(width: 12)
    }

    private func stubTime(_ date: Date) -> String {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "zh_CN")
        formatter.dateFormat = "HH:mm"
        return formatter.string(from: date)
    }
}

/// 「安排」在日历上的样子：还没用掉的凭证排在它发生的那一天。
struct ScheduledPassRow: View {
    let pass: Pass

    var body: some View {
        HStack(spacing: 11) {
            ZStack {
                Circle()
                    .fill(pass.type.tint.opacity(0.15))
                    .frame(width: 38, height: 38)
                Image(systemName: pass.type.symbolName)
                    .font(.system(size: 16, weight: .semibold))
                    .foregroundStyle(pass.type.tint)
            }
            VStack(alignment: .leading, spacing: 2) {
                Text(pass.presentation.title)
                    .font(.subheadline.weight(.semibold))
                    .lineLimit(1)
                Text(pass.presentation.primary)
                    .font(.headline.monospacedDigit())
                    .lineLimit(1)
                    .minimumScaleFactor(0.6)
                if let event = pass.presentation.countdownEnd {
                    Text("\(pass.presentation.countdownLabel ?? "时间")：\(PassFormatter.dateTime(event))")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }
            Spacer(minLength: 0)
            if pass.hasReminder {
                Image(systemName: "bell.badge.fill")
                    .font(.caption)
                    .foregroundStyle(pass.type.tint)
                    .accessibilityLabel("已开启提醒")
            }
        }
        .padding(.vertical, 2)
    }
}
