import CoreImage
import SwiftUI
import UIKit

/// Everything the recognition extracted but the Lock Screen row cannot fit:
/// full field list, the QR code from `qr_payload`, share-card export and the
/// event reminder. 浮屏's headline "tap the card, show the code" lives here.
@MainActor
struct PassDetailView: View {
    let passId: UUID
    @EnvironmentObject private var store: PassStore
    @Environment(\.dismiss) private var dismiss
    @State private var includeCodeInShare = true
    @State private var automationNote: String?
    @State private var editingField: FieldEdit?
    @State private var editValue = ""

    /// Field-row edit target; identifiable by key for `alert(presenting:)`.
    private struct FieldEdit: Identifiable {
        let key: String
        let label: String
        var id: String { key }
    }

    var body: some View {
        Group {
            if let pass = store.pass(id: passId) {
                content(pass)
            } else {
                ContentUnavailableView("凭证已删除", systemImage: "questionmark.folder")
            }
        }
        .navigationTitle("详情")
        .navigationBarTitleDisplayMode(.inline)
    }

    private func content(_ pass: Pass) -> some View {
        List {
            Section {
                header(pass)
            }
            if let qrText = qrPayload(for: pass), !qrText.isEmpty {
                Section("出示码") {
                    VStack(spacing: 8) {
                        if let qr = QRCodeRenderer.image(from: qrText, size: 220) {
                            Image(uiImage: qr)
                                .interpolation(.none)
                                .resizable()
                                .scaledToFit()
                                .frame(width: 220, height: 220)
                                .accessibilityLabel("凭证二维码")
                        }
                        Text(qrText)
                            .font(.footnote.monospaced())
                            .foregroundStyle(.secondary)
                            .textSelection(.enabled)
                            .multilineTextAlignment(.center)
                    }
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 4)
                }
            }
            if !pass.isCompleted {
                Section("提醒") {
                    reminderRow(pass)
                }
            }
            if let draft = PassEventExport.draft(for: pass) {
                Section("自动化") {
                    automationRows(draft)
                }
            }
            Section("全部字段") {
                ForEach(fieldRows(for: pass), id: \.key) { row in
                    Button {
                        editingField = FieldEdit(key: row.key, label: row.label)
                        editValue = row.value
                    } label: {
                        HStack(alignment: .firstTextBaseline) {
                            Text(row.label)
                                .foregroundStyle(.secondary)
                            Spacer()
                            Text(row.value)
                                .multilineTextAlignment(.trailing)
                                .foregroundStyle(.primary)
                            Image(systemName: "pencil")
                                .font(.caption2)
                                .foregroundStyle(.tertiary)
                        }
                    }
                }
                // 浮屏 lets an unrecognised movie seat be filled in by hand.
                addFieldMenu(pass)
            }
            .alert("编辑字段", isPresented: editBinding, presenting: editingField) { item in
                TextField(item.label, text: $editValue)
                Button("保存") {
                    let value = editValue.trimmingCharacters(in: .whitespacesAndNewlines)
                    store.setField(item.key, value: value, for: pass)
                }
                Button("取消", role: .cancel) {}
            } message: { item in
                Text("「\(item.label)」的新内容。日期写成 2026-12-05 14:30 就行。")
            }
            Section("分享") {
                Toggle("包含凭证码", isOn: $includeCodeInShare)
                if let card = PassShareRenderer.render(pass: pass, includeCode: includeCodeInShare) {
                    ShareLink(item: Image(uiImage: card),
                              preview: SharePreview("喵卡 · \(pass.presentation.title)",
                                                    image: Image(uiImage: card))) {
                        Label("导出卡片图片", systemImage: "square.and.arrow.up")
                    }
                }
            }
            Section {
                actionButtons(pass)
            }
        }
        .listStyle(.insetGrouped)
    }

    private func header(_ pass: Pass) -> some View {
        HStack(spacing: 14) {
            ZStack {
                Circle()
                    .fill(pass.type.tint.opacity(0.15))
                    .frame(width: 52, height: 52)
                Image(systemName: pass.type.symbolName)
                    .font(.system(size: 22, weight: .semibold))
                    .foregroundStyle(pass.type.tint)
            }
            VStack(alignment: .leading, spacing: 4) {
                HStack(spacing: 6) {
                    Text(pass.type.label)
                        .font(.caption.weight(.medium))
                        .foregroundStyle(pass.type.tint)
                    if pass.isPinned {
                        Text("锁屏")
                            .font(.caption2.weight(.medium))
                            .padding(.horizontal, 5)
                            .padding(.vertical, 1)
                            .background(pass.type.tint.opacity(0.18), in: Capsule())
                            .foregroundStyle(pass.type.tint)
                    }
                }
                Text(pass.presentation.title)
                    .font(.headline)
                Text(pass.presentation.primary)
                    .font(.title2.weight(.bold).monospacedDigit())
                    .minimumScaleFactor(0.6)
                    .lineLimit(1)
                if !pass.presentation.secondary.isEmpty {
                    Text(pass.presentation.secondary)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }
            Spacer(minLength: 0)
        }
        .padding(.vertical, 4)
    }

    private func reminderRow(_ pass: Pass) -> some View {
        let eventDate = pass.presentation.countdownEnd
        return VStack(alignment: .leading, spacing: 4) {
            Toggle(isOn: reminderBinding(pass)) {
                Label("事件前提醒", systemImage: "bell.badge")
            }
            if let eventDate, let verb = pass.presentation.countdownLabel {
                Text("\(verb)：\(PassFormatter.dateTime(eventDate))，提前 30 分钟提醒")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            } else {
                Text("这张凭证没有将来的时间点，暂时无法提醒。")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
        .disabled(eventDate == nil && !pass.hasReminder)
    }

    private func reminderBinding(_ pass: Pass) -> Binding<Bool> {
        Binding(
            get: { pass.hasReminder },
            set: { enabled in
                if enabled {
                    Task { @MainActor in
                        guard await PassReminders.requestAuthorization() else {
                            store.lastError = "通知权限被拒绝，去系统设置 → 通知 → 喵卡里打开后重试。"
                            return
                        }
                        guard PassReminders.schedule(for: pass) else {
                            store.lastError = "这张凭证没有将来的时间点，无法设置提醒。"
                            return
                        }
                        store.setReminder(true, for: pass)
                    }
                } else {
                    Task { @MainActor in
                        PassReminders.cancel(id: pass.id)
                        store.setReminder(false, for: pass)
                    }
                }
            })
    }

    /// 浮屏的「日历/提醒事项自动化」：把有时间点的凭证一键写进系统应用。
    private func automationRows(_ draft: PassEventDraft) -> some View {
        Group {
            Button {
                Task { @MainActor in
                    do {
                        try await PassEventKit.addToCalendar(draft)
                        automationNote = "已添加到系统日历。"
                    } catch {
                        automationNote = error.localizedDescription
                    }
                }
            } label: {
                Label("添加到系统日历", systemImage: "calendar.badge.plus")
            }
            Button {
                Task { @MainActor in
                    do {
                        try await PassEventKit.addToReminders(draft)
                        automationNote = "已添加到提醒事项。"
                    } catch {
                        automationNote = error.localizedDescription
                    }
                }
            } label: {
                Label("添加到提醒事项", systemImage: "checklist")
            }
            if let automationNote {
                Text(automationNote)
                    .font(.caption)
                    .foregroundStyle(.secondary)
            } else {
                Text("以 \(PassFormatter.dateTime(draft.start)) 开始写入系统应用，随时可在日历或提醒事项里删除。")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
    }

    private func actionButtons(_ pass: Pass) -> some View {
        Group {
            if pass.isCompleted {
                Button {
                    store.reopen(pass)
                } label: {
                    Label("恢复为进行中", systemImage: "arrow.uturn.backward")
                }
            } else {
                Button {
                    LiveActivityController.end(for: pass.id)
                    store.markCompleted(pass)
                } label: {
                    Label(pass.type.completionVerb, systemImage: "checkmark.circle")
                }
                if pass.isPinned {
                    Button {
                        LiveActivityController.end(for: pass.id)
                        store.setPinned(false, for: pass)
                    } label: {
                        Label("从锁屏移除", systemImage: "lock.open")
                    }
                } else {
                    Button {
                        do {
                            try LiveActivityController.start(for: pass)
                            store.setPinned(true, for: pass)
                        } catch {
                            store.lastError = error.localizedDescription
                        }
                    } label: {
                        Label("固定到锁屏", systemImage: "lock")
                    }
                }
            }
            Button(role: .destructive) {
                LiveActivityController.end(for: pass.id)
                store.delete(ids: [pass.id])
                dismiss()
            } label: {
                Label("删除凭证", systemImage: "trash")
            }
        }
    }

    private func qrPayload(for pass: Pass) -> String? {
        if let payload = pass.fields.text("qr_payload"), !payload.isEmpty {
            return payload
        }
        if let codeField = pass.type.codeField, let code = pass.fields.text(codeField), !code.isEmpty {
            return code
        }
        return pass.fields.text("code")
    }

    private func fieldRows(for pass: Pass) -> [(key: String, label: String, value: String)] {
        let keys = pass.fields.keys
            .filter { $0 != "qr_payload" }
            .sorted { lhs, rhs in
                let li = PassFieldLabels.order.firstIndex(of: lhs) ?? Int.max
                let ri = PassFieldLabels.order.firstIndex(of: rhs) ?? Int.max
                if li != ri { return li < ri }
                return lhs < rhs
            }
        return keys.compactMap { key in
            guard let value = pass.fields[key]?.displayText else { return nil }
            var shown = value
            if let raw = pass.fields[key]?.stringValue, let date = PassDateParser.parse(raw) {
                shown = PassFormatter.dateTime(date)
            }
            return (key: key, label: PassFieldLabels.label(for: key), value: shown)
        }
    }

    private func addFieldMenu(_ pass: Pass) -> some View {
        Menu {
            ForEach(missingKeys(for: pass), id: \.self) { key in
                Button(PassFieldLabels.label(for: key)) {
                    editingField = FieldEdit(key: key, label: PassFieldLabels.label(for: key))
                    editValue = ""
                }
            }
        } label: {
            Label("添加字段", systemImage: "plus.circle")
        }
    }

    /// The most common gaps first — a movie seat or a missing gate should not
    /// require scrolling a fifty-item menu.
    private func missingKeys(for pass: Pass) -> [String] {
        Array(PassFieldLabels.order.filter { pass.fields[$0] == nil }.prefix(20))
    }

    private var editBinding: Binding<Bool> {
        Binding(get: { editingField != nil },
                set: { if !$0 { editingField = nil } })
    }
}

enum PassFieldLabels {
    static let order: [String] = [
        "code", "order_no", "store", "location",
        "station", "carrier", "pickup_by", "expires_at",
        "train_no", "from_station", "to_station", "depart_at", "arrive_at",
        "carriage", "seat", "seat_class", "gate", "platform", "duration_min",
        "flight_no", "from_airport", "to_airport", "terminal_from", "terminal_to",
        "boarding_time", "pnr", "passenger",
        "title", "cinema", "venue", "start_at", "end_at", "screen", "language", "version",
        "destination", "pickup_point", "plate_no", "vehicle", "vehicle_color",
        "ride_at", "driver_phone_tail",
        "merchant", "value", "terms", "brand", "recipient_phone_tail",
        "service", "price", "currency", "cycle", "next_charge_at", "charged_at",
        "trial_ends_at", "status", "notes",
    ]

    private static let labels: [String: String] = [
        "code": "凭证码", "order_no": "单号", "store": "门店", "location": "地点",
        "station": "驿站", "carrier": "快递", "pickup_by": "取餐截止", "expires_at": "有效期至",
        "train_no": "车次", "from_station": "出发站", "to_station": "到达站",
        "depart_at": "出发时间", "arrive_at": "到达时间", "carriage": "车厢",
        "seat": "座位", "seat_class": "席别", "gate": "检票口", "platform": "站台",
        "duration_min": "历时（分钟）",
        "flight_no": "航班号", "from_airport": "出发机场", "to_airport": "到达机场",
        "terminal_from": "出发航站楼", "terminal_to": "到达航站楼", "boarding_time": "登机时间",
        "pnr": "订票编号", "passenger": "乘客",
        "title": "名称", "cinema": "影院", "venue": "场馆", "start_at": "开始时间",
        "end_at": "结束时间", "screen": "影厅", "language": "语言", "version": "版本",
        "destination": "目的地", "pickup_point": "上车点", "plate_no": "车牌号",
        "vehicle": "车型", "vehicle_color": "车身颜色", "ride_at": "用车时间",
        "driver_phone_tail": "司机手机尾号",
        "merchant": "商家", "value": "面额", "terms": "使用条款", "brand": "品牌",
        "recipient_phone_tail": "收件手机尾号",
        "service": "服务", "price": "价格", "currency": "货币", "cycle": "周期",
        "next_charge_at": "下次扣款", "charged_at": "扣款时间", "trial_ends_at": "试用截止",
        "status": "状态", "notes": "备注", "qr_payload": "二维码内容",
    ]

    static func label(for key: String) -> String {
        labels[key] ?? key
    }
}

enum QRCodeRenderer {
    static func image(from text: String, size: CGFloat) -> UIImage? {
        guard let filter = CIFilter(name: "CIQRCodeGenerator") else { return nil }
        filter.setValue(Data(text.utf8), forKey: "inputMessage")
        filter.setValue("H", forKey: "inputCorrectionLevel")
        guard let output = filter.outputImage, output.extent.width > 0 else { return nil }
        let scale = size / output.extent.width
        let scaled = output.transformed(by: CGAffineTransform(scaleX: scale, y: scale))
        guard let cgImage = CIContext().createCGImage(scaled, from: scaled.extent) else { return nil }
        return UIImage(cgImage: cgImage)
    }
}

/// The exportable card, matching 浮屏's "share as image, optionally hide the
/// code" behaviour.
struct PassShareCardView: View {
    let pass: Pass
    let includeCode: Bool

    private var presentation: PassPresentation { pass.presentation }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 8) {
                Image(systemName: pass.type.symbolName)
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundStyle(.white)
                Text(pass.type.label)
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.white)
                Spacer()
                Text("喵卡")
                    .font(.caption2.weight(.medium))
                    .foregroundStyle(.white.opacity(0.8))
            }
            .padding(12)
            .background(pass.type.tint.gradient, in: RoundedRectangle(cornerRadius: 12))

            Text(presentation.title)
                .font(.headline)
                .lineLimit(1)

            if includeCode {
                Text(presentation.primary)
                    .font(.system(size: 34, weight: .bold, design: .monospaced))
                    .lineLimit(1)
                    .minimumScaleFactor(0.5)
                if let qrText = qrText, let qr = QRCodeRenderer.image(from: qrText, size: 180) {
                    HStack {
                        Spacer()
                        Image(uiImage: qr)
                            .interpolation(.none)
                            .resizable()
                            .scaledToFit()
                            .frame(width: 160, height: 160)
                        Spacer()
                    }
                }
            } else {
                Text("凭证码已隐藏")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
            }

            if !presentation.secondary.isEmpty {
                Text(presentation.secondary)
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            }
        }
        .padding(16)
        .frame(width: 340, alignment: .leading)
        .background(Color(.systemBackground))
    }

    private var qrText: String? {
        if let payload = pass.fields.text("qr_payload"), !payload.isEmpty { return payload }
        guard includeCode else { return nil }
        if let codeField = pass.type.codeField, let code = pass.fields.text(codeField), !code.isEmpty {
            return code
        }
        return pass.fields.text("code")
    }
}

@MainActor
enum PassShareRenderer {
    static func render(pass: Pass, includeCode: Bool) -> UIImage? {
        let renderer = ImageRenderer(content: PassShareCardView(pass: pass, includeCode: includeCode))
        renderer.scale = 3
        return renderer.uiImage
    }
}
