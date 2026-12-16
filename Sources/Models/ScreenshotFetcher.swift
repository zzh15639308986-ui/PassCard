import Photos
import Foundation

/// 方案A：双击背面唤起 App 后，自动取「相册里最近一张系统截图」的图像数据，
/// 直接送进识别管线，省掉手动进相册选图那一步。
///
/// iOS 沙盒不允许对别的 App 当前画面截屏，所以图只能来自用户先用电源+音量键截的那张。
/// 取不到（没授权 / 没有截图 / 读取失败）就返回 nil，调用方回退到手动选图。
enum ScreenshotFetcher {

    /// 最近一张截图的原始图像数据；任何取不到的情况返回 nil。
    @MainActor
    static func latestScreenshotData() async -> Data? {
        guard await ensureAccess() else { return nil }

        let options = PHFetchOptions()
        options.sortDescriptors = [NSSortDescriptor(key: "creationDate", ascending: false)]
        options.fetchLimit = 1
        let subtype = Int(PHAssetMediaSubtype.photoScreenshot.rawValue)
        options.predicate = NSPredicate(format: "mediaSubtype & %d == %d", subtype, subtype)

        let assets = PHAsset.fetchAssets(with: .image, options: options)
        guard let asset = assets.firstObject else { return nil }
        return await imageData(of: asset)
    }

    /// 请求相册读权限；已授权/受限视为可用，未决定时弹一次系统授权框。
    private static func ensureAccess() async -> Bool {
        let status = PHPhotoLibrary.authorizationStatus(for: .readWrite)
        switch status {
        case .authorized, .limited:
            return true
        case .notDetermined:
            let granted = await withCheckedContinuation { (c: CheckedContinuation<PHAuthorizationStatus, Never>) in
                PHPhotoLibrary.requestAuthorization(for: .readWrite) { s in c.resume(returning: s) }
            }
            return granted == .authorized || granted == .limited
        default:
            return false
        }
    }

    /// 取相册里的原图数据。规范化（HEIC/PNG → JPEG、按长边缩放）统一交给下游
    /// ImagePreparer 做，这里不再多压一道 JPEG——系统截图本是无损 PNG，提前转
    /// 0.9 有损只会在 OCR 之前白白劣化文字，且与 ImagePreparer 的编码重复。
    private static func imageData(of asset: PHAsset) async -> Data? {
        await withCheckedContinuation { continuation in
            var resumed = false
            let opts = PHImageRequestOptions()
            opts.deliveryMode = .highQualityFormat
            opts.isNetworkAccessAllowed = true
            opts.resizeMode = .none
            PHImageManager.default().requestImageDataAndOrientation(for: asset, options: opts) { data, _, _, _ in
                guard !resumed else { return }
                resumed = true
                guard let data = data, !data.isEmpty else {
                    continuation.resume(returning: nil)
                    return
                }
                continuation.resume(returning: data)
            }
        }
    }
}
