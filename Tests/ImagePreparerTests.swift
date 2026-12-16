import XCTest
import UIKit
@testable import PassCard

/// ImagePreparer is the single normalization point for every image that reaches
/// the recognition model (screenshot, camera, picker, cover). These lock its
/// contract: downscale by long edge, never upscale, always emit JPEG, and pass
/// non-image bytes through untouched. Pure image work — runs on the simulator.
final class ImagePreparerTests: XCTestCase {

    /// Renders a solid-color image at scale 1 and returns PNG bytes, so the input
    /// pixel size is exactly (width × height) with no screen-scale surprise.
    private func pngBytes(width: Int, height: Int) throws -> Data {
        let size = CGSize(width: width, height: height)
        let format = UIGraphicsImageRendererFormat.default()
        format.scale = 1
        format.opaque = true
        let image = UIGraphicsImageRenderer(size: size, format: format).image { ctx in
            UIColor.systemTeal.setFill()
            ctx.fill(CGRect(origin: .zero, size: size))
        }
        return try XCTUnwrap(image.pngData())
    }

    func testDownscalesOversizedImageToMaxLongEdge() throws {
        let input = try pngBytes(width: 3000, height: 2000)
        let prepared = ImagePreparer.prepare(input)

        XCTAssertTrue(prepared.wasDownscaled, "长边 3000 > 1600 必须缩放")
        XCTAssertEqual(prepared.mime, "image/jpeg")
        XCTAssertEqual(prepared.originalBytes, input.count)
        XCTAssertGreaterThan(prepared.sentBytes, 0)

        let out = try XCTUnwrap(UIImage(data: prepared.data), "输出必须是可解码图像")
        let longest = max(out.size.width, out.size.height)
        XCTAssertLessThanOrEqual(longest, ImagePreparer.maxDimension + 1,
                                 "缩放后长边不得超过 maxDimension（容 1px 取整）")
        // 3000×2000 → 1600×1067，保持 3:2 长宽比
        XCTAssertEqual(out.size.width, CGFloat(1600), accuracy: 1)
        XCTAssertEqual(out.size.height, CGFloat(1067), accuracy: 1)
    }

    func testSquareOversizedImageDownscaledToMaxEdge() throws {
        let input = try pngBytes(width: 2000, height: 2000)
        let prepared = ImagePreparer.prepare(input)

        XCTAssertTrue(prepared.wasDownscaled)
        let out = try XCTUnwrap(UIImage(data: prepared.data))
        XCTAssertEqual(out.size.width, ImagePreparer.maxDimension, accuracy: 1)
        XCTAssertEqual(out.size.height, ImagePreparer.maxDimension, accuracy: 1)
    }

    func testDoesNotUpscaleSmallerImage() throws {
        let input = try pngBytes(width: 800, height: 600)
        let prepared = ImagePreparer.prepare(input)

        XCTAssertFalse(prepared.wasDownscaled, "长边 800 < 1600 不该缩放")
        XCTAssertEqual(prepared.mime, "image/jpeg")

        let out = try XCTUnwrap(UIImage(data: prepared.data))
        XCTAssertEqual(out.size.width, CGFloat(800), accuracy: 1, "不得放大")
        XCTAssertEqual(out.size.height, CGFloat(600), accuracy: 1)
    }

    func testAlwaysReEncodesToJpegEvenWithoutDownscale() throws {
        // A small PNG still comes back as JPEG: ImagePreparer is the one place
        // that normalizes format, so the backend always receives image/jpeg.
        let input = try pngBytes(width: 400, height: 400)
        let prepared = ImagePreparer.prepare(input)

        XCTAssertEqual(prepared.mime, "image/jpeg")
        XCTAssertFalse(prepared.wasDownscaled)
        // JPEG magic bytes FF D8 FF prove it is not the original PNG passed through.
        XCTAssertEqual([UInt8](prepared.data.prefix(3)), [0xFF, 0xD8, 0xFF],
                       "输出应是 JPEG，不是原 PNG")
        XCTAssertNotNil(UIImage(data: prepared.data))
    }

    func testNonImageDataPassesThroughUnchanged() {
        let garbage = Data("this is not an image".utf8)
        let prepared = ImagePreparer.prepare(garbage)

        XCTAssertEqual(prepared.data, garbage, "解不出图像时原样透传")
        XCTAssertEqual(prepared.mime, "image/jpeg")
        XCTAssertEqual(prepared.originalBytes, garbage.count)
        XCTAssertEqual(prepared.sentBytes, garbage.count)
        XCTAssertFalse(prepared.wasDownscaled)
    }
}
