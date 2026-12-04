import SwiftUI
import UIKit
import QuartzCore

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
/// 用真正的 UIScrollView：宽度铺满（靠 sizeThatFits 修好塌陷）、原生惯性可拖；
/// 空闲时按固定像素速度连续推进 contentOffset，滚过「一份高度」就无感减一份，
/// 头尾接得上、循环不断；拖动/减速时只暂停推进、不跳位，松手从当前位置无缝续滚。
/// reduceMotion 时不自动漂，但仍可手拖。
struct CardWall: View {
    let cards: [WallCard]
    var columns = 2
    var visibleHeight: CGFloat?

    private let cardHeight: CGFloat = 104
    private let gap: CGFloat = 12
    private let pxPerSec: CGFloat = 18

    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        let rows = makeRows()
        let doubled = rows + rows
        GeometryReader { geo in
            let cardWidth = max((geo.size.width - gap * CGFloat(max(columns - 1, 0))) / CGFloat(max(columns, 1)), 1)
            WallScrollView(
                content: GridContent(rows: doubled, cardWidth: cardWidth, cardHeight: cardHeight, gap: gap),
                oneCopyHeight: CGFloat(max(rows.count, 1)) * (cardHeight + gap),
                autoScroll: !reduceMotion,
                pxPerSec: pxPerSec
            )
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .frame(height: visibleHeight)
        .mask(edgeFade)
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
}

/// 墙里的网格（两份行），交给 ScrollView 滚动。
private struct GridContent: View {
    let rows: [[WallCard]]
    let cardWidth: CGFloat
    let cardHeight: CGFloat
    let gap: CGFloat

    var body: some View {
        VStack(spacing: gap) {
            ForEach(0..<max(rows.count, 1), id: \.self) { r in
                if r < rows.count {
                    HStack(spacing: gap) {
                        ForEach(Array(rows[r].enumerated()), id: \.offset) { _, card in
                            MiniWallCard(card: card, width: cardWidth, height: cardHeight)
                        }
                    }
                }
            }
        }
    }
}

/// 真实 UIScrollView + CADisplayLink：拖动交给系统，空闲时按固定像素速度推进
/// contentOffset，滚过一份高度就减一份循环（头尾无缝）。拖动/减速时只停推进、不跳位。
private struct WallScrollView: UIViewRepresentable {
    let content: GridContent
    let oneCopyHeight: CGFloat
    let autoScroll: Bool
    let pxPerSec: CGFloat

    /// 关键修复：iOS 16 起 SwiftUI 用 sizeThatFits 量 representable。UIScrollView 没有
    /// 固有尺寸，默认会塌成内容的最小宽度 → 卡片变窄胶囊、内容不够高 → 既挤又滑不动。
    /// 这里直接返回 SwiftUI 给的尺寸，保证铺满。
    func sizeThatFits(_ proposal: ProposedViewSize, uiView: UIScrollView, context: Context) -> CGSize? {
        CGSize(width: proposal.width ?? uiView.frame.width,
               height: proposal.height ?? uiView.frame.height)
    }

    func makeUIView(context: Context) -> UIScrollView {
        let scroll = UIScrollView()
        scroll.showsVerticalScrollIndicator = false
        scroll.alwaysBounceVertical = true
        scroll.delegate = context.coordinator
        scroll.contentInsetAdjustmentBehavior = .never

        let controller = context.coordinator.controller
        let host = controller.view!
        host.translatesAutoresizingMaskIntoConstraints = false
        scroll.addSubview(host)
        let guide = scroll.frameLayoutGuide
        let height = host.heightAnchor.constraint(equalToConstant: 0)
        NSLayoutConstraint.activate([
            host.topAnchor.constraint(equalTo: scroll.topAnchor),
            host.leadingAnchor.constraint(equalTo: scroll.leadingAnchor),
            host.widthAnchor.constraint(equalTo: guide.widthAnchor),
            height,
        ])
        context.coordinator.host = host
        context.coordinator.heightConstraint = height

        if autoScroll {
            let link = CADisplayLink(target: context.coordinator, selector: #selector(Coordinator.tick))
            link.add(to: .main, forMode: .common)
            context.coordinator.link = link
        }
        return scroll
    }

    func updateUIView(_ uiView: UIScrollView, context: Context) {
        context.coordinator.controller.rootView = content
        context.coordinator.parentHeight = uiView.frame.height
        context.coordinator.refreshContent(in: uiView)
    }

    func makeCoordinator() -> Coordinator { Coordinator(self) }

    /// 视图移除时停掉 CADisplayLink，否则它强引用 Coordinator 造成泄漏并继续后台空跑。
    static func dismantleUIView(_ uiView: UIScrollView, coordinator: Coordinator) {
        coordinator.link?.invalidate()
        coordinator.link = nil
    }

    final class Coordinator: NSObject, UIScrollViewDelegate {
        let oneCopy: CGFloat
        let pxPerSec: CGFloat
        let controller: UIHostingController<GridContent>
        weak var host: UIView?
        var heightConstraint: NSLayoutConstraint?
        var link: CADisplayLink?
        var parentHeight: CGFloat = 0
        var contentHeight: CGFloat = 0
        var isBusy = false
        private var last: CFTimeInterval = 0

        init(_ parent: WallScrollView) {
            self.oneCopy = parent.oneCopyHeight
            self.pxPerSec = parent.pxPerSec
            self.controller = UIHostingController(rootView: parent.content)
        }

        func refreshContent(in scroll: UIScrollView) {
            guard let host = host else { return }
            let w = scroll.frame.width
            guard w > 0 else { return }
            let target = CGSize(width: w, height: 0)
            let fitting = host.systemLayoutSizeFitting(
                target,
                withHorizontalFittingPriority: .required,
                verticalFittingPriority: .fittingSizeLevel)
            let h = fitting.height
            guard h > 0, abs(h - contentHeight) > 0.5 else { return }
            contentHeight = h
            heightConstraint?.constant = h
            scroll.contentSize = CGSize(width: w, height: h)
            scroll.layoutIfNeeded()
        }

        func scrollViewWillBeginDragging(_ scrollView: UIScrollView) { isBusy = true }
        func scrollViewDidEndDragging(_ scrollView: UIScrollView, willDecelerate decelerate: Bool) {
            if !decelerate { isBusy = false }
        }
        func scrollViewDidEndDecelerating(_ scrollView: UIScrollView) { isBusy = false }

        @objc func tick() {
            // 关键：isTracking 在手指一按下(touchesBegan)就为真，比 isBusy(靠 willBeginDragging，
            // 要拖过阈值才触发)早一步。之前只挡 isBusy，按下后那几帧仍写 contentOffset，
            // 每写一次就把还没成形的拖动手势打断 → 永远进不了拖拽态 → 拉不动。
            // 这里直接读 UIScrollView 实时状态：只要手指还按着或在拖/在惯性，就完全不碰 offset。
            guard let scroll = host?.superview as? UIScrollView, oneCopy > 0,
                  !isBusy, !scroll.isTracking, !scroll.isDragging, !scroll.isDecelerating else {
                last = 0
                return
            }
            if contentHeight == 0 { refreshContent(in: scroll) }
            let now = CACurrentMediaTime()
            let dt = last == 0 ? 0 : min(now - last, 0.05)
            last = now
            var y = scroll.contentOffset.y + pxPerSec * CGFloat(dt)
            if y >= oneCopy { y -= oneCopy }
            if y < 0 { y += oneCopy }
            scroll.contentOffset.y = y
        }
    }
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
