import UIKit

enum ImageUtils {
    /// Resizes image so its longest side is at most `maxDimension` and compresses as JPEG (0.85),
    /// matching the web app's `shrink()` helper.
    static func prepareMenuJPEG(from image: UIImage, maxDimension: CGFloat = 1600, quality: CGFloat = 0.85) -> Data? {
        let size = image.size
        let longest = max(size.width, size.height)
        let targetSize: CGSize
        if longest > maxDimension && longest > 0 {
            let scale = maxDimension / longest
            targetSize = CGSize(width: round(size.width * scale), height: round(size.height * scale))
        } else {
            targetSize = size
        }

        let format = UIGraphicsImageRendererFormat.default()
        format.scale = 1.0
        let renderer = UIGraphicsImageRenderer(size: targetSize, format: format)
        let rendered = renderer.image { _ in
            image.draw(in: CGRect(origin: .zero, size: targetSize))
        }
        return rendered.jpegData(compressionQuality: quality)
    }

    static func sampleMenuJPEG() -> Data? {
        guard let url = Bundle.main.url(forResource: "sample-menu", withExtension: "jpg"),
              let data = try? Data(contentsOf: url) else {
            return nil
        }
        if let image = UIImage(data: data), let shrunk = prepareMenuJPEG(from: image) {
            return shrunk
        }
        return data
    }
}
