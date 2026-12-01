import Foundation

/// 浮屏 draws where you sit in the coach; the parseable half (seat letter,
/// row layout by class, window/aisle position) lives here so it is testable
/// without a view. Chinese rail coaches use letters A-F, never E.
enum PassSeatMap {
    struct Info: Equatable {
        var carriage: String?
        var seat: String
        var letter: String
        /// One slot per physical seat; the nil slot is the aisle.
        var row: [String?]
        var position: String
    }

    /// "12A" / "12F号" / "05车12D" → "A" / "F" / "D". Scans from the end so a
    /// trailing 号 or 座 suffix does not interfere; digits and other letters
    /// are skipped.
    static func seatLetter(in seat: String) -> String? {
        for character in seat.uppercased().reversed() {
            if "ABCDF".contains(character) { return String(character) }
        }
        return nil
    }

    /// 二等座 3+2 (ABC|DF), 一等座 2+2 (AC|DF), 商务座 2+1 (AC|F).
    static func rowLayout(seatClass: String?) -> [String?] {
        guard let seatClass else { return ["A", "B", "C", nil, "D", "F"] }
        if seatClass.contains("商务") || seatClass.contains("特等") {
            return ["A", "C", nil, "F"]
        }
        if seatClass.contains("一等") {
            return ["A", "C", nil, "D", "F"]
        }
        return ["A", "B", "C", nil, "D", "F"]
    }

    /// First or last seat of the row is a window; a seat touching the aisle
    /// slot is an aisle seat; the rest are middle.
    static func position(of letter: String, in row: [String?]) -> String {
        guard let index = row.firstIndex(where: { $0 == letter }) else { return "—" }
        let seats = row.indices.filter { row[$0] != nil }
        if index == seats.first || index == seats.last { return "靠窗" }
        let nextToAisle = (index > row.startIndex && row[index - 1] == nil)
            || (index < row.endIndex - 1 && row[index + 1] == nil)
        return nextToAisle ? "靠过道" : "中间"
    }

    /// Only rail seats get a coach diagram; airline seat letters (A-K, varying
    /// by aircraft) have no honest fixed layout to draw.
    static func info(for pass: Pass) -> Info? {
        guard pass.type == .train else { return nil }
        guard let seat = pass.fields.text("seat"), !seat.isEmpty,
              let letter = seatLetter(in: seat) else { return nil }
        let row = rowLayout(seatClass: pass.fields.text("seat_class"))
        guard row.contains(where: { $0 == letter }) else { return nil }
        return Info(carriage: pass.fields.text("carriage"),
                    seat: seat,
                    letter: letter,
                    row: row,
                    position: position(of: letter, in: row))
    }
}
