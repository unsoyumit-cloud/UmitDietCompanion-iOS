import Testing
import UIKit
@testable import UmitDietCompanion

@Suite(.serialized)
struct MealUploadImageTests {
    @Test func fourKLandscapeIsReducedTo1280Pixels() throws {
        let source = makeImage(width: 3840, height: 2160)
        let data = try #require(MealUploadImage.jpegData(for: source))
        let decoded = try #require(UIImage(data: data)?.cgImage)
        #expect(decoded.width == 1280)
        #expect(decoded.height == 720)
        #expect(source.cgImage?.width == 3840)
    }

    @Test func retinaScaleDoesNotEnlargeTheUpload() throws {
        let pixels = try #require(makeImage(width: 2160, height: 3840).cgImage)
        let source = UIImage(cgImage: pixels, scale: 3, orientation: .up)
        let data = try #require(MealUploadImage.jpegData(for: source))
        let decoded = try #require(UIImage(data: data)?.cgImage)
        #expect(decoded.width == 720)
        #expect(decoded.height == 1280)
    }

    @Test func smallerImagesAreNotUpscaled() throws {
        let source = makeImage(width: 640, height: 480)
        let data = try #require(MealUploadImage.jpegData(for: source))
        let decoded = try #require(UIImage(data: data)?.cgImage)
        #expect(decoded.width == 640)
        #expect(decoded.height == 480)
        #expect(Array(data.prefix(2)) == [0xff, 0xd8])
    }

    @Test func emptyImageFailsWithoutStartingAnUpload() {
        #expect(MealUploadImage.jpegData(for: UIImage()) == nil)
    }

    private func makeImage(width: CGFloat, height: CGFloat) -> UIImage {
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        return UIGraphicsImageRenderer(size: CGSize(width: width, height: height), format: format).image {
            UIColor.orange.setFill()
            $0.fill(CGRect(x: 0, y: 0, width: width, height: height))
        }
    }
}
