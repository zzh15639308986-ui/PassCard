import SwiftUI
import UIKit

/// 卡片墙里的单张条目：真实品牌图标 + 品牌名 + 主题色。
/// 空状态铺一面墙，传达「你的票以后长这样」。
struct WallCard: Identifiable {
    let id = UUID()
    let icon: UIImage?
    let tint: Color
    let title: String
    let code: String
    let sub: String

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
    /// 空状态装饰：把整个品牌库的真实图标全铺上。墙直接从 catalogue 取，
    /// 所以以后每往品牌库加一个品牌，这里自动就有，不用再改墙。
    static func brandSamples() -> [WallCard] {
        PassBrand.catalogue.compactMap { brand -> WallCard? in
            guard let image = brand.image, let name = brand.keywords.first else { return nil }
            return WallCard(icon: image, tint: brand.tint, title: "", code: name, sub: "")
        }
    }
}

/// 浅色底、一行一张、自动向上漂移的品牌墙。两份行堆叠，整墙平移一份高度后
/// 无缝接上，所以看起来永远在漂。reduceMotion 时退回静态、不漂。
/// 漂移位移只跟系统绝对时间挂钩，切后台再回来 / 重新进入都接在当前相位，
/// 不会跳回顶部、也不会卡顿重置。
struct CardWall: View {
    let cards: [WallCard]
    var columns = 1
    var visibleHeight: CGFloat?

    private let cardHeight: CGFloat = 104
    private let gap: CGFloat = 14
    private let pxPerSec: CGFloat = 18

    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        let rows = makeRows()
        let doubled = rows + rows
        GeometryReader { geo in
            let rowStride = cardHeight + gap
            let oneCopyHeight = CGFloat(max(rows.count, 1)) * rowStride
            let cardWidth = max((geo.size.width - gap * CGFloat(max(columns - 1, 0))) / CGFloat(columns), 1)
            ZStack(alignment: .top) {
                Color.clear
                TimelineView(.animation(minimumInterval: 1.0 / 30.0,
                                        paused: reduceMotion || rows.isEmpty)) { context in
                    let offset = driftOffset(now: context.date, oneCopyHeight: oneCopyHeight)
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
        .mask(edgeFade)
    }

    /// 漂移位移：固定像素速度（慢，防头晕），用绝对时钟取模，视图重建也连续。
    private func driftOffset(now: Date, oneCopyHeight: CGFloat) -> CGFloat {
        guard !reduceMotion, oneCopyHeight > 0 else { return 0 }
        let cycle = Double(oneCopyHeight) / Double(pxPerSec)
        guard cycle > 0 else { return 0 }
        let frac = (now.timeIntervalSinceReferenceDate / cycle).truncatingRemainder(dividingBy: 1)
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

/// 墙里的一张：一行一张长方形，品牌色渐变底、直角无圆角，图标（白底方块）在左，
/// 品牌名在右。浅色墙面上用彩色卡，图标 48、名字 22pt。
struct MiniWallCard: View {
    let card: WallCard
    let width: CGFloat
    let height: CGFloat

    var body: some View {
        HStack(spacing: 18) {
            icon
            Text(card.code)
                .font(.system(size: 22, weight: .bold))
                .lineLimit(1)
                .minimumScaleFactor(0.6)
                .foregroundStyle(.white)
                .shadow(color: .black.opacity(0.25), radius: 1, y: 1)
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 20)
        .frame(width: width, height: height, alignment: .leading)
        .background(cardBackground)
        .shadow(color: .black.opacity(0.18), radius: 6, y: 4)
    }

    @ViewBuilder
    private var icon: some View {
        if let icon = card.icon {
            Image(uiImage: icon)
                .resizable()
                .aspectRatio(contentMode: .fill)
                .frame(width: 48, height: 48)
                .background(Color.white)
                .clipped()
        } else {
            Image(systemName: "ticket.fill")
                .font(.system(size: 22, weight: .semibold))
                .foregroundStyle(.white)
                .frame(width: 48, height: 48)
                .background(card.tint.opacity(0.6))
        }
    }

    private var cardBackground: some View {
        ZStack {
            card.tint
            LinearGradient(colors: [.white.opacity(0.12), .black.opacity(0.42)],
                           startPoint: .topLeading, endPoint: .bottomTrailing)
        }
    }
}
