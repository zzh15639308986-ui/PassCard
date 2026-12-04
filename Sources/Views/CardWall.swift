import SwiftUI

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
        self.code = code
        self.title = title
        self.sub = sub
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

/// 读回墙当前的滚动偏移(内容顶部相对视口的 y)，供自动漂「从当前位置续漂」用。
private struct WallOffsetKey: PreferenceKey {
    static var defaultValue: CGFloat = 0
    static func reduce(value: inout CGFloat, nextValue: () -> CGFloat) { value = nextValue() }
}

/// 品牌墙：一行两个圆角彩色渐变卡，浅色底。
/// 用**原生 ScrollView**——这是真机上唯一被验证「能正常上下滑动、能惯性浏览所有卡片」的方式
/// （自制的 UIScrollView 连续三轮都拖不动，已彻底弃用）。
/// 自动上漂：iOS 17 没有平滑的程序化滚动 API，只能用 ScrollViewReader 逐行 scrollTo，
/// 所以做成「缓慢逐行漂 + 两份内容头尾无缝循环 + 手指一碰就暂停」；reduceMotion 时完全不漂，纯手动。
struct CardWall: View {
    let cards: [WallCard]
    var columns = 2
    var visibleHeight: CGFloat?

    private let cardHeight: CGFloat = 104
    private let gap: CGFloat = 12
    private let rowInterval: Double = 1.6   // 每隔几秒漂一行（慢，别晕）

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var isInteracting = false
    @State private var row = 0
    @State private var wrapNext = false
    // 当前内容顶部相对视口的 y（向下滚为负），用 PreferenceKey 实时读回来。
    @State private var currentOffset: CGFloat = 0

    var body: some View {
        let rows = makeRows()
        let total = max(rows.count, 1)
        let doubled = rows + rows
        ScrollViewReader { proxy in
            ScrollView(.vertical, showsIndicators: false) {
                LazyVStack(spacing: gap) {
                    ForEach(Array(doubled.enumerated()), id: \.offset) { index, rowCards in
                        HStack(spacing: gap) {
                            ForEach(Array(rowCards.enumerated()), id: \.offset) { _, card in
                                MiniWallCard(card: card, width: 0, height: cardHeight)
                            }
                        }
                        .id(index)
                    }
                }
                .padding(.horizontal, 14)
                .padding(.top, 8)
                .padding(.bottom, 8)
                .background(
                    GeometryReader { g in
                        Color.clear.preference(key: WallOffsetKey.self,
                                               value: g.frame(in: .named("wall")).minY)
                    }
                )
            }
            .coordinateSpace(name: "wall")
            .onPreferenceChange(WallOffsetKey.self) { currentOffset = $0 }
            .onChange(of: row) { _, new in
                guard !reduceMotion, !isInteracting else { return }
                if wrapNext {
                    // 循环接缝：从第二份第一行瞬间切回第一份第一行，画面完全相同 → 看不出跳。
                    // 必须无动画，否则会「唰」地扫过整面墙。
                    wrapNext = false
                    proxy.scrollTo(new, anchor: .top)
                } else {
                    withAnimation(.linear(duration: rowInterval)) {
                        proxy.scrollTo(new, anchor: .top)
                    }
                }
            }
        }
        // 手指一按下就标记交互中，自动漂立即暂停；松手恢复。simultaneous 不抢 ScrollView 自己的拖动手势。
        .simultaneousGesture(
            DragGesture(minimumDistance: 0)
                .onChanged { _ in if !isInteracting { isInteracting = true } }
                .onEnded { _ in isInteracting = false }
        )
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .frame(height: visibleHeight)
        .mask(edgeFade)
        .onReceive(Timer.publish(every: rowInterval, on: .main, in: .common).autoconnect()) { _ in
            guard !reduceMotion, !isInteracting, rows.count > 1 else { return }
            // 关键修复：不再用独立的 row 计数器（它和你手动滑动的位置脱钩，恢复漂移就跳回旧位置重滑）。
            // 改成每帧从「当前真实偏移量」算出此刻顶上是第几行，从那一行 +1 继续漂 → 你滑到哪就从哪接着漂。
            let top = max(0, Int((-currentOffset / (cardHeight + gap)).rounded()))
            // 漂到第二份第一行(index total，画面和第一份第一行一模一样)时切回 0 → 头尾无缝。
            let next = top >= total ? 0 : top + 1
            wrapNext = (next == 0 && top >= total)
            row = next
        }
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

    /// 上下渐隐遮罩，卡片飘出边界时软消失而不是被硬切。
    private var edgeFade: some View {
        LinearGradient(stops: [
            .init(color: .clear, location: 0.0),
            .init(color: .black, location: 0.32),
            .init(color: .black, location: 0.82),
            .init(color: .clear, location: 1.0),
        ], startPoint: .top, endPoint: .bottom)
    }
}

/// 墙里的一张卡：品牌图标（白底圆角）在上，品牌名大字在下，圆角彩色渐变底。
/// 宽度交给 LazyVGrid 的列宽（width<=0 时不固定宽度）。
struct MiniWallCard: View {
    let card: WallCard
    var width: CGFloat = 0
    let height: CGFloat

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            icon
            Text(card.code)
                .font(.system(size: 19, weight: .bold))
                .lineLimit(1)
                .minimumScaleFactor(0.6)
                .padding(.top, 2)
            Spacer(minLength: 0)
        }
        .padding(10)
        .frame(maxWidth: width > 0 ? width : .infinity, alignment: .topLeading)
        .frame(height: height)
        .background(cardBackground)
        .foregroundStyle(.white)
        .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
        .shadow(color: .black.opacity(0.35), radius: 8, y: 6)
    }

    @ViewBuilder
    private var icon: some View {
        if let icon = card.icon {
            // 方形 logo 放进圆角容器，容器空白(圆角+内衬)用「对应卡片颜色」填充，
            // 不再是白色方块，logo 和卡片融为一体。
            Image(uiImage: icon)
                .resizable()
                .aspectRatio(contentMode: .fit)
                .frame(width: 22, height: 22)
                .padding(2)
                .background(card.tint, in: RoundedRectangle(cornerRadius: 7, style: .continuous))
        } else {
            Image(systemName: "ticket.fill")
                .font(.system(size: 16, weight: .semibold))
                .foregroundStyle(.white)
                .frame(width: 24, height: 24)
                .background(card.tint.opacity(0.0), in: RoundedRectangle(cornerRadius: 7, style: .continuous))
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
