import SwiftUI
import UIKit

/// 卡片墙里的单张迷你卡：真实品牌图标 + 主题色渐变，渲染成和列表不同质的小卡。
/// 首页顶部（A）用真凭证填，空状态（B）用品牌库样例填，复用同一套渲染。
struct WallCard: Identifiable {
    let id = UUID()
    let icon: UIImage?
    let tint: Color
    let title: String
    let code: String
    let sub: String

    /// 真凭证 → 墙卡：取品牌图标与配色，展示标题/主码/次行。
    /// 未识别类型（没品牌图标、纯占位）不进墙，避免顶部出现灰扑扑的通用卡。
    init?(_ pass: Pass) {
        guard pass.type != .unknown else { return nil }
        let p = pass.presentation
        guard p.primary != "—" || p.title != "凭证" else { return nil }
        self.icon = pass.brand?.image
        self.tint = pass.accentTint
        self.title = p.title
        self.code = p.primary
        self.sub = p.secondary
    }

    init(icon: UIImage?, tint: Color, title: String, code: String, sub: String) {
        self.icon = icon
        self.tint = tint
        self.title = title
        self.code = code
        self.sub = sub
    }
}

extension Array {
    /// 循环重复到至少 minCount 个再截到 maxCount：凭证少时墙也能铺满、漂得动。
    func padded(to minCount: Int, max maxCount: Int) -> [Element] {
        guard !isEmpty else { return [] }
        var out: [Element] = []
        while out.count < minCount { out.append(contentsOf: self) }
        return Array(out.prefix(maxCount))
    }
}

extension WallCard {
    /// 空状态装饰：拿品牌库前若干个真实图标拼一面墙，传达「你的票以后长这样」。
    static func brandSamples(limit: Int = 12) -> [WallCard] {
        PassBrand.catalogue.compactMap { brand -> WallCard? in
            guard let image = brand.image, let name = brand.keywords.first else { return nil }
            return WallCard(icon: image, tint: brand.tint, title: "喵卡", code: name, sub: "")
        }.padded(to: limit, max: limit)
    }
}

/// 3D 倾斜 + 自动向上漂移的卡片墙。两份行堆叠，整墙平移一份高度后无缝接上，
/// 所以看起来永远在漂。reduceMotion 时退回静态、不转不漂。
struct CardWall: View {
    let cards: [WallCard]
    var columns = 2
    var visibleHeight: CGFloat?

    private let cardHeight: CGFloat = 104
    private let gap: CGFloat = 12
    private let startDate = Date()

    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        let rows = makeRows()
        let doubled = rows + rows
        GeometryReader { geo in
            let rowStride = cardHeight + gap
            let oneCopyHeight = CGFloat(max(rows.count, 1)) * rowStride
            let cardWidth = max((geo.size.width - gap * CGFloat(max(columns - 1, 0))) / CGFloat(columns), 1)
            ZStack(alignment: .top) {
                TimelineView(.animation(minimumInterval: 1.0 / 30.0,
                                        paused: reduceMotion || rows.isEmpty)) { context in
                    let offset = driftOffset(elapsed: context.date.timeIntervalSince(startDate),
                                             rows: rows.count,
                                             oneCopyHeight: oneCopyHeight)
                    VStack(spacing: gap) {
                        ForEach(0..<doubled.count, id: \.self) { r in
                            HStack(spacing: gap) {
                                ForEach(Array(doubled[r].enumerated()), id: \.offset) { _, card in
                                    MiniWallCard(card: card, width: cardWidth, height: cardHeight)
                                }
                            }
                        }
                    }
                    .offset(y: offset)
                }
            }
            .frame(width: geo.size.width, height: geo.size.height, alignment: .top)
            .clipped()
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .frame(height: visibleHeight)
        .rotation3DEffect(.degrees(reduceMotion ? 0 : 20), axis: (x: 1, y: 0, z: 0), anchor: .center)
        .rotation3DEffect(.degrees(reduceMotion ? 0 : -9), axis: (x: 0, y: 0, z: 1), anchor: .center)
        .mask(edgeFade)
    }

    /// 漂移位移：一份高度均摊到约 2.2 秒/行，循环到整份后归零，两份堆叠正好接上。
    private func driftOffset(elapsed: TimeInterval, rows: Int, oneCopyHeight: CGFloat) -> CGFloat {
        guard !reduceMotion, rows > 0 else { return 0 }
        let duration = Double(rows) * 2.2
        let frac = duration > 0 ? elapsed.truncatingRemainder(dividingBy: duration) / duration : 0
        return -CGFloat(frac) * oneCopyHeight
    }

    /// 上下渐隐遮罩，卡片飘出边界时软消失而不是被硬切。
    private var edgeFade: some View {
        LinearGradient(stops: [
            .init(color: .clear, location: 0.0),
            .init(color: .black, location: 0.16),
            .init(color: .black, location: 0.82),
            .init(color: .clear, location: 1.0),
        ], startPoint: .top, endPoint: .bottom)
    }

    private func makeRows() -> [[WallCard]] {
        guard !cards.isEmpty else { return [] }
        var rows: [[WallCard]] = []
        var index = 0
        while index < cards.count {
            let end = Swift.min(index + columns, cards.count)
            rows.append(Array(cards[index..<end]))
            index = end
        }
        return rows
    }
}

/// 墙里的一张卡：品牌图标（白底圆角）在上，主码大字居中，次行小字。
struct MiniWallCard: View {
    let card: WallCard
    let width: CGFloat
    let height: CGFloat

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(spacing: 6) {
                icon
                Text(card.title)
                    .font(.caption.weight(.semibold))
                    .lineLimit(1)
                    .foregroundStyle(.white.opacity(0.95))
                Spacer(minLength: 0)
            }
            Text(card.code)
                .font(.system(size: 19, weight: .bold))
                .lineLimit(1)
                .minimumScaleFactor(0.6)
            if !card.sub.isEmpty {
                Text(card.sub)
                    .font(.caption2)
                    .lineLimit(1)
                    .foregroundStyle(.white.opacity(0.85))
            }
            Spacer(minLength: 0)
        }
        .padding(10)
        .frame(width: width, height: height, alignment: .topLeading)
        .background(cardBackground)
        .foregroundStyle(.white)
        .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
        .shadow(color: .black.opacity(0.35), radius: 8, y: 6)
    }

    @ViewBuilder
    private var icon: some View {
        if let icon = card.icon {
            Image(uiImage: icon)
                .resizable()
                .aspectRatio(contentMode: .fit)
                .frame(width: 22, height: 22)
                .padding(2)
                .background(Color.white, in: RoundedRectangle(cornerRadius: 7, style: .continuous))
        } else {
            Image(systemName: "ticket.fill")
                .font(.system(size: 16, weight: .semibold))
                .foregroundStyle(.white)
                .frame(width: 24, height: 24)
                .background(Color.white.opacity(0.25), in: RoundedRectangle(cornerRadius: 7, style: .continuous))
        }
    }

    private var cardBackground: some View {
        ZStack {
            card.tint
            LinearGradient(colors: [.white.opacity(0.12), .black.opacity(0.5)],
                           startPoint: .topLeading, endPoint: .bottomTrailing)
        }
    }
}
