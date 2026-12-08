import UIKit

/// Produces the same bounded JPEG for recognition and nutrition analysis uploads.
enum MealUploadImage {
    static func jpegData(for image: UIImage) -> Data? {
        let width = image.size.width * image.scale
        let height = image.size.height * image.scale
        guard width.isFinite, height.isFinite, width > 0, height > 0 else { return nil }

        let ratio = min(1, 1280 / max(width, height))
        let size = CGSize(width: max(1, (width * ratio).rounded(.down)),
                          height: max(1, (height * ratio).rounded(.down)))
        let format = UIGraphicsImageRendererFormat()
        // Renderer scale must be explicit: Retina screen scale must not enlarge uploads.
        format.scale = 1
        format.opaque = true
        let resized = UIGraphicsImageRenderer(size: size, format: format).image { context in
            UIColor.white.setFill()
            context.fill(CGRect(origin: .zero, size: size))
            // UIImage.draw applies camera orientation and mirroring to the output pixels.
            image.draw(in: CGRect(origin: .zero, size: size))
        }
        return resized.jpegData(compressionQuality: 0.8)
    }
}
