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

/// 品牌墙：一行两个圆角彩色渐变卡，浅色底。
///
/// 自动上漂做成「传送带」：双份内容按时间驱动的平滑位移(TimelineView)，
/// 匀速连续、头尾无缝循环——这是 iOS 17 上唯一能做到「连续不停」的方式
/// （原生 ScrollView 的程序化滚动只能一行行跳 scrollTo，做不到匀速，已被否掉）。
///
/// 关键：用 GeometryReader 把墙**裁进视口**(标题下方~胶囊上方的安全区高度)。
/// 之前用普通 VStack 会按 200 张卡的完整高度撑开、溢出整屏，把「凭证」标题和底部
/// 胶囊栏都盖住、还挤掉了「新增凭证」按钮。GeometryReader 给固定视口 + clipped 才修好。
///
/// 叠一个拖动手势：默认一直漂，手指一按立即接管(暂停自动漂)，松手从拖到的位置接着漂、不回跳。
/// reduceMotion 时完全不漂，退化成普通可拖动 ScrollView。
struct CardWall: View {
    let cards: [WallCard]
    var columns = 2
    var visibleHeight: CGFloat?

    private let cardHeight: CGFloat = 104
    private let gap: CGFloat = 12
    private let speed: CGFloat = 18        // 点/秒，慢，别晕

    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    // 传送带位置：pos = base + speed * elapsed(+ 拖动位移)，再对 oneCopyHeight 取模实现无缝循环。
    @State private var startDate = Date()
    @State private var base: CGFloat = 0
    @State private var isDragging = false
    @State private var dragFreezeDate = Date()   // 按下瞬间(冻结自动漂)
    @State private var dragDelta: CGFloat = 0     // 本次拖动累计位移

    private var rowHeight: CGFloat { cardHeight + gap }

    var body: some View {
        let rows = makeRows()
        let doubled = rows + rows
        let oneCopyHeight = CGFloat(max(rows.count, 1)) * rowHeight

        GeometryReader { geo in
            let viewport = geo.size.height
            if reduceMotion {
                staticScroll(rows: rows)
                    .frame(width: geo.size.width, height: viewport)
            } else {
                conveyor(doubled: doubled, oneCopyHeight: oneCopyHeight,
                         width: geo.size.width, viewport: viewport)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .frame(height: visibleHeight)
        .mask(edgeFade)
    }

    // MARK: - 传送带(自动漂)，裁进 viewport 高度

    @ViewBuilder
    private func conveyor(doubled: [[WallCard]], oneCopyHeight: CGFloat,
                          width: CGFloat, viewport: CGFloat) -> some View {
        TimelineView(.animation) { timeline in
            // 拖动中冻结自动漂(elapsed=0)，只跟手指走；松手后从当前位置时间重启 → 不回跳。
            let elapsed = isDragging
                ? dragFreezeDate.timeIntervalSince(startDate)
                : timeline.date.timeIntervalSince(startDate)
            let pos = base + speed * CGFloat(elapsed) + (isDragging ? dragDelta : 0)
            let y = mod(pos, oneCopyHeight)
            VStack(spacing: gap) {
                ForEach(Array(doubled.enumerated()), id: \.offset) { _, rowCards in
                    HStack(spacing: gap) {
                        ForEach(Array(rowCards.enumerated()), id: \.offset) { _, card in
                            MiniWallCard(card: card, width: 0, height: cardHeight)
                        }
                    }
                }
            }
            .padding(.horizontal, 14)
            .padding(.top, 8)
            .padding(.bottom, 8)
            .frame(width: width, alignment: .top)
            .offset(y: -y)
            .frame(width: width, height: viewport, alignment: .top)
            .clipped()
            .contentShape(Rectangle())
            .gesture(dragGesture(oneCopyHeight: oneCopyHeight))
        }
    }

    private func dragGesture(oneCopyHeight: CGFloat) -> some Gesture {
        DragGesture(minimumDistance: 0)
            .onChanged { value in
                if !isDragging {
                    // 按下瞬间：把「已经漂到的位置」烙进 base，时间从此刻重启，
                    // 之后 elapsed=0(冻结)，墙只跟手指走。
                    let now = Date()
                    base = base + speed * CGFloat(now.timeIntervalSince(startDate))
                    startDate = now
                    dragFreezeDate = now
                    isDragging = true
                }
                dragDelta = -value.translation.height
            }
            .onEnded { value in
                // 松手：把本次拖动位移也烙进 base，时间从松手这刻重启 → 接着匀速漂、不回跳。
                base = mod(base + (-value.translation.height), oneCopyHeight)
                let now = Date()
                startDate = now
                dragFreezeDate = now
                isDragging = false
                dragDelta = 0
            }
    }

    // MARK: - 静态可滚动(reduceMotion，不自动漂)

    @ViewBuilder
    private func staticScroll(rows: [[WallCard]]) -> some View {
        ScrollView(.vertical, showsIndicators: false) {
            LazyVStack(spacing: gap) {
                ForEach(Array(rows.enumerated()), id: \.offset) { _, rowCards in
                    HStack(spacing: gap) {
                        ForEach(Array(rowCards.enumerated()), id: \.offset) { _, card in
                            MiniWallCard(card: card, width: 0, height: cardHeight)
                        }
                    }
                }
            }
            .padding(.horizontal, 14)
            .padding(.top, 8)
            .padding(.bottom, 8)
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

/// 正模：结果始终落在 [0, m)。负值也绕回去，保证无缝循环不跳。
private func mod(_ x: CGFloat, _ m: CGFloat) -> CGFloat {
    guard m > 0 else { return 0 }
    let r = x.truncatingRemainder(dividingBy: m)
    return r >= 0 ? r : r + m
}

/// 墙里的一张卡：品牌图标(圆角容器、容器底色=卡片色)在上，品牌名大字在下，圆角彩色渐变底。
/// 宽度交给列宽（width<=0 时不固定宽度）。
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
                .resizable()
                .aspectRatio(contentMode: .fit)
                .frame(width: 22, height: 22)
                .padding(2)
                .background(card.tint.opacity(0.0), in: RoundedRectangle(cornerRadius: 7, style: .continuous))
        }
    }

    private var cardBackground: some View {
        ZStack {
            card.tint
            LinearGradient(
                colors: [Color.white.opacity(0.12), Color.black.opacity(0.5)],
                startPoint: .topLeading, endPoint: .bottomTrailing
            )
        }
    }
}
