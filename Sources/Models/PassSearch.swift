import Foundation

/// 浮屏 searches 朝夕 by brand, title and city. The same coverage comes free
/// by matching every rendered field plus the presentation strings.
enum PassSearch {
    static func filter(_ passes: [Pass], query: String) -> [Pass] {
        let needle = normalized(query)
        guard !needle.isEmpty else { return passes }
        return passes.filter { matches($0, needle: needle) }
    }

    static func matches(_ pass: Pass, needle: String) -> Bool {
        let needle = normalized(needle)
        guard !needle.isEmpty else { return true }
        let presentation = pass.presentation
        let haystacks = [
            presentation.title,
            presentation.primary,
            presentation.secondary,
            pass.type.label,
        ] + pass.fields.values.compactMap(\.displayText)
        return haystacks.contains { $0.lowercased().contains(needle) }
    }

    private static func normalized(_ text: String) -> String {
        text.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
    }
}
