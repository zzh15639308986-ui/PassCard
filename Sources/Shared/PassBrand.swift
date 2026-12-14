import SwiftUI
import UIKit

/// 识别出的品牌文字 → 真实 App 图标 + 品牌主题色。
/// 匹配不到就退回类型图标/类型色，永远有兜底。
struct PassBrand {
    let asset: String
    let tint: Color
    let keywords: [String]

    init(asset: String, tint: (Int, Int, Int), keywords: [String]) {
        self.asset = asset
        self.tint = Color(red: Double(tint.0) / 255,
                          green: Double(tint.1) / 255,
                          blue: Double(tint.2) / 255)
        self.keywords = keywords
    }

    /// 图标来自 iTunes 官方接口的 App Store 图标（Sources/Shared/Brands/），
    /// 仅用于向用户标示凭证来源。
    static let catalogue: [PassBrand] = [
        PassBrand(asset: "brand_12306", tint: (0x2B, 0x7C, 0xD3), keywords: ["12306", "铁路"]),
        PassBrand(asset: "brand_umetrip", tint: (0x26, 0xA6, 0x5B), keywords: ["航旅纵横"]),
        PassBrand(asset: "brand_zhixing", tint: (0x3D, 0x7E, 0xFF), keywords: ["智行"]),
        PassBrand(asset: "brand_tongcheng", tint: (0x3F, 0xAE, 0x5A), keywords: ["同程"]),
        PassBrand(asset: "brand_ctrip", tint: (0x25, 0x77, 0xE3), keywords: ["携程", "ctrip"]),
        PassBrand(asset: "brand_fliggy", tint: (0xFF, 0xC9, 0x00), keywords: ["飞猪"]),
        PassBrand(asset: "brand_qunar", tint: (0x29, 0xA9, 0xE1), keywords: ["去哪儿", "qunar"]),
        PassBrand(asset: "brand_meituan", tint: (0xFF, 0xC3, 0x00), keywords: ["美团"]),
        PassBrand(asset: "brand_eleme", tint: (0xFF, 0x50, 0x00), keywords: ["淘宝闪购", "饿了么"]),
        PassBrand(asset: "brand_luckin", tint: (0x00, 0x3C, 0x82), keywords: ["瑞幸", "luckin"]),
        PassBrand(asset: "brand_starbucks", tint: (0x00, 0x75, 0x4A), keywords: ["星巴克", "starbucks"]),
        PassBrand(asset: "brand_kfc", tint: (0xE4, 0x00, 0x2B), keywords: ["肯德基", "kfc"]),
        PassBrand(asset: "brand_mcdonald", tint: (0xFF, 0xBC, 0x0D), keywords: ["麦当劳", "mcdonald", "金拱门"]),
        PassBrand(asset: "brand_heytea", tint: (0x4A, 0x4A, 0x4A), keywords: ["喜茶", "heytea"]),
        PassBrand(asset: "brand_mixue", tint: (0xE6, 0x00, 0x12), keywords: ["蜜雪"]),
        PassBrand(asset: "brand_maoyan", tint: (0xEF, 0x42, 0x38), keywords: ["猫眼"]),
        PassBrand(asset: "brand_taopiaopiao", tint: (0xFF, 0x33, 0x66), keywords: ["淘票票"]),
        PassBrand(asset: "brand_damai", tint: (0xFF, 0x2D, 0x79), keywords: ["大麦"]),
        PassBrand(asset: "brand_wanda", tint: (0xB0, 0x1F, 0x24), keywords: ["万达"]),
        PassBrand(asset: "brand_sf", tint: (0xA6, 0x19, 0x2E), keywords: ["顺丰"]),
        PassBrand(asset: "brand_cainiao", tint: (0xFF, 0x6A, 0x00), keywords: ["菜鸟"]),
        PassBrand(asset: "brand_jd", tint: (0xE1, 0x25, 0x1B), keywords: ["京东"]),
        PassBrand(asset: "brand_didi", tint: (0xFF, 0x7E, 0x28), keywords: ["滴滴"]),
        PassBrand(asset: "brand_amap", tint: (0x00, 0x91, 0xFF), keywords: ["高德"]),
        // 快递
        PassBrand(asset: "brand_yunda", tint: (0xF7, 0xC1, 0x00), keywords: ["韵达"]),
        PassBrand(asset: "brand_zto", tint: (0x1B, 0x4F, 0x8B), keywords: ["中通"]),
        PassBrand(asset: "brand_yto", tint: (0x00, 0x53, 0xA0), keywords: ["圆通"]),
        PassBrand(asset: "brand_sto", tint: (0x00, 0x66, 0xB3), keywords: ["申通"]),
        PassBrand(asset: "brand_emscn", tint: (0x00, 0x84, 0x3D), keywords: ["邮政", "ems"]),
        PassBrand(asset: "brand_deppon", tint: (0x00, 0x5A, 0xAA), keywords: ["德邦"]),
        // 茶饮咖啡
        PassBrand(asset: "brand_chagee", tint: (0x00, 0x3A, 0x70), keywords: ["霸王茶姬", "茶姬"]),
        PassBrand(asset: "brand_cotti", tint: (0x00, 0x57, 0xB8), keywords: ["库迪", "cotti"]),
        PassBrand(asset: "brand_xingyunka", tint: (0x00, 0x84, 0x3D), keywords: ["幸运咖"]),
        // 连锁餐饮
        PassBrand(asset: "brand_pizzahut", tint: (0xE3, 0x1E, 0x2B), keywords: ["必胜客", "pizza hut"]),
        PassBrand(asset: "brand_burgerking", tint: (0xD6, 0x23, 0x1E), keywords: ["汉堡王", "burger king"]),
        PassBrand(asset: "brand_dicos", tint: (0x00, 0x53, 0xA0), keywords: ["德克士"]),
        PassBrand(asset: "brand_haidilao", tint: (0xC8, 0x10, 0x2E), keywords: ["海底捞"]),
        // 购物
        PassBrand(asset: "brand_taobao", tint: (0xFF, 0x50, 0x00), keywords: ["淘宝"]),
        PassBrand(asset: "brand_tmall", tint: (0xE4, 0x00, 0x2B), keywords: ["天猫"]),
        PassBrand(asset: "brand_pdd", tint: (0xE0, 0x2E, 0x2E), keywords: ["拼多多"]),
        PassBrand(asset: "brand_vipshop", tint: (0xE4, 0x1E, 0x5A), keywords: ["唯品会", "唯品"]),
        PassBrand(asset: "brand_dewu", tint: (0x1A, 0x1A, 0x1A), keywords: ["得物"]),
        PassBrand(asset: "brand_xianyu", tint: (0xFF, 0xC3, 0x00), keywords: ["闲鱼"]),
        PassBrand(asset: "brand_suning", tint: (0xF7, 0xB5, 0x00), keywords: ["苏宁"]),
        // 生鲜商超
        PassBrand(asset: "brand_hema", tint: (0x00, 0x9E, 0xE0), keywords: ["盒马"]),
        PassBrand(asset: "brand_sams", tint: (0x00, 0x67, 0xB0), keywords: ["山姆"]),
        PassBrand(asset: "brand_yonghui", tint: (0xE4, 0x00, 0x2B), keywords: ["永辉"]),
        PassBrand(asset: "brand_dingdong", tint: (0x00, 0xB2, 0x52), keywords: ["叮咚"]),
        // 便利店
        PassBrand(asset: "brand_familymart", tint: (0x00, 0x9A, 0x4D), keywords: ["全家便利店", "familymart"]),
        PassBrand(asset: "brand_bianlifeng", tint: (0x00, 0xB0, 0x50), keywords: ["便利蜂"]),
        // 出行补充
        PassBrand(asset: "brand_hellobike", tint: (0x00, 0xC1, 0x9E), keywords: ["哈啰"]),
        PassBrand(asset: "brand_caocao", tint: (0x00, 0x9E, 0x60), keywords: ["曹操"]),
        PassBrand(asset: "brand_huaxiaozhu", tint: (0xFF, 0x6B, 0x6B), keywords: ["花小猪"]),
        // 视频会员
        PassBrand(asset: "brand_iqiyi", tint: (0x00, 0xC3, 0x6B), keywords: ["爱奇艺"]),
        PassBrand(asset: "brand_tencentvideo", tint: (0x00, 0x6E, 0xE6), keywords: ["腾讯视频"]),
        PassBrand(asset: "brand_youku", tint: (0x1A, 0x8F, 0xFF), keywords: ["优酷"]),
        PassBrand(asset: "brand_mgtv", tint: (0xFF, 0x7A, 0x00), keywords: ["芒果"]),
        PassBrand(asset: "brand_bilibili", tint: (0xFB, 0x72, 0x99), keywords: ["b站", "哔哩哔哩", "bilibili"]),
        // 加油充电
        PassBrand(asset: "brand_tuanyou", tint: (0xFF, 0x8A, 0x00), keywords: ["团油"]),
        PassBrand(asset: "brand_xiaoju", tint: (0xFF, 0x7E, 0x28), keywords: ["小桔充电"]),
        // 用户提供的品牌 logo（iTunes 抓不到，200×200 等比居中白底）
        PassBrand(asset: "brand_jt", tint: (0xC8, 0x10, 0x2E), keywords: ["极兔"]),
        PassBrand(asset: "brand_naixue", tint: (0x2E, 0x7D, 0x32), keywords: ["奈雪"]),
        PassBrand(asset: "brand_guming", tint: (0x00, 0x6B, 0x3F), keywords: ["古茗"]),
        PassBrand(asset: "brand_chabaidao", tint: (0x1E, 0x88, 0xE5), keywords: ["茶百道"]),
        PassBrand(asset: "brand_hushang", tint: (0xF0, 0x7A, 0x00), keywords: ["沪上阿姨", "沪上"]),
        PassBrand(asset: "brand_shuyi", tint: (0xE4, 0x00, 0x2B), keywords: ["书亦"]),
        PassBrand(asset: "brand_yidiandian", tint: (0x2E, 0x9E, 0x4F), keywords: ["一点点", "1点点", "點點"]),
        PassBrand(asset: "brand_yihetang", tint: (0x2E, 0x7D, 0x32), keywords: ["益禾"]),
        PassBrand(asset: "brand_coco", tint: (0xF0, 0x7A, 0x00), keywords: ["coco", "都可"]),
        PassBrand(asset: "brand_manner", tint: (0x14, 0x14, 0x14), keywords: ["manner"]),
        PassBrand(asset: "brand_tastien", tint: (0xE4, 0x00, 0x2B), keywords: ["塔斯汀"]),
        PassBrand(asset: "brand_laoxiangji", tint: (0x6A, 0xA8, 0x2C), keywords: ["老乡鸡"]),
        PassBrand(asset: "brand_lawson", tint: (0x00, 0x66, 0xB3), keywords: ["罗森"]),
        PassBrand(asset: "brand_seven11", tint: (0x00, 0x7D, 0xC0), keywords: ["7-11", "711", "7-eleven"]),
        PassBrand(asset: "brand_wallace", tint: (0xE4, 0x00, 0x2B), keywords: ["华莱士"]),
        // Round 22: iTunes 官方图标补入（酒店/电商/支付/出行）
        PassBrand(asset: "brand_alipay", tint: (0x16, 0x77, 0xFF), keywords: ["支付宝", "alipay"]),
        PassBrand(asset: "brand_douyin", tint: (0xFE, 0x2C, 0x55), keywords: ["抖音", "douyin"]),
        PassBrand(asset: "brand_dianping", tint: (0xFF, 0x6A, 0x00), keywords: ["大众点评", "点评"]),
        PassBrand(asset: "brand_huazhu", tint: (0x1E, 0x50, 0xA2), keywords: ["华住", "汉庭", "全季", "桔子酒店", "海友"]),
        PassBrand(asset: "brand_yaduo", tint: (0x6D, 0x4C, 0x41), keywords: ["亚朵"]),
        PassBrand(asset: "brand_rujia", tint: (0xF5, 0x82, 0x20), keywords: ["如家", "首旅"]),
        PassBrand(asset: "brand_jinjiang", tint: (0x00, 0x3D, 0xA5), keywords: ["锦江", "麗枫", "丽枫", "维也纳酒店"]),
        PassBrand(asset: "brand_rtart", tint: (0x13, 0xB0, 0x4A), keywords: ["大润发", "rt-mart"]),
        PassBrand(asset: "brand_wumart", tint: (0xE4, 0x00, 0x2B), keywords: ["物美", "多点"]),
        PassBrand(asset: "brand_walmart", tint: (0x00, 0x71, 0xCE), keywords: ["沃尔玛", "walmart"]),
        PassBrand(asset: "brand_costco", tint: (0x00, 0x5D, 0xAA), keywords: ["开市客", "costco"]),
        PassBrand(asset: "brand_hongqi", tint: (0xD8, 0x1E, 0x06), keywords: ["红旗连锁", "红旗便利"]),
        PassBrand(asset: "brand_migu", tint: (0x00, 0x9F, 0xE3), keywords: ["咪咕"]),
        PassBrand(asset: "brand_t3", tint: (0x00, 0x57, 0xFF), keywords: ["t3出行", "T3出行"]),
        PassBrand(asset: "brand_ruqi", tint: (0x00, 0xB5, 0x78), keywords: ["如祺"]),
        // Round 23: 用户提供的 logo（iTunes 无干净消费者 App 的咖啡/便利/中式连锁餐）。
        PassBrand(asset: "brand_tims", tint: (0xC8, 0x10, 0x2E), keywords: ["tims", "天好", "提姆"]),
        PassBrand(asset: "brand_pcoffee", tint: (0x2C, 0x3E, 0x50), keywords: ["太平洋咖啡", "pacific coffee"]),
        PassBrand(asset: "brand_peetes", tint: (0x1A, 0x1A, 0x1A), keywords: ["皮爷", "peet"]),
        PassBrand(asset: "brand_meiyijia", tint: (0xE6, 0x00, 0x12), keywords: ["美宜佳"]),
        PassBrand(asset: "brand_xibei", tint: (0xD8, 0x1E, 0x06), keywords: ["西贝"]),
        PassBrand(asset: "brand_taier", tint: (0x1A, 0x1A, 0x1A), keywords: ["太二"]),
        PassBrand(asset: "brand_waipojia", tint: (0x8B, 0x1A, 0x1A), keywords: ["外婆家"]),
        PassBrand(asset: "brand_xlk", tint: (0xE6, 0x00, 0x12), keywords: ["小龙坎"]),
        PassBrand(asset: "brand_nanh", tint: (0x1F, 0x4E, 0x79), keywords: ["楠火锅", "nanhotpot"]),
        PassBrand(asset: "brand_lvcha", tint: (0x2E, 0x7D, 0x32), keywords: ["绿茶餐厅", "绿茶"]),
    ]

    static func match(_ text: String?) -> PassBrand? {
        guard let text = text?.trimmingCharacters(in: .whitespacesAndNewlines),
              !text.isEmpty else { return nil }
        let lower = text.lowercased()
        return catalogue.first { brand in
            brand.keywords.contains { lower.contains($0) }
        }
    }

    /// 锁屏卡片按 asset 名直接取品牌，配合上面兜底解析后的载荷，旧卡片也能亮。
    static func byAsset(_ asset: String?) -> PassBrand? {
        guard let asset, !asset.isEmpty else { return nil }
        return catalogue.first { $0.asset == asset }
    }

    /// 品牌图标是 XcodeGen 拷进 bundle 根目录的散装 jpg（不在 xcassets 里），
    /// 单靠 UIImage(named:) 在 widget 扩展进程里取不到，导致明明匹配上品牌却回落到通用符号。
    /// 先按名试，取不到就按 bundle 根目录的真实文件路径兜底加载。
    /// 兜底那条每次读盘解码，列表里每行重复取，所以按 asset 名 memo 一份（NSCache 线程安全，
    /// widget/tests 也会离主线程调）。只缓存命中的图；缺失 asset 极少且查找本就廉价。
    var image: UIImage? {
        let key = asset as NSString
        if let cached = PassBrand.imageCache.object(forKey: key) { return cached }
        let loaded = UIImage(named: asset)
            ?? Bundle.main.url(forResource: asset, withExtension: "jpg")
                .flatMap { UIImage(contentsOfFile: $0.path) }
        if let loaded { PassBrand.imageCache.setObject(loaded, forKey: key) }
        return loaded
    }

    private static let imageCache = NSCache<NSString, UIImage>()

    /// 火车票在没有其它平台署名时的默认图标。
    static let trainDefault: PassBrand? = catalogue.first { $0.asset == "brand_12306" }
}

extension Pass {
    /// 品牌命中顺序：后端写回的 brand 字段 → 扫描商家/场所/标题等文字 → 火车票默认 12306。
    /// 中间那步是为了让 brand 字段出现之前识别的旧凭证，装上本版就能立刻亮图标，不必重新识别。
    var brand: PassBrand? {
        if let direct = PassBrand.match(fields.text("brand")) { return direct }
        let haystack = fields.values
            .compactMap(\.stringValue)
            .filter { $0.count <= 40 }
            .joined(separator: " ")
        if let hit = PassBrand.match(haystack) { return hit }
        if type == .train { return PassBrand.trainDefault }
        return nil
    }

    /// 品牌色优先，其次类型色。
    var accentTint: Color { brand?.tint ?? type.tint }
}

/// 凭证行/横幅/归档的图标位：品牌命中时用真实 App 图标，
/// 否则用类型色的圆形符号。
struct PassBrandIcon: View {
    let pass: Pass
    var size: CGFloat

    var body: some View {
        if let brand = pass.brand, let image = brand.image {
            Image(uiImage: image)
                .resizable()
                .frame(width: size, height: size)
                .clipShape(RoundedRectangle(cornerRadius: size * 0.24, style: .continuous))
        } else {
            ZStack {
                Circle()
                    .fill(pass.accentTint.opacity(0.15))
                    .frame(width: size, height: size)
                Image(systemName: pass.type.symbolName)
                    .font(.system(size: size * 0.45, weight: .semibold))
                    .foregroundStyle(pass.accentTint)
            }
        }
    }
}
