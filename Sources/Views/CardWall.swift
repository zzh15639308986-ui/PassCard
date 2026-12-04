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

/// 可手动拖动、也能自己向上漂的品牌墙：一行两个、圆角彩色渐变卡、浅色底。
/// 用原生 SwiftUI ScrollView，所以「拉动」是系统级惯性和手感，宽度天然铺满屏幕；
/// 自动漂移用 scrollPosition 逐格推进，拖动时暂停、松手从当前位置无缝续滚，不跳回顶部。
/// reduceMotion 时不自动漂，但仍然可以手拖。
struct CardWall: View {
    let cards: [WallCard]
    var columns = 2
    var visibleHeight: CGFloat?

    private let cardHeight: CGFloat = 104
    private let gap: CGFloat = 12
    private let driftInterval: TimeInterval = 2.0

    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    /// 整行索引（不是单张），一份的行数。
    private var rows: [[WallCard]] { makeRows() }
    private var rowCount: Int { max(rows.count, 1) }
    private var doubledIDs: [UUID] {
        (rows + rows).flatMap { $0.map(\.id) }
    }

    @State private var anchor: UUID?

    var body: some View {
        GeometryReader { geo in
            let cardWidth = max((geo.size.width - gap * CGFloat(max(columns - 1, 0))) / CGFloat(max(columns, 1)), 1)
            ScrollView {
                LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: gap), count: columns),
                          spacing: gap) {
                    ForEach(doubledIDs, id: \.self) { uid in
                        if let card = lookup(uid) {
                            MiniWallCard(card: card, width: cardWidth, height: cardHeight)
                        }
                    }
                }
                .scrollTargetLayout()
            }
            .scrollTargetBehavior(.viewAligned)
            .scrollPosition(id: $anchor, anchor: .top)
            .onAppear {
                if anchor == nil { anchor = doubledIDs.first }
                if !reduceMotion { startDrift() }
            }
            .onChange(of: reduceMotion) { _, off in
                if off { stopDrift() } else { startDrift() }
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .frame(height: visibleHeight)
        .mask(edgeFade)
    }

    private func lookup(_ uid: UUID) -> WallCard? {
        for row in rows {
            if let c = row.first(where: { $0.id == uid }) { return c }
        }
        return nil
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

    /// 上下渐隐遮罩，卡片飘出边界时软消失而不是被硬切。顶部带留得更长（0.32），
    /// 让墙顶到标题下时第一排卡片柔和淡入，和「凭证」标题之间没有硬边。
    private var edgeFade: some View {
        LinearGradient(stops: [
            .init(color: .clear, location: 0.0),
            .init(color: .black, location: 0.32),
            .init(color: .black, location: 0.82),
            .init(color: .clear, location: 1.0),
        ], startPoint: .top, endPoint: .bottom)
    }

    // MARK: - 自动漂移

    private func startDrift() {
        stopDrift()
        timer = Timer.scheduledTimer(withTimeInterval: driftInterval, repeats: true) { _ in
            advance()
        }
        if let t = timer { RunLoop.main.add(t, forMode: .common) }
    }

    private func stopDrift() {
        timer?.invalidate()
        timer = nil
    }

    private func advance() {
        let ids = doubledIDs
        guard ids.count > 1 else { return }
        let current = anchor.flatMap { id in ids.firstIndex(of: id) } ?? 0
        let next = (current + 1) % ids.count
        withAnimation(.easeInOut(duration: 0.5)) {
            anchor = ids[next]
        }
    }

    @State private var timer: Timer?
}

/// 墙里的一张卡：品牌图标（白底圆角）在上，品牌名大字在下，圆角彩色渐变底。
struct MiniWallCard: View {
    let card: WallCard
    let width: CGFloat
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
