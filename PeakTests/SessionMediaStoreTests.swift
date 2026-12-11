import UIKit
import XCTest

@testable import Peak

final class SessionMediaStoreTests: XCTestCase {
    override func tearDownWithError() throws {
        SessionMediaStore.deleteAllStoredMedia()
    }

    func testCroppedFullFrameReturnsSameImage() {
        let image = Self.solidImage(width: 100, height: 60)
        let result = image.cropped(toNormalized: CGRect(x: 0, y: 0, width: 1, height: 1))
        XCTAssertEqual(result.cgImage?.width, image.cgImage?.width)
        XCTAssertEqual(result.cgImage?.height, image.cgImage?.height)
    }

    func testCroppedHalfRectReturnsHalfPixels() {
        let image = Self.solidImage(width: 100, height: 80)
        let result = image.cropped(toNormalized: CGRect(x: 0, y: 0, width: 0.5, height: 0.5))
        XCTAssertEqual(result.cgImage?.width, 50)
        XCTAssertEqual(result.cgImage?.height, 40)
    }

    func testCroppedDegenerateRectReturnsSelf() {
        let image = Self.solidImage(width: 40, height: 40)
        let result = image.cropped(toNormalized: CGRect(x: 0, y: 0, width: 0, height: 0))
        XCTAssertEqual(result.cgImage?.width, image.cgImage?.width)
    }

    private static func solidImage(width: CGFloat, height: CGFloat) -> UIImage {
        let format = UIGraphicsImageRendererFormat.default()
        format.scale = 1
        return UIGraphicsImageRenderer(size: CGSize(width: width, height: height), format: format).image { context in
            UIColor.systemBlue.setFill()
            context.fill(CGRect(x: 0, y: 0, width: width, height: height))
        }
    }

    /// `processedPhoto(from:)` is the off-main (`@concurrent`) pipeline the session
    /// editor uses for picked photos: one call yields the capped full-size JPEG plus
    /// its grid thumbnail, matching the older sync compress-then-thumbnail pair.
    func testProcessedPhotoCompressesAndGeneratesThumbnail() async throws {
        let image = Self.solidImage(width: 3000, height: 2000)
        let sourceData = try XCTUnwrap(image.jpegData(compressionQuality: 1))

        let processed = await SessionMediaStore.processedPhoto(from: sourceData)

        let photo = try XCTUnwrap(UIImage(data: processed.photoData))
        let photoMaxDimension = max(photo.size.width * photo.scale, photo.size.height * photo.scale)
        XCTAssertLessThanOrEqual(photoMaxDimension, 2048)

        let thumbnailData = try XCTUnwrap(processed.thumbnailData)
        let thumbnail = try XCTUnwrap(UIImage(data: thumbnailData))
        let thumbnailMaxDimension = max(thumbnail.size.width * thumbnail.scale, thumbnail.size.height * thumbnail.scale)
        XCTAssertLessThanOrEqual(thumbnailMaxDimension, 420)

        // Matches what the sync single-purpose helpers would have produced.
        XCTAssertEqual(processed.photoData, SessionMediaStore.compressedPhotoData(from: sourceData))
    }

    func testDownsampledImageCapsTheLongestEdge() throws {
        let image = Self.solidImage(width: 3000, height: 2000)
        let sourceData = try XCTUnwrap(image.jpegData(compressionQuality: 1))

        let downsampled = try XCTUnwrap(SessionMediaStore.downsampledImage(from: sourceData, maxDimension: 256))
        let longest = max(downsampled.size.width * downsampled.scale, downsampled.size.height * downsampled.scale)
        XCTAssertLessThanOrEqual(longest, 256)
        XCTAssertGreaterThan(longest, 0)
    }

    func testProcessedPhotoPassesThroughUndecodableData() async {
        let junk = Data([0xDE, 0xAD, 0xBE, 0xEF])

        let processed = await SessionMediaStore.processedPhoto(from: junk)

        XCTAssertEqual(processed.photoData, junk)
        XCTAssertNil(processed.thumbnailData)
    }

    func testStoreVideoPersistsFileAndThumbnail() throws {
        let fixture = try XCTUnwrap(Bundle(for: Self.self).url(forResource: "single-frame", withExtension: "mov"))
        let expectedVideo = try Data(contentsOf: fixture)
        let sourceURL = FileManager.default.temporaryDirectory
            .appendingPathComponent(UUID().uuidString)
            .appendingPathExtension("mov")
        try FileManager.default.copyItem(at: fixture, to: sourceURL)
        defer { try? FileManager.default.removeItem(at: sourceURL) }

        let expectedThumbnail = Data([0x01, 0x02, 0x03])
        let stored = try SessionMediaStore.storeVideo(from: sourceURL, thumbnailData: expectedThumbnail)
        let storedURL = SessionMediaStore.videoURL(for: stored.fileName)

        XCTAssertEqual(try Data(contentsOf: storedURL), expectedVideo)
        XCTAssertEqual(stored.thumbnailData, expectedThumbnail)
        XCTAssertFalse(FileManager.default.fileExists(atPath: sourceURL.path))
    }
}
