import XCTest
@testable import PassCard

/// Probe for the date-parse memo cache (P0) and the brand-image memo cache (P1).
/// Correctness tests gate the build; the timing test prints real ms and asserts
/// the cached path is strictly faster, so "all green" is itself the measurement.
final class PassMemoCacheTests: XCTestCase {

    // A faithful replica of the pre-cache chain, so cached vs uncached can be
    // compared on the same inputs without exposing PassDateParser internals.
    private static let withZone: ISO8601DateFormatter = {
        let f = ISO8601DateFormatter(); f.formatOptions = [.withInternetDateTime]; return f
    }()
    private static let withZoneFractional: ISO8601DateFormatter = {
        let f = ISO8601DateFormatter(); f.formatOptions = [.withInternetDateTime, .withFractionalSeconds]; return f
    }()
    private static func local(_ fmt: String) -> DateFormatter {
        let f = DateFormatter(); f.locale = Locale(identifier: "en_US_POSIX")
        f.timeZone = TimeZone.current; f.dateFormat = fmt; return f
    }
    private static let naiveSeconds = local("yyyy-MM-dd'T'HH:mm:ss")
    private static let naiveMinutes = local("yyyy-MM-dd'T'HH:mm")
    private static let naiveDate = local("yyyy-MM-dd")
    private static let spaceSeconds = local("yyyy-MM-dd HH:mm:ss")
    private static let spaceMinutes = local("yyyy-MM-dd HH:mm")

    private func uncached(_ text: String) -> Date? {
        let t = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !t.isEmpty else { return nil }
        return Self.withZone.date(from: t)
            ?? Self.withZoneFractional.date(from: t)
            ?? Self.naiveSeconds.date(from: t)
            ?? Self.naiveMinutes.date(from: t)
            ?? Self.spaceSeconds.date(from: t)
            ?? Self.spaceMinutes.date(from: t)
            ?? Self.naiveDate.date(from: t)
    }

    private let corpus = [
        "2026-11-28T14:30:00", "2026-11-28T14:30:00+08:00", "2026-11-28T14:30:00Z",
        "2026-11-28T14:30:00.123456+08:00", "2026-11-28T14:30", "2026-11-28",
        "2026-12-05 14:30", "2026-12-05 14:30:00", "待定", "", "   ", "2026年11月28日 14:30",
    ]

    // MARK: - Correctness (gates the build)

    func testCachedParseMatchesUncachedForEveryShape() {
        for s in corpus {
            XCTAssertEqual(PassDateParser.parse(s), uncached(s), "缓存结果与重解析不一致: 「\(s)」")
            // Second call hits the cache and must be byte-identical.
            XCTAssertEqual(PassDateParser.parse(s), PassDateParser.parse(s))
        }
    }

    func testCachedNilResultsAreStable() {
        // Unparseable strings must keep returning nil (cached as a nil box), not
        // accidentally become a date on a later access.
        for _ in 0..<3 {
            XCTAssertNil(PassDateParser.parse("待定"))
            XCTAssertNil(PassDateParser.parse(""))
            XCTAssertNil(PassDateParser.parse("2026年11月28日 14:30"))
        }
    }

    func testBrandImageCacheReturnsIdenticalInstance() {
        guard let brand = PassBrand.catalogue.first else { return XCTFail("catalogue 为空") }
        let first = brand.image
        XCTAssertNotNil(first, "\(brand.asset) 取不到图")
        XCTAssertTrue(first === brand.image, "二次访问应命中缓存返回同一个 UIImage 实例")
    }

    // MARK: - Timing (prints real ms; asserts cached is strictly faster)

    func testCachedParseIsFasterThanReparsingEveryTime() {
        // Workload mirrors the view layer: a few dozen distinct date strings
        // re-parsed thousands of times across repeated presentation derivations.
        let iterations = 60_000
        let strings = (0..<iterations).map { corpus[$0 % corpus.count] }

        func best(_ body: () -> Void) -> Double {
            var best = Double.greatestFiniteMagnitude
            for _ in 0..<3 {           // min-of-3 shrugs off a transient CI stall
                let start = Date()
                body()
                best = min(best, Date().timeIntervalSince(start) * 1000)
            }
            return best
        }

        var sink = 0
        let uncachedMs = best { for s in strings { if uncached(s) != nil { sink += 1 } } }
        let cachedMs = best { for s in strings { if PassDateParser.parse(s) != nil { sink += 1 } } }

        print(String(format: "PERF parse over %d calls: uncached=%.1fms cached=%.1fms speedup=%.1fx (sink=%d)",
                     iterations, uncachedMs, cachedMs, uncachedMs / max(cachedMs, 0.001), sink))
        XCTAssertLessThan(cachedMs, uncachedMs, "memo 缓存应当快于每次重解析")
    }
}
