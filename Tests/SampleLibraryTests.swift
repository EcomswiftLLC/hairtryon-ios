import XCTest
import UIKit
@testable import Lustra

final class SampleLibraryTests: XCTestCase {
    private let shipped = [
        "long-black-back", "auburn-straight-back", "ombre-golden-back", "blonde-wavy-back",
        "balayage-wavy-back", "silver-long-back", "copper-bob-back", "dark-brown-straight-back",
    ]

    /// Anything else showing up here, such as an app icon, is a bug.
    func testTheAppOffersExactlyTheShippedSamples() {
        XCTAssertEqual(SampleLibrary.photos().map { $0.name }, shipped)
        for name in shipped {
            XCTAssertNotNil(SampleLibrary.image(named: name, maxPixel: 100), "\(name) does not open")
        }
    }

    func testOtherPicturesInTheBundleAreNotSamples() throws {
        // A bundle shaped like the app's: a listed sample beside an app icon and a stray picture.
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("samples-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        let list = #"{"photos":[{"file":"one.png","title":"One"},{"file":"gone.png"}]}"#
        try Data(list.utf8).write(to: folder.appendingPathComponent("samples.json"))
        let picture = UIGraphicsImageRenderer(size: CGSize(width: 8, height: 8)).pngData { context in
            context.fill(CGRect(x: 0, y: 0, width: 8, height: 8))
        }
        for name in ["one.png", "AppIcon60x60@2x.png", "AppIcon76x76@2x~ipad.png", "stray.jpg"] {
            try picture.write(to: folder.appendingPathComponent(name))
        }
        let bundle = try XCTUnwrap(Bundle(path: folder.path))

        XCTAssertEqual(SampleLibrary.photos(bundle: bundle).map { $0.name }, ["one"])
        XCTAssertNotNil(SampleLibrary.image(named: "one", bundle: bundle))
        XCTAssertNil(SampleLibrary.image(named: "AppIcon60x60@2x", bundle: bundle))
        XCTAssertNil(SampleLibrary.image(named: "stray", bundle: bundle))
    }

    /// A built-in sample must not open with a tip or a warning. They show hair from behind, so there is no face.
    func testShippedSamplesOpenWithoutHints() throws {
        let matte = try HairService.shared.matteSource()
        for name in shipped {
            let image = try XCTUnwrap(SampleLibrary.image(named: name, maxPixel: HairSession.fullSide))
            let session = try HairSession.open(image: image, matteSource: matte)
            XCTAssertEqual(session.analysis.hints, [], "\(name): \(session.analysis.hints.map { $0.message })")
        }
    }

    func testMissingFaceIsMentionedOnlyWhenThereIsLittleHair() {
        func hints(coverage: Float) -> [PhotoHint] {
            FaceAnalyzer.hints(faces: [], selected: nil, sharpness: 100, meanLuma: 0.5, hairCoverage: coverage, longSide: 2000)
        }
        XCTAssertEqual(hints(coverage: 0.2), [])
        XCTAssertEqual(hints(coverage: 0.01), [.noFace])
        XCTAssertEqual(hints(coverage: 0.001), [.noFace, .noHairFound])
    }
}
