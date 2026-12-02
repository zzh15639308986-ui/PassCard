import UIKit

/// Renders plain text (an SMS body handed over by a Shortcuts automation)
/// into a clean black-on-white image so it can ride the exact same
/// screenshot-recognition pipeline as a real capture — no backend change.
enum TextSnapshot {
    static func imageData(for text: String) -> Data {
        let width: CGFloat = 760
        let margin: CGFloat = 44
        let font = UIFont.systemFont(ofSize: 36)
        let attributes: [NSAttributedString.Key: Any] = [
            .font: font,
            .foregroundColor: UIColor.black,
        ]
        let textRect = CGRect(x: margin, y: margin,
                              width: width - margin * 2,
                              height: CGFloat.greatestFiniteMagnitude)
        let bounds = (text as NSString).boundingRect(
            with: CGSize(width: textRect.width, height: .greatestFiniteMagnitude),
            options: [.usesLineFragmentOrigin, .usesFontLeading],
            attributes: attributes, context: nil)
        let height = ceil(bounds.height) + margin * 2

        let format = UIGraphicsImageRendererFormat.default()
        format.scale = 1
        format.opaque = true
        let image = UIGraphicsImageRenderer(size: CGSize(width: width, height: height),
                                            format: format).image { context in
            UIColor.white.setFill()
            context.fill(CGRect(x: 0, y: 0, width: width, height: height))
            (text as NSString).draw(with: textRect,
                                    options: [.usesLineFragmentOrigin, .usesFontLeading],
                                    attributes: attributes,
                                    context: nil)
        }
        return image.jpegData(compressionQuality: 0.9) ?? Data()
    }
}
