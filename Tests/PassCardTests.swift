import CoreLocation
import UIKit
import XCTest
@testable import PassCard

/// These tests pin the contract with the recognition backend. The JSON literals
/// are byte-for-byte shaped like what `pipeline._finish` returns, so a rename on
/// the Python side breaks a test here instead of shipping a blank card.
final class PassCardTests: XCTestCase {

    // MARK: - Backend payload decoding

    func testDecodesRealBackendTrainPayload() throws {
        let json = """
        {
          "type": "train",
          "type_label": "火车票",
          "fields": {
            "train_no": "G102",
            "depart_at": "2026-11-28T14:30:00",
            "from_station": "上海虹桥",
            "to_station": "北京南",
            "seat": "07车09F号",
            "seat_class": "二等座"
          },
          "errors": [],
          "warnings": ["dropped unknown field 'platform'"],
          "fallback_used": false,
          "image_sha256": "9f2c1a",
          "model_calls": 2,
          "tokens": {"completion_tokens": 240, "prompt_tokens": 1600, "total_tokens": 1840},
          "elapsed_ms": 8421,
          "cache_hit": false,
          "ok": true
        }
        """
        let result = try decode(json)

        XCTAssertEqual(result.type, .train)
        XCTAssertEqual(result.typeLabel, "火车票")
        XCTAssertTrue(result.ok)
        XCTAssertEqual(result.modelCalls, 2)
        XCTAssertEqual(result.elapsedMs, 8421)
        XCTAssertEqual(result.imageSha256, "9f2c1a")
        XCTAssertFalse(result.cacheHit)
        XCTAssertFalse(result.fallbackUsed)
        XCTAssertEqual(result.totalTokens, 1840)
        XCTAssertEqual(result.fields.text("train_no"), "G102")
        XCTAssertEqual(result.warnings, ["dropped unknown field 'platform'"])
        XCTAssertNotNil(result.fields.date("depart_at"))
    }

    /// Real Ark responses include `total_tokens` next to the parts; the
    /// backend's own fake client does not. Both shapes must give one number,
    /// otherwise the token cost shown for a recognition is wrong by 2x.
    func testTotalTokensDoesNotDoubleCountTheReportedTotal() throws {
        let reported = try decode(minimalResult(
            tokens: #"{"completion_tokens":240,"prompt_tokens":1600,"total_tokens":1840}"#))
        let partsOnly = try decode(minimalResult(
            tokens: #"{"completion_tokens":240,"prompt_tokens":1600}"#))
        let empty = try decode(minimalResult(tokens: "{}"))

        XCTAssertEqual(reported.totalTokens, 1840)
        XCTAssertEqual(partsOnly.totalTokens, 1840)
        XCTAssertEqual(empty.totalTokens, 0)
    }

    func testDecodesValidationFailurePayload() throws {
        let json = """
        {
          "type": "train",
          "type_label": "火车票",
          "fields": {"train_no": "G102"},
          "errors": ["缺少必填字段: depart_at"],
          "warnings": [],
          "fallback_used": true,
          "image_sha256": "aa",
          "model_calls": 3,
          "tokens": {},
          "elapsed_ms": 1200,
          "cache_hit": false,
          "ok": false
        }
        """
        let result = try decode(json)

        XCTAssertFalse(result.ok)
        XCTAssertTrue(result.fallbackUsed)
        XCTAssertEqual(result.errors.count, 1)
        XCTAssertTrue(result.tokens.isEmpty)
        XCTAssertEqual(result.totalTokens, 0)
    }

    func testDecodesUnknownTypePayload() throws {
        let json = """
        {
          "type": "unknown",
          "type_label": "未识别",
          "fields": {},
          "errors": [],
          "warnings": ["classifier output unresolvable, used fallback prompt"],
          "fallback_used": true,
          "image_sha256": "bb",
          "model_calls": 2,
          "tokens": {"total_tokens": 900},
          "elapsed_ms": 5000,
          "cache_hit": false,
          "ok": true
        }
        """
        let result = try decode(json)

        XCTAssertEqual(result.type, .unknown)
        XCTAssertTrue(result.fields.isEmpty)
    }

    func testEveryBackendTypeIdentifierDecodes() throws {
        let identifiers = ["pickup_food", "pickup_parcel", "train", "flight", "movie",
                           "show", "ride", "voucher", "subscription", "unknown"]
        for identifier in identifiers {
            let decoded = PassType(rawValue: identifier)
            XCTAssertNotNil(decoded, "PassType is missing raw value \(identifier)")
            XCTAssertEqual(decoded?.rawValue, identifier)
            XCTAssertFalse(decoded?.label.isEmpty ?? true, "\(identifier) has no label")
            XCTAssertFalse(decoded?.symbolName.isEmpty ?? true, "\(identifier) has no symbol")
        }
        XCTAssertEqual(PassType.allCases.count, identifiers.count + 1,
                       "only the local-only .event type may exceed the backend list")
        XCTAssertEqual(PassType(rawValue: "event"), .event)
    }

    /// `unknown` results skip the backend's field normalisation, so the model
    /// can nest a value. That must not throw away the whole payload.
    func testNestedFieldValueDecodesAsNull() throws {
        let json = """
        {
          "type": "unknown",
          "type_label": "未识别",
          "fields": {"detail": {"a": 1}, "list": [1, 2], "code": "1234"},
          "errors": [], "warnings": [], "fallback_used": true,
          "image_sha256": "cc", "model_calls": 2, "tokens": {},
          "elapsed_ms": 1, "cache_hit": false, "ok": true
        }
        """
        let result = try decode(json)

        XCTAssertEqual(result.fields.count, 3)
        XCTAssertEqual(result.fields["detail"], .null)
        XCTAssertEqual(result.fields["list"], .null)
        XCTAssertEqual(result.fields.text("code"), "1234")
    }

    func testRejectsPayloadWithMissingKeys() {
        let json = #"{"type": "train", "fields": {}}"#
        XCTAssertThrowsError(try decode(json))
    }

    // MARK: - Date parsing

    func testParsesNaiveIsoformatFromPython() {
        // datetime.isoformat() omits the offset for naive values.
        let date = PassDateParser.parse("2026-11-28T14:30:00")
        XCTAssertNotNil(date)
        let calendar = Calendar.current
        XCTAssertEqual(calendar.component(.year, from: date!), 2026)
        XCTAssertEqual(calendar.component(.month, from: date!), 11)
        XCTAssertEqual(calendar.component(.day, from: date!), 28)
        XCTAssertEqual(calendar.component(.hour, from: date!), 14)
        XCTAssertEqual(calendar.component(.minute, from: date!), 30)
    }

    func testParsesOffsetAndFractionalIsoformat() {
        XCTAssertNotNil(PassDateParser.parse("2026-11-28T14:30:00+08:00"))
        XCTAssertNotNil(PassDateParser.parse("2026-11-28T14:30:00Z"))
        XCTAssertNotNil(PassDateParser.parse("2026-11-28T14:30:00.123456+08:00"))
        XCTAssertNotNil(PassDateParser.parse("2026-11-28T14:30"))
        XCTAssertNotNil(PassDateParser.parse("2026-11-28"))
    }

    func testUnparseableDateReturnsNilInsteadOfThrowing() {
        XCTAssertNil(PassDateParser.parse("待定"))
        XCTAssertNil(PassDateParser.parse(""))
        XCTAssertNil(PassDateParser.parse("   "))
        XCTAssertNil(PassDateParser.parse("2026年11月28日 14:30"))
    }

    // MARK: - Presentation

    func testTrainPresentation() throws {
        let pass = try makePass("train", """
        {"train_no":"G102","depart_at":"2099-11-28T14:30:00","from_station":"上海虹桥",
         "to_station":"北京南","carriage":"07","seat":"09F","seat_class":"二等座","gate":"12"}
        """)
        let presentation = pass.presentation

        XCTAssertEqual(presentation.title, "上海虹桥 → 北京南")
        XCTAssertEqual(presentation.primary, "G102")
        XCTAssertTrue(presentation.secondary.contains("07车"), presentation.secondary)
        XCTAssertTrue(presentation.secondary.contains("09F"), presentation.secondary)
        XCTAssertNotNil(presentation.countdownEnd)
        XCTAssertEqual(presentation.countdownLabel, "发车")
    }

    /// The model sometimes already spells the unit out; "07车车" on a card is a
    /// visible defect.
    func testUnitSuffixIsNotDoubled() throws {
        let spelled = try makePass("train", #"{"train_no":"G1","carriage":"07车"}"#).presentation
        XCTAssertTrue(spelled.secondary.contains("07车"))
        XCTAssertFalse(spelled.secondary.contains("07车车"))

        let screenSpelled = try makePass("movie", #"{"title":"X","screen":"3号厅"}"#).presentation
        XCTAssertTrue(screenSpelled.secondary.contains("3号厅"))
        XCTAssertFalse(screenSpelled.secondary.contains("3号厅厅"))
    }

    func testPastEventProducesNoCountdown() throws {
        let pass = try makePass("train", #"{"train_no":"G102","depart_at":"2001-01-01T08:00:00"}"#)
        XCTAssertNil(pass.presentation.countdownEnd)
        XCTAssertNil(pass.presentation.countdownLabel)
        let state = PassActivityAttributes.ContentState(pass)
        XCTAssertNil(state.countdownEnd)
        XCTAssertNil(state.countdownStart)
    }

    func testFutureEventProducesCountdown() throws {
        let pass = try makePass("flight", #"{"flight_no":"MU5137","depart_at":"2099-06-01T09:00:00"}"#)
        XCTAssertNotNil(pass.presentation.countdownEnd)
        let state = PassActivityAttributes.ContentState(pass)
        XCTAssertNotNil(state.countdownStart)
        XCTAssertNotNil(state.countdownEnd)
        XCTAssertLessThanOrEqual(state.countdownStart!, state.countdownEnd!)
    }

    func testPickupFoodPresentation() throws {
        let pass = try makePass("pickup_food", """
        {"code":"A2048","store":"喜茶","order_no":"8821","pickup_by":"2099-01-01T12:00:00"}
        """)
        let presentation = pass.presentation

        XCTAssertEqual(presentation.title, "喜茶")
        XCTAssertEqual(presentation.primary, "A2048")
        XCTAssertTrue(presentation.secondary.contains("8821"))
        XCTAssertEqual(presentation.countdownLabel, "取餐")
    }

    func testPickupParcelOrdersBrandCodeThenLocation() throws {
        let pass = try makePass("pickup_parcel", #"{"code":"2-1-210533","carrier":"韵达快递","station":"牧原宿舍1栋"}"#)
        XCTAssertEqual(pass.presentation.title, "韵达快递")
        XCTAssertEqual(pass.presentation.primary, "2-1-210533")
        XCTAssertEqual(pass.presentation.secondary, "牧原宿舍1栋")
    }

    func testPickupParcelFallsBackToCarrierAsTitle() throws {
        let pass = try makePass("pickup_parcel", #"{"code":"7-2-1006","carrier":"菜鸟驿站"}"#)
        XCTAssertEqual(pass.presentation.title, "菜鸟驿站")
        XCTAssertEqual(pass.presentation.primary, "7-2-1006")
    }

    func testFlightPresentation() throws {
        let pass = try makePass("flight", """
        {"flight_no":"MU5137","depart_at":"2099-06-01T09:00:00","from_airport":"上海浦东",
         "to_airport":"北京首都","terminal_from":"2","gate":"C40","seat":"32A"}
        """)
        let presentation = pass.presentation

        XCTAssertEqual(presentation.title, "上海浦东 → 北京首都")
        XCTAssertEqual(presentation.primary, "MU5137")
        XCTAssertTrue(presentation.secondary.contains("T2"))
        XCTAssertTrue(presentation.secondary.contains("C40登机口"))
        XCTAssertEqual(presentation.countdownLabel, "登机")
    }

    func testMoviePresentation() throws {
        let pass = try makePass("movie", """
        {"title":"流浪地球3","start_at":"2099-02-10T19:30:00","cinema":"万达影城",
         "screen":"5","seat":"8排12座","language":"国语"}
        """)
        let presentation = pass.presentation

        XCTAssertEqual(presentation.title, "流浪地球3")
        XCTAssertEqual(presentation.primary, "万达影城")
        XCTAssertTrue(presentation.secondary.contains("5厅"))
        XCTAssertTrue(presentation.secondary.contains("8排12座"))
    }

    func testShowPresentationPrefersVenue() throws {
        let pass = try makePass("show", #"{"title":"话剧","venue":"大剧院","seat":"A区3排"}"#)
        XCTAssertEqual(pass.presentation.primary, "大剧院")
        XCTAssertTrue(pass.presentation.secondary.contains("A区3排"))
    }

    func testRidePresentation() throws {
        let pass = try makePass("ride", """
        {"plate_no":"沪A12345","platform":"滴滴","vehicle_color":"白色","vehicle":"轩逸",
         "destination":"人民广场"}
        """)
        let presentation = pass.presentation

        XCTAssertEqual(presentation.title, "人民广场")
        XCTAssertEqual(presentation.primary, "沪A12345")
        XCTAssertTrue(presentation.secondary.contains("滴滴"))
    }

    func testVoucherPresentation() throws {
        let pass = try makePass("voucher", #"{"code":"SAVE30","merchant":"星巴克","value":"30元"}"#)
        XCTAssertEqual(pass.presentation.title, "星巴克")
        XCTAssertEqual(pass.presentation.primary, "SAVE30")
        XCTAssertTrue(pass.presentation.secondary.contains("30元"))
    }

    func testSubscriptionPresentation() throws {
        let pass = try makePass("subscription", """
        {"service":"iCloud+","price":21,"currency":"¥","cycle":"monthly",
         "next_charge_at":"2099-01-05T00:00:00","status":"active"}
        """)
        let presentation = pass.presentation

        XCTAssertEqual(presentation.title, "iCloud+")
        XCTAssertTrue(presentation.primary.contains("21"), presentation.primary)
        XCTAssertTrue(presentation.secondary.contains("每月"), presentation.secondary)
        XCTAssertTrue(presentation.secondary.contains("生效中"), presentation.secondary)
        XCTAssertEqual(presentation.countdownLabel, "扣款")
    }

    func testUnknownPresentationHasADisplayablePrimary() throws {
        let withNote = try makePass("unknown", #"{"notes":"会员卡 8899"}"#)
        XCTAssertEqual(withNote.presentation.primary, "会员卡 8899")
        XCTAssertEqual(withNote.presentation.title, "未识别的凭证")

        let empty = try makePass("unknown", "{}")
        XCTAssertEqual(empty.presentation.primary, "—")
        XCTAssertNil(empty.presentation.countdownEnd)
    }

    func testSecondaryIsCappedAtThreeParts() throws {
        let pass = try makePass("train", """
        {"train_no":"G102","depart_at":"2099-01-01T08:00:00","carriage":"07","seat":"09F",
         "seat_class":"二等座","gate":"12"}
        """)
        let parts = pass.presentation.secondary.components(separatedBy: " · ")
        XCTAssertLessThanOrEqual(parts.count, 3, pass.presentation.secondary)
    }

    func testContentStateCarriesEverythingTheWidgetNeeds() throws {
        let pass = try makePass("train", #"{"train_no":"G102","depart_at":"2099-01-01T08:00:00"}"#)
        let state = PassActivityAttributes.ContentState(pass)

        XCTAssertEqual(state.title, pass.presentation.title)
        XCTAssertEqual(state.primary, "G102")
        XCTAssertEqual(state.symbolName, PassType.train.symbolName)
        XCTAssertFalse(state.title.isEmpty)
        XCTAssertFalse(state.primary.isEmpty)
    }

    // MARK: - Brand matching

    func testBrandMatchesRealNamesAndFallsBack() throws {
        XCTAssertEqual(PassBrand.match("铁路12306")?.asset, "brand_12306")
        XCTAssertEqual(PassBrand.match("瑞幸咖啡")?.asset, "brand_luckin")
        XCTAssertEqual(PassBrand.match("星巴克中国")?.asset, "brand_starbucks")
        XCTAssertEqual(PassBrand.match("饿了么")?.asset, "brand_eleme")
        XCTAssertEqual(PassBrand.match("淘宝闪购")?.asset, "brand_eleme")
        XCTAssertNil(PassBrand.match("路边小摊"))
        XCTAssertNil(PassBrand.match(nil))
        XCTAssertNil(PassBrand.match(""))
    }

    func testBrandExpandedCatalogue() throws {
        XCTAssertEqual(PassBrand.match("韵达快递")?.asset, "brand_yunda")
        XCTAssertEqual(PassBrand.match("中通")?.asset, "brand_zto")
        XCTAssertEqual(PassBrand.match("霸王茶姬")?.asset, "brand_chagee")
        XCTAssertEqual(PassBrand.match("盒马鲜生")?.asset, "brand_hema")
        XCTAssertEqual(PassBrand.match("拼多多")?.asset, "brand_pdd")
        // 淘宝闪购仍优先归饿了么（eleme 在库里排在淘宝前面）。
        XCTAssertEqual(PassBrand.match("淘宝闪购")?.asset, "brand_eleme")
        XCTAssertEqual(PassBrand.match("淘宝订单")?.asset, "brand_taobao")
        // 用户补的 logo 品牌。
        XCTAssertEqual(PassBrand.match("极兔速递")?.asset, "brand_jt")
        XCTAssertEqual(PassBrand.match("1點點")?.asset, "brand_yidiandian")
        XCTAssertEqual(PassBrand.match("罗森便利店")?.asset, "brand_lawson")
        XCTAssertEqual(PassBrand.match("华莱士")?.asset, "brand_wallace")
        // Round 22 补入：支付 / 电商 / 酒店 / 出行。
        XCTAssertEqual(PassBrand.match("支付宝账单")?.asset, "brand_alipay")
        XCTAssertEqual(PassBrand.match("抖音团购")?.asset, "brand_douyin")
        XCTAssertEqual(PassBrand.match("大众点评")?.asset, "brand_dianping")
        XCTAssertEqual(PassBrand.match("汉庭酒店")?.asset, "brand_huazhu")   // 华住系子品牌
        XCTAssertEqual(PassBrand.match("开市客会员")?.asset, "brand_costco")
        XCTAssertEqual(PassBrand.match("T3出行订单")?.asset, "brand_t3")
        // Round 23 用户 logo 品牌（咖啡 / 便利 / 中式连锁餐）。
        XCTAssertEqual(PassBrand.match("Tims咖啡")?.asset, "brand_tims")
        XCTAssertEqual(PassBrand.match("西贝莜面村")?.asset, "brand_xibei")
        XCTAssertEqual(PassBrand.match("太二酸菜鱼")?.asset, "brand_taier")
        XCTAssertEqual(PassBrand.match("外婆家")?.asset, "brand_waipojia")
        XCTAssertEqual(PassBrand.match("小龙坎老火锅")?.asset, "brand_xlk")
        XCTAssertEqual(PassBrand.match("绿茶餐厅")?.asset, "brand_lvcha")
    }

    func testPassUsesBrandTintAndContentStateCarriesBrand() throws {
        let pass = try makePass("pickup_food", #"{"code":"A100","brand":"瑞幸咖啡"}"#)
        XCTAssertEqual(pass.brand?.asset, "brand_luckin")
        XCTAssertEqual(pass.accentTint, pass.brand?.tint)
        XCTAssertEqual(PassActivityAttributes.ContentState(pass).brand, "brand_luckin")

        let plain = try makePass("pickup_food", #"{"code":"A100"}"#)
        XCTAssertNil(plain.brand)
        XCTAssertEqual(plain.accentTint, PassType.pickupFood.tint)
        XCTAssertNil(PassActivityAttributes.ContentState(plain).brand)
    }

    func testBrandFallsBackToTextAndTrainDefault() throws {
        // 旧凭证没有 brand 字段，装上新版从商家文字直接命中，不必重新识别。
        let mixue = Pass(type: .pickupFood,
                         fields: ["merchant": .string("蜜雪冰城"), "code": .string("8234")])
        XCTAssertEqual(mixue.brand?.asset, "brand_mixue")

        // 火车票没有任何品牌署名时默认 12306。
        let bare = Pass(type: .train,
                        fields: ["train_no": .string("G3425"),
                                 "from_station": .string("濮阳东"),
                                 "to_station": .string("南阳东")])
        XCTAssertEqual(bare.brand?.asset, "brand_12306")

        // 显式 brand 字段仍然优先于兜底。
        let explicit = Pass(type: .train,
                            fields: ["brand": .string("智行"), "train_no": .string("G3425")])
        XCTAssertEqual(explicit.brand?.asset, "brand_zhixing")

        // 超长字段（二维码 blob）不参与匹配，避免子串误命中。
        let blob = Pass(type: .pickupFood,
                        fields: ["qr_payload": .string(String(repeating: "xkfcy", count: 20))])
        XCTAssertNil(blob.brand)

        // 兜底命中的品牌会写进锁屏载荷的 asset，byAsset 能原样还原。
        XCTAssertEqual(PassActivityAttributes.ContentState(mixue).brand, "brand_mixue")
        XCTAssertEqual(PassBrand.byAsset("brand_mixue")?.asset, "brand_mixue")
        XCTAssertNil(PassBrand.byAsset(nil))
        XCTAssertNil(PassBrand.byAsset(""))
    }

    // 品牌图是散装 jpg 拷进 bundle 根目录，遍历整个品牌库实证每张都取得到（app 与 widget 各自 bundle 根都有同一批文件）。
    func testBrandImagesActuallyLoadFromBundle() throws {
        XCTAssertGreaterThanOrEqual(PassBrand.catalogue.count, 100)
        for brand in PassBrand.catalogue {
            XCTAssertNotNil(Bundle.main.url(forResource: brand.asset, withExtension: "jpg"),
                            "\(brand.asset).jpg 未打进 bundle 根目录")
            XCTAssertNotNil(brand.image, "\(brand.asset) 取不到图")
        }
    }

    // MARK: - Card Wall

    /// 空状态墙（B）铺满整个品牌库：取不到图的品牌跳过，其余全部进墙，
    /// 以后往 catalogue 加品牌墙自动就有。
    func testWallBrandSamplesUseRealIcons() {
        let samples = WallCard.brandSamples()
        XCTAssertEqual(samples.count, PassBrand.catalogue.count)
        XCTAssertGreaterThanOrEqual(samples.count, 100)
        XCTAssertTrue(samples.allSatisfy { $0.icon != nil })
        XCTAssertTrue(samples.allSatisfy { !$0.code.isEmpty })
    }

    // MARK: - Persistence

    func testPassCodableRoundTrip() throws {
        let original = try makePass("flight", #"{"flight_no":"MU5137","depart_at":"2099-06-01T09:00:00"}"#)

        let data = try Pass.storeEncoder().encode(original)
        let restored = try Pass.storeDecoder().decode(Pass.self, from: data)

        XCTAssertEqual(restored, original)
        XCTAssertEqual(restored.fields.text("flight_no"), "MU5137")
    }

    /// The store's encoder writes ISO-8601 dates. If its decoder ever drifts back
    /// to the default strategy the file becomes unreadable on the next launch and
    /// load() discards it as corrupt, so pin both ends together here.
    func testStoredFileDecodesWithTheStoresOwnDecoder() throws {
        let passes = [
            try makePass("train", #"{"train_no":"G1"}"#),
            try makePass("pickup_food", #"{"code":"A100"}"#),
        ]
        let data = try Pass.storeEncoder().encode(passes)
        XCTAssertTrue(String(decoding: data, as: UTF8.self).contains("createdAt"))

        let restored = try Pass.storeDecoder().decode([Pass].self, from: data)
        XCTAssertEqual(restored, passes)
        XCTAssertEqual(restored.map(\.type), [.train, .pickupFood])
    }

    func testCompletedAtSurvivesARoundTrip() throws {
        var pass = try makePass("voucher", #"{"code":"V1"}"#)
        pass.markCompleted(at: Self.storedDate)
        let data = try Pass.storeEncoder().encode(pass)
        let restored = try Pass.storeDecoder().decode(Pass.self, from: data)
        XCTAssertEqual(restored.completedAt, Self.storedDate)
        XCTAssertTrue(restored.isCompleted)
        XCTAssertFalse(restored.isPinned)
    }

    func testPassDecodesFromStoredFieldsWithNumbers() throws {
        let pass = try makePass("subscription", #"{"service":"X","price":21.5}"#)
        XCTAssertEqual(pass.fields.number("price"), 21.5)
        XCTAssertEqual(pass.fields.text("price"), "21.50")
    }

    func testMarkCompletedClearsPinAndReopenRestores() {
        var pass = Pass(type: .voucher, fields: [:], isPinned: true)
        XCTAssertFalse(pass.isCompleted)

        pass.markCompleted()
        XCTAssertTrue(pass.isCompleted)
        XCTAssertFalse(pass.isPinned, "a finished pass must come off the Lock Screen")

        pass.reopen()
        XCTAssertFalse(pass.isCompleted)
        XCTAssertNil(pass.completedAt)
    }

    func testCompletionVerbIsPerType() {
        XCTAssertEqual(PassType.pickupFood.completionVerb, "已取餐")
        XCTAssertEqual(PassType.flight.completionVerb, "已落地")
        XCTAssertEqual(PassType.unknown.completionVerb, "已完成")
        XCTAssertNotEqual(PassType.train.completionVerb, PassType.movie.completionVerb)
    }

    // MARK: - Image preparation

    func testPreparerDownscalesOversizedScreenshot() throws {
        let oversized = renderImage(width: 3000, height: 2000)
        let prepared = ImagePreparer.prepare(oversized)

        XCTAssertTrue(prepared.wasDownscaled)
        XCTAssertEqual(prepared.mime, "image/jpeg")
        XCTAssertLessThan(prepared.sentBytes, prepared.originalBytes)

        let decoded = try XCTUnwrap(UIImage(data: prepared.data))
        let longest = max(decoded.size.width, decoded.size.height)
        XCTAssertLessThanOrEqual(longest, ImagePreparer.maxDimension + 1)
    }

    func testPreparerKeepsSmallImageAtOriginalSize() throws {
        let small = renderImage(width: 400, height: 800)
        let prepared = ImagePreparer.prepare(small)

        XCTAssertFalse(prepared.wasDownscaled)
        let decoded = try XCTUnwrap(UIImage(data: prepared.data))
        XCTAssertEqual(Int(decoded.size.width), 400)
        XCTAssertEqual(Int(decoded.size.height), 800)
    }

    func testPreparerToleratesNonImageData() {
        let prepared = ImagePreparer.prepare(Data("not an image".utf8))
        XCTAssertFalse(prepared.wasDownscaled)
        XCTAssertFalse(prepared.data.isEmpty)
    }

    // MARK: - Helpers

    private func decode(_ json: String) throws -> RecognitionResult {
        try JSONDecoder().decode(RecognitionResult.self, from: Data(json.utf8))
    }

    /// Whole-second on purpose: the `.iso8601` strategy truncates sub-second
    /// precision, so a `Date()` default would make every round-trip comparison
    /// fail for a reason that has nothing to do with the code under test.
    private static let storedDate = Date(timeIntervalSince1970: 1_800_000_000)

    /// A whole result envelope with only `tokens` varying, so token accounting
    /// is tested against the shape the backend really sends.
    private func minimalResult(tokens: String) -> String {
        return """
        {
          "type": "train",
          "type_label": "火车票",
          "fields": {},
          "errors": [],
          "warnings": [],
          "fallback_used": false,
          "image_sha256": "a",
          "model_calls": 1,
          "tokens": \(tokens),
          "elapsed_ms": 1,
          "cache_hit": false,
          "ok": true
        }
        """
    }

    private func makePass(_ type: String, _ fieldsJSON: String) throws -> Pass {
        let json = """
        {
          "type": "\(type)",
          "type_label": "x",
          "fields": \(fieldsJSON),
          "errors": [],
          "warnings": [],
          "fallback_used": false,
          "image_sha256": "test",
          "model_calls": 1,
          "tokens": {},
          "elapsed_ms": 1,
          "cache_hit": false,
          "ok": true
        }
        """
        let result = try decode(json)
        return Pass(type: result.type,
                    fields: result.fields,
                    createdAt: Self.storedDate,
                    imageSHA256: result.imageSha256)
    }

    // MARK: - Reminders and store compatibility

    /// passes.json files written before the reminder feature exist have no
    /// `reminderEnabled` key. If decoding those fails, PassStore treats the
    /// file as corrupt and throws every saved pass away — an update must never
    /// cost the user their card history.
    func testPassDecodesFromStoreWrittenBeforeReminders() throws {
        let json = """
        {
          "id": "0B4C2A1E-0000-0000-0000-000000000001",
          "type": "train",
          "fields": {"train_no": "G102"},
          "createdAt": "2026-11-27T08:38:00Z",
          "completedAt": null,
          "imageSHA256": "abc",
          "isPinned": false
        }
        """
        let pass = try Pass.storeDecoder().decode(Pass.self, from: Data(json.utf8))
        XCTAssertNil(pass.reminderEnabled)
        XCTAssertFalse(pass.hasReminder)
    }

    func testReminderFireDateLeadsByThirtyMinutes() {
        let now = Date(timeIntervalSince1970: 1_800_000_000)
        let event = now.addingTimeInterval(2 * 3600)
        XCTAssertEqual(PassReminders.fireDate(eventDate: event, now: now),
                       event.addingTimeInterval(-30 * 60))
    }

    func testReminderFireDateFallsBackToJustBeforeNearEvents() {
        let now = Date(timeIntervalSince1970: 1_800_000_000)
        let event = now.addingTimeInterval(10 * 60)
        XCTAssertEqual(PassReminders.fireDate(eventDate: event, now: now),
                       event.addingTimeInterval(-5))
    }

    func testReminderFireDateRejectsPastEvents() {
        let now = Date(timeIntervalSince1970: 1_800_000_000)
        XCTAssertNil(PassReminders.fireDate(eventDate: now.addingTimeInterval(-60), now: now))
        XCTAssertNil(PassReminders.fireDate(eventDate: now.addingTimeInterval(2), now: now))
    }

    // MARK: - Review calendar and system-calendar export

    private func utcGregorian(firstWeekday: Int) -> Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "UTC")!
        calendar.firstWeekday = firstWeekday
        return calendar
    }

    func testMonthGridPadsToFullWeeks() {
        // 1970-01-01 is a Thursday: Sunday-start needs four leading blanks and
        // 4+31 fills five weeks exactly, so no trailing pad.
        let calendar = utcGregorian(firstWeekday: 1)
        let grid = PassHistoryModel.monthGrid(month: Date(timeIntervalSince1970: 0),
                                              calendar: calendar)

        XCTAssertEqual(grid.count, 35)
        for index in 0..<4 { XCTAssertNil(grid[index]) }
        let days = grid.compactMap { $0 }
        XCTAssertEqual(days.count, 31)
        XCTAssertEqual(calendar.component(.day, from: days[0]), 1)
        XCTAssertEqual(calendar.component(.day, from: days[30]), 31)
    }

    func testMonthGridShiftsForMondayFirstWeekday() {
        // zh_CN calendars usually start on Monday: the same Thursday now needs
        // three leading blanks.
        let calendar = utcGregorian(firstWeekday: 2)
        let grid = PassHistoryModel.monthGrid(month: Date(timeIntervalSince1970: 0),
                                              calendar: calendar)

        XCTAssertEqual(grid.count, 35)
        XCTAssertNil(grid[2])
        XCTAssertEqual(calendar.component(.day, from: grid[3]!), 1)
    }

    func testCompletedByDayGroupsByStartOfDayAndSkipsActivePasses() {
        let calendar = utcGregorian(firstWeekday: 1)
        var jan2 = Pass(type: .train)
        jan2.markCompleted(at: Date(timeIntervalSince1970: 86_400 + 43_200)) // Jan 2, 12:00
        var jan3 = Pass(type: .movie)
        jan3.markCompleted(at: Date(timeIntervalSince1970: 172_800 + 3_600)) // Jan 3, 01:00
        let active = Pass(type: .ride)

        let grouped = PassHistoryModel.completedByDay([jan2, jan3, active], calendar: calendar)

        XCTAssertEqual(grouped.count, 2)
        XCTAssertEqual(grouped[Date(timeIntervalSince1970: 86_400)]?.map(\.type), [.train])
        XCTAssertEqual(grouped[Date(timeIntervalSince1970: 172_800)]?.map(\.type), [.movie])
    }

    func testEventDraftForTrainSpansDepartToArrive() throws {
        let pass = try makePass("train", """
        {"train_no":"G102","depart_at":"2099-11-28T14:30:00","arrive_at":"2099-11-28T19:28:00",
         "from_station":"上海虹桥","to_station":"北京南","seat":"09F"}
        """)
        let draft = try XCTUnwrap(PassEventExport.draft(for: pass, now: Self.storedDate))

        XCTAssertEqual(draft.title, "G102 上海虹桥 → 北京南")
        XCTAssertEqual(draft.start, PassDateParser.parse("2099-11-28T14:30:00"))
        XCTAssertEqual(draft.end, PassDateParser.parse("2099-11-28T19:28:00"))
        XCTAssertEqual(draft.location, "上海虹桥")
        XCTAssertTrue(draft.notes?.contains("座位：09F") == true, draft.notes ?? "")
    }

    func testFlightEventStartsAtBoardingAndEndsAtDeparture() throws {
        let pass = try makePass("flight", """
        {"flight_no":"MU5137","boarding_time":"2099-06-01T08:20:00","depart_at":"2099-06-01T09:00:00",
         "from_airport":"上海浦东","to_airport":"北京首都"}
        """)
        let draft = try XCTUnwrap(PassEventExport.draft(for: pass, now: Self.storedDate))

        XCTAssertEqual(draft.start, PassDateParser.parse("2099-06-01T08:20:00"))
        XCTAssertEqual(draft.end, PassDateParser.parse("2099-06-01T09:00:00"))
        XCTAssertEqual(draft.location, "上海浦东")
    }

    func testEventEndFallsBackToDurationThenTwoHours() throws {
        let withDuration = try makePass("movie", """
        {"title":"流浪地球3","cinema":"万达影城","start_at":"2099-02-10T19:30:00","duration_min":90}
        """)
        let movieDraft = try XCTUnwrap(PassEventExport.draft(for: withDuration, now: Self.storedDate))
        XCTAssertEqual(movieDraft.end.timeIntervalSince(movieDraft.start), 90 * 60)
        XCTAssertEqual(movieDraft.title, "流浪地球3（万达影城）")

        let bare = try makePass("ride", #"{"ride_at":"2099-02-10T19:30:00","destination":"人民广场"}"#)
        let rideDraft = try XCTUnwrap(PassEventExport.draft(for: bare, now: Self.storedDate))
        XCTAssertEqual(rideDraft.end.timeIntervalSince(rideDraft.start), 2 * 3600)
        XCTAssertEqual(rideDraft.location, "人民广场")
    }

    func testEventDraftRejectsCompletedPastAndUntimedPasses() throws {
        var completed = try makePass("train", #"{"train_no":"G1","depart_at":"2099-01-01T08:00:00"}"#)
        completed.markCompleted(at: Self.storedDate)
        XCTAssertNil(PassEventExport.draft(for: completed, now: Self.storedDate))

        let past = try makePass("train", #"{"train_no":"G1","depart_at":"2001-01-01T08:00:00"}"#)
        XCTAssertNil(PassEventExport.draft(for: past, now: Self.storedDate))

        let untimed = try makePass("voucher", #"{"code":"SAVE30","expires_at":"2099-01-01T00:00:00"}"#)
        XCTAssertNil(PassEventExport.draft(for: untimed, now: Self.storedDate))
    }

    // MARK: - Search and scheduling

    func testSearchMatchesPresentationFieldsAndTypeLabel() throws {
        let train = try makePass("train", #"{"train_no":"G102","from_station":"上海虹桥","to_station":"北京南"}"#)
        let coffee = try makePass("pickup_food", #"{"code":"A2048","store":"喜茶"}"#)

        XCTAssertTrue(PassSearch.matches(train, needle: "g102"))
        XCTAssertTrue(PassSearch.matches(train, needle: "北京南"))
        XCTAssertTrue(PassSearch.matches(train, needle: "火车票"))
        XCTAssertTrue(PassSearch.matches(coffee, needle: "喜茶"))
        XCTAssertFalse(PassSearch.matches(coffee, needle: "g102"))
    }

    func testSearchFilterTrimsAndHandlesEmptyQuery() throws {
        let train = try makePass("train", #"{"train_no":"G102"}"#)
        let coffee = try makePass("pickup_food", #"{"store":"喜茶"}"#)

        XCTAssertEqual(PassSearch.filter([train, coffee], query: "").count, 2)
        XCTAssertEqual(PassSearch.filter([train, coffee], query: "   ").count, 2)
        XCTAssertEqual(PassSearch.filter([train, coffee], query: " G102 ").map(\.type), [.train])
        XCTAssertEqual(PassSearch.filter([train, coffee], query: "不存在").count, 0)
    }

    func testScheduledByDayPinsActiveFuturePassesToEventDay() throws {
        let calendar = utcGregorian(firstWeekday: 1)
        let future = try makePass("train", #"{"train_no":"G102","depart_at":"2099-11-28T14:30:00"}"#)
        let past = try makePass("movie", #"{"title":"X","start_at":"2001-01-01T10:00:00"}"#)
        let undated = try makePass("voucher", #"{"code":"V1"}"#)
        var completed = try makePass("flight", #"{"flight_no":"MU1","depart_at":"2099-01-01T10:00:00"}"#)
        completed.markCompleted(at: Self.storedDate)

        let grouped = PassHistoryModel.scheduledByDay([future, past, undated, completed],
                                                      now: Self.storedDate,
                                                      calendar: calendar)

        XCTAssertEqual(grouped.count, 1)
        // Derived from the same parser+calendar so the assertion holds in any
        // machine timezone.
        let expectedDay = calendar.startOfDay(
            for: try XCTUnwrap(PassDateParser.parse("2099-11-28T14:30:00")))
        let day = try XCTUnwrap(grouped.keys.first)
        XCTAssertEqual(day, expectedDay)
        XCTAssertEqual(calendar.component(.hour, from: day), 0)
        XCTAssertEqual(grouped[day]?.map(\.type), [.train])
    }

    func testParsesSpaceSeparatedDateTime() {
        // Hand-edited fields and some screenshots use a space instead of "T".
        let parsed = PassDateParser.parse("2026-12-05 14:30")
        XCTAssertNotNil(parsed)
        let calendar = Calendar.current
        XCTAssertEqual(calendar.component(.hour, from: parsed!), 14)
        XCTAssertEqual(calendar.component(.minute, from: parsed!), 30)
        XCTAssertNotNil(PassDateParser.parse("2026-12-05 14:30:00"))
    }

    // MARK: - Calendar/Reminders import

    func testImportedEventBecomesAnEventPass() {
        let start = Date(timeIntervalSince1970: 2_000_000_000) // 2033, future
        let event = ImportedEvent(title: "洗牙复诊",
                                  start: start,
                                  end: start.addingTimeInterval(3600),
                                  location: "朝阳医院",
                                  source: "工作")
        let pass = PassImport.pass(from: event)

        XCTAssertEqual(pass.type, .event)
        XCTAssertEqual(pass.presentation.title, "洗牙复诊")
        XCTAssertEqual(pass.fields.text("location"), "朝阳医院")
        XCTAssertEqual(pass.fields.text("notes"), "来自工作")
        XCTAssertNotNil(pass.fields.text("end_at"))
        // The stored start_at must round-trip through the same parser the
        // presentation reads, or the countdown silently disappears.
        XCTAssertEqual(pass.fields.date("start_at"), PassDateParser.parse(PassImport.iso(start)))
        XCTAssertEqual(pass.presentation.countdownEnd, PassDateParser.parse(PassImport.iso(start)))
        XCTAssertEqual(pass.presentation.countdownLabel, "开始")
    }

    func testImportDedupeSkipsExistingAndInBatchDuplicates() {
        let start = Date(timeIntervalSince1970: 2_000_000_000)
        let event = ImportedEvent(title: "洗牙复诊", start: start, end: nil, location: nil, source: nil)
        let existing = PassImport.pass(from: event)
        let other = ImportedEvent(title: "例会", start: start.addingTimeInterval(86_400),
                                  end: nil, location: nil, source: nil)

        let fresh = PassImport.dedupe([event, event, other], against: [existing])
        XCTAssertEqual(fresh, [other])
    }

    func testEventPassCodableRoundTrip() throws {
        var pass = PassImport.pass(from: ImportedEvent(
            title: "例会", start: Date(timeIntervalSince1970: 2_000_000_000),
            end: nil, location: nil, source: "提醒事项"))
        // Whole-second createdAt on purpose: the `.iso8601` store encoder
        // truncates sub-second precision, so a `Date()` default would make
        // the whole-Pass comparison fail for a reason unrelated to import.
        pass.createdAt = Date(timeIntervalSince1970: 2_000_000_000)
        let data = try Pass.storeEncoder().encode(pass)
        let restored = try Pass.storeDecoder().decode(Pass.self, from: data)
        XCTAssertEqual(restored, pass)
        XCTAssertEqual(restored.type, .event)
    }

    // MARK: - Time buckets, durations, route state

    func testBucketsSplitActivePassesByEventDay() throws {
        let now = Date(timeIntervalSince1970: 1_800_000_000)
        let today = try makePass("train", """
        {"train_no":"G1","depart_at":"\(PassImport.iso(now))"}
        """)
        let later = try makePass("train", #"{"train_no":"G2","depart_at":"2099-01-01T08:00:00"}"#)
        let anytime = try makePass("voucher", #"{"code":"V1"}"#)
        var completed = try makePass("movie", #"{"title":"X","start_at":"2099-01-01T08:00:00"}"#)
        completed.markCompleted(at: now)

        XCTAssertEqual(PassBuckets.bucket(for: today, now: now), .today)
        XCTAssertEqual(PassBuckets.bucket(for: later, now: now), .later)
        XCTAssertEqual(PassBuckets.bucket(for: anytime, now: now), .anytime)
        XCTAssertNil(PassBuckets.bucket(for: completed, now: now))
    }

    /// The whole 已过期 bucket rests on this asymmetry: presentation.countdownEnd
    /// runs every date through futureDate(), which nils out a past date so live
    /// countdowns never run backwards — so it cannot signal "already over".
    /// anchorDate mirrors the same per-type field but keeps the past value.
    func testAnchorDateSurvivesPastWhereCountdownEndDoesNot() throws {
        let past = try makePass("train", #"{"train_no":"G1","depart_at":"2020-01-01T08:00:00"}"#)
        XCTAssertNil(past.presentation.countdownEnd, "过去的时间应被 futureDate 清成 nil")
        XCTAssertNotNil(past.anchorDate, "anchorDate 必须保留过去的时间，否则无法判定已过期")

        // voucher 的锚点是 expires_at，不是 start_at——必须和 countdown 字段一致。
        let voucher = try makePass("voucher", #"{"code":"V","expires_at":"2020-06-01T00:00:00"}"#)
        XCTAssertNotNil(voucher.anchorDate)

        // A future date is kept by both paths.
        let future = try makePass("train", #"{"train_no":"G2","depart_at":"2099-01-01T08:00:00"}"#)
        XCTAssertNotNil(future.anchorDate)
        XCTAssertNotNil(future.presentation.countdownEnd)
    }

    func testBucketsFlagPastEventsAsExpired() throws {
        let now = Date(timeIntervalSince1970: 1_800_000_000) // 2027-01-15T05:20:00Z
        // Five days clear the same-day boundary in every timezone, so these
        // assertions hold no matter which tz the CI runner uses.
        let departed = try makePass("train", #"{"train_no":"G9","depart_at":"2027-01-10T08:00:00"}"#)
        XCTAssertEqual(PassBuckets.bucket(for: departed, now: now), .expired)

        let lapsed = try makePass("voucher", #"{"code":"V2","expires_at":"2027-01-01T00:00:00"}"#)
        XCTAssertEqual(PassBuckets.bucket(for: lapsed, now: now), .expired)

        // A voucher with no date has no anchor — it stays 随时, not 已过期.
        let undated = try makePass("voucher", #"{"code":"V1"}"#)
        XCTAssertEqual(PassBuckets.bucket(for: undated, now: now), .anytime)
    }

    func testDurationTextFormatsHoursAndMinutes() {
        XCTAssertEqual(PassDuration.text(minutes: 268), "4小时28分")
        XCTAssertEqual(PassDuration.text(minutes: 45), "45分")
        XCTAssertEqual(PassDuration.text(minutes: 120), "2小时")
        XCTAssertNil(PassDuration.text(minutes: 0))
    }

    func testContentStateCarriesRouteForTrain() throws {
        let pass = try makePass("train", """
        {"train_no":"G102","depart_at":"2099-11-28T14:30:00","arrive_at":"2099-11-28T19:28:00",
         "from_station":"上海虹桥","to_station":"北京南"}
        """)
        let state = PassActivityAttributes.ContentState(pass)

        XCTAssertTrue(state.isRoute)
        XCTAssertEqual(state.origin, "上海虹桥")
        XCTAssertEqual(state.destination, "北京南")
        XCTAssertEqual(state.originTime, "14:30")
        XCTAssertEqual(state.destinationTime, "19:28")
        XCTAssertEqual(state.durationText, "4小时58分")
    }

    func testContentStateHasNoRouteForPickup() throws {
        let pass = try makePass("pickup_food", #"{"code":"A1","store":"X"}"#)
        XCTAssertFalse(PassActivityAttributes.ContentState(pass).isRoute)
    }

    /// High-entropy blocks, not flat colour: a flat PNG can compress below the
    /// re-encoded JPEG and make the byte assertion meaningless. Same format and
    /// quality in and out means fewer pixels has to mean fewer bytes.
    private func renderImage(width: CGFloat, height: CGFloat) -> Data {
        let size = CGSize(width: width, height: height)
        let format = UIGraphicsImageRendererFormat.default()
        format.scale = 1
        format.opaque = true
        let block: CGFloat = 40
        let image = UIGraphicsImageRenderer(size: size, format: format).image { context in
            var rowIndex = 0
            var y: CGFloat = 0
            while y < height {
                var columnIndex = 0
                var x: CGFloat = 0
                while x < width {
                    let hue = CGFloat((rowIndex * 7 + columnIndex * 13) % 100) / 100
                    UIColor(hue: hue, saturation: 0.8, brightness: 0.9, alpha: 1).setFill()
                    context.fill(CGRect(x: x, y: y, width: block, height: block))
                    x += block
                    columnIndex += 1
                }
                y += block
                rowIndex += 1
            }
        }
        return image.jpegData(compressionQuality: 0.9) ?? Data()
    }
}

// MARK: - Seat map, arrival wake, Lock Screen button plumbing

final class PassSeatMapAndWakeTests: XCTestCase {
    private static let storedDate = Date(timeIntervalSince1970: 1_800_000_000)

    private func train(_ fields: PassFields) -> Pass {
        Pass(type: .train, fields: fields, createdAt: Self.storedDate)
    }

    func testSeatLetterScansFromTheEnd() {
        XCTAssertEqual(PassSeatMap.seatLetter(in: "12A"), "A")
        XCTAssertEqual(PassSeatMap.seatLetter(in: "12F号"), "F")
        XCTAssertEqual(PassSeatMap.seatLetter(in: "05车12d"), "D")
        XCTAssertNil(PassSeatMap.seatLetter(in: "123"))
        // Chinese rail never assigns E; a stray E is not a seat letter.
        XCTAssertNil(PassSeatMap.seatLetter(in: "18E"))
    }

    func testRowLayoutFollowsSeatClass() {
        XCTAssertEqual(PassSeatMap.rowLayout(seatClass: nil).compactMap { $0 }, ["A", "B", "C", "D", "F"])
        XCTAssertEqual(PassSeatMap.rowLayout(seatClass: "二等座").compactMap { $0 }, ["A", "B", "C", "D", "F"])
        XCTAssertEqual(PassSeatMap.rowLayout(seatClass: "一等座").compactMap { $0 }, ["A", "C", "D", "F"])
        XCTAssertEqual(PassSeatMap.rowLayout(seatClass: "商务座").compactMap { $0 }, ["A", "C", "F"])
        // Every layout keeps exactly one aisle slot.
        XCTAssertEqual(PassSeatMap.rowLayout(seatClass: "一等座").filter { $0 == nil }.count, 1)
    }

    func testPositionClassifiesWindowAisleMiddle() {
        let second = PassSeatMap.rowLayout(seatClass: "二等座")
        XCTAssertEqual(PassSeatMap.position(of: "A", in: second), "靠窗")
        XCTAssertEqual(PassSeatMap.position(of: "B", in: second), "中间")
        XCTAssertEqual(PassSeatMap.position(of: "C", in: second), "靠过道")
        XCTAssertEqual(PassSeatMap.position(of: "D", in: second), "靠过道")
        XCTAssertEqual(PassSeatMap.position(of: "F", in: second), "靠窗")
        let first = PassSeatMap.rowLayout(seatClass: "一等座")
        XCTAssertEqual(PassSeatMap.position(of: "C", in: first), "靠过道")
    }

    func testSeatMapInfoIsTrainOnlyAndLetterDriven() throws {
        let full = train(["seat": .string("12A号"), "seat_class": .string("二等座"), "carriage": .string("05")])
        let info = try XCTUnwrap(PassSeatMap.info(for: full))
        XCTAssertEqual(info.letter, "A")
        XCTAssertEqual(info.carriage, "05")
        XCTAssertEqual(info.position, "靠窗")

        XCTAssertNil(PassSeatMap.info(for: train(["seat": .string("无座")])))
        XCTAssertNil(PassSeatMap.info(for: train([:])))
        let movie = Pass(type: .movie, fields: ["seat": .string("5排3座")], createdAt: Self.storedDate)
        XCTAssertNil(PassSeatMap.info(for: movie))
    }

    func testArrivalWakeCoversRailAndAirOnly() throws {
        let wake = try XCTUnwrap(PassReminders.arrival(
            for: train(["arrive_at": .string("2099-11-28T19:28:00"), "to_station": .string("北京南")])))
        XCTAssertEqual(wake.title, "到站叫醒")
        XCTAssertTrue(wake.body.contains("北京南"))
        XCTAssertEqual(wake.date, PassDateParser.parse("2099-11-28T19:28:00"))

        let flight = Pass(type: .flight,
                          fields: ["arrive_at": .string("2099-11-28T19:28:00"), "to_airport": .string("首都T2")],
                          createdAt: Self.storedDate)
        let landing = try XCTUnwrap(PassReminders.arrival(for: flight))
        XCTAssertEqual(landing.title, "落地提醒")
        XCTAssertTrue(landing.body.contains("首都T2"))

        let voucher = Pass(type: .voucher,
                           fields: ["expires_at": .string("2099-11-28T19:28:00")],
                           createdAt: Self.storedDate)
        XCTAssertNil(PassReminders.arrival(for: voucher))
        XCTAssertNil(PassReminders.arrival(for: train([:])))
    }

    func testWakeFireDateLeadsArrivalByTenMinutes() {
        let now = Date(timeIntervalSince1970: 1_900_000_000)
        let far = now.addingTimeInterval(3600)
        XCTAssertEqual(PassReminders.wakeFireDate(arrival: far, now: now), far.addingTimeInterval(-600))

        // Arrival inside the lead time warns right away rather than never.
        let near = now.addingTimeInterval(60)
        XCTAssertEqual(PassReminders.wakeFireDate(arrival: near, now: now), now.addingTimeInterval(5))

        XCTAssertNil(PassReminders.wakeFireDate(arrival: now.addingTimeInterval(-3600), now: now))
        XCTAssertNil(PassReminders.wakeFireDate(arrival: now, now: now))
    }

    func testNavigationLinkEscapesDestination() throws {
        let url = try XCTUnwrap(PassMapsLink.navigationURL(destination: "北京南站"))
        XCTAssertEqual(url.host, "maps.apple.com")
        XCTAssertTrue(url.absoluteString.contains("daddr=%"))
        XCTAssertNil(PassMapsLink.navigationURL(destination: ""))
    }

    func testNavigationFlagIsConsumedOnce() {
        XCTAssertNil(PassLiveActivityFlags.consumeNavigation())
        PassLiveActivityFlags.queueNavigation(destination: "南阳东站")
        XCTAssertEqual(PassLiveActivityFlags.consumeNavigation(), "南阳东站")
        XCTAssertNil(PassLiveActivityFlags.consumeNavigation())
    }

    func testNavigationAppURLsNeedCoordinatesAndAppleUsesName() throws {
        let coord = CLLocationCoordinate2D(latitude: 33.0, longitude: 112.5)
        // Third-party maps build nothing without a resolved coordinate.
        XCTAssertNil(NavigationApp.amap.navigationURL(name: "南阳东站", coordinate: nil))
        XCTAssertNil(NavigationApp.baidu.navigationURL(name: "南阳东站", coordinate: nil))
        XCTAssertNil(NavigationApp.qq.navigationURL(name: "南阳东站", coordinate: nil))

        let amap = try XCTUnwrap(NavigationApp.amap.navigationURL(name: "南阳东站", coordinate: coord))
        XCTAssertEqual(amap.scheme, "iosamap")
        XCTAssertTrue(amap.absoluteString.contains("lat=33"))
        XCTAssertTrue(amap.absoluteString.contains("lon=112.5"))

        // Apple ignores the coordinate and uses the place name directly.
        let apple = try XCTUnwrap(NavigationApp.apple.navigationURL(name: "北京南站", coordinate: nil))
        XCTAssertEqual(apple.host, "maps.apple.com")
    }
}

// MARK: - Custom covers (user-supplied posters and brand images)

final class PassCoverStoreTests: XCTestCase {
    @MainActor
    func testCoverLifecycleAndDeletionCleanup() throws {
        let store = PassStore()
        let pass = Pass(type: .movie, fields: ["title": .string("封面测试")])
        store.insert(pass)
        defer { store.delete(ids: [pass.id]) }

        XCTAssertNil(store.coverURL(for: pass))

        // Non-image bytes still exercise the file plumbing: ImagePreparer
        // falls back to the original data when UIImage(data:) fails.
        store.setCover(Data("not-an-image-but-bytes".utf8), for: pass)
        let url = try XCTUnwrap(store.coverURL(for: pass))
        XCTAssertFalse(try Data(contentsOf: url).isEmpty)

        store.removeCover(id: pass.id)
        XCTAssertNil(store.coverURL(for: pass))

        // Deleting the pass must take its cover file with it.
        store.setCover(Data("x".utf8), for: pass)
        XCTAssertNotNil(store.coverURL(for: pass))
        store.delete(ids: [pass.id])
        XCTAssertFalse(FileManager.default.fileExists(atPath: url.path))
    }
}

// MARK: - Shortcuts plumbing (SMS text rendering + Back-Tap auto-pin flag)

final class PassIntentsTests: XCTestCase {
    func testTextSnapshotRendersAValidJPEG() {
        let data = TextSnapshot.imageData(for: "【菜鸟驿站】取件码 3-2-1024")
        XCTAssertGreaterThan(data.count, 2)
        // JPEG magic bytes: the backend /recognize only ever sees images.
        XCTAssertEqual(data[0], 0xFF)
        XCTAssertEqual(data[1], 0xD8)
    }

    @MainActor
    func testAutoPinFlagRoundTripsOnce() {
        PendingAppAction.requestAdd(autoPin: true)
        XCTAssertTrue(PendingAppAction.consumeAdd())
        XCTAssertTrue(PendingAppAction.consumeAutoPin())
        XCTAssertFalse(PendingAppAction.consumeAutoPin())

        PendingAppAction.requestAdd()
        XCTAssertTrue(PendingAppAction.consumeAdd())
        XCTAssertFalse(PendingAppAction.consumeAutoPin())
    }

    @MainActor
    func testTextRecognitionQueueRoundTripsOnce() {
        PendingAppAction.requestTextRecognition("取件码 8-8-1234")
        XCTAssertEqual(PendingAppAction.consumeText(), "取件码 8-8-1234")
        XCTAssertNil(PendingAppAction.consumeText())
    }

    @MainActor
    func testShortcutSummaryLinesMatchPresentation() {
        let pass = Pass(type: .train, fields: ["train_no": .string("G1234"),
                                               "from_station": .string("北京南"),
                                               "to_station": .string("上海虹桥")])
        let parts = PassShortcutSummary.lines(for: pass)
        XCTAssertEqual(parts.title, pass.presentation.title)
        XCTAssertEqual(parts.code, pass.presentation.primary)
        XCTAssertTrue(parts.summary.contains(parts.title))
    }

    @MainActor
    func testDailyPinDueLifecycle() {
        // Drive UserDefaults directly: the property setters reschedule a real
        // notification, which has no business firing from a test run.
        let defaults = UserDefaults.standard
        let saved = ["dailyPinEnabled", "dailyPinTime", "lastDailyPinDay"]
            .map { ($0, defaults.object(forKey: $0)) }
        defer {
            for (key, value) in saved {
                if let value { defaults.set(value, forKey: key) }
                else { defaults.removeObject(forKey: key) }
            }
        }

        let calendar = Calendar.current
        let now = Date()
        let noon = calendar.date(bySettingHour: 12, minute: 0, second: 0, of: now)!
        let early = calendar.date(bySettingHour: 5, minute: 0, second: 0, of: now)!
        defaults.set(calendar.date(bySettingHour: 7, minute: 30, second: 0, of: now)!,
                     forKey: "dailyPinTime")
        defaults.removeObject(forKey: "lastDailyPinDay")

        defaults.set(false, forKey: "dailyPinEnabled")
        XCTAssertFalse(AutoCollect.dailyPinDue(now: noon, calendar: calendar))

        defaults.set(true, forKey: "dailyPinEnabled")
        XCTAssertTrue(AutoCollect.dailyPinDue(now: noon, calendar: calendar))
        XCTAssertFalse(AutoCollect.dailyPinDue(now: early, calendar: calendar))

        AutoCollect.markDailyPinDone(now: noon)
        XCTAssertFalse(AutoCollect.dailyPinDue(now: noon, calendar: calendar))
    }
}
