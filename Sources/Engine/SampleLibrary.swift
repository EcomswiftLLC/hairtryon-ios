import Foundation
import UIKit
import ImageIO

/// One bundled sample photo (see Sources/Resources/Samples/samples.json and docs/store/photo-credits.md).
struct SamplePhoto: Identifiable, Equatable {
    var file: String
    var title: String
    var credit: String
    var id: String { file }
    var name: String { (file as NSString).deletingPathExtension }
}

/// The sample photos that ship inside the app, for people who want to try Lustra before using their own photo.
enum SampleLibrary {
    private static func catalogEntries(bundle: Bundle) -> [SamplePhoto] {
        let candidates = [bundle.url(forResource: "samples", withExtension: "json", subdirectory: "Samples"),
                          bundle.url(forResource: "samples", withExtension: "json")]
        for case let url? in candidates {
            guard let data = try? Data(contentsOf: url),
                  let object = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
                  let photos = object["photos"] as? [[String: Any]] else { continue }
            return photos.compactMap { entry in
                guard let file = entry["file"] as? String else { return nil }
                return SamplePhoto(
                    file: file,
                    title: (entry["title"] as? String) ?? (file as NSString).deletingPathExtension,
                    credit: (entry["credit"] as? String) ?? ""
                )
            }
        }
        return []
    }

    /// The samples samples.json lists, in its order, limited to the ones whose file is really in the bundle. Nothing
    /// else counts: the app icons sit in the bundle too and must never be offered as photos.
    static func photos(bundle: Bundle = .main) -> [SamplePhoto] {
        catalogEntries(bundle: bundle).filter { url(for: $0, bundle: bundle) != nil }
    }

    /// Works whether the build keeps the `Samples` folder or flattens it into the bundle root.
    private static func url(for sample: SamplePhoto, bundle: Bundle) -> URL? {
        let ext = (sample.file as NSString).pathExtension
        return bundle.url(forResource: sample.name, withExtension: ext, subdirectory: "Samples")
            ?? bundle.url(forResource: sample.name, withExtension: ext)
    }

    /// Decodes a bundled sample upright, at most `maxPixel` on the long side.
    static func image(named name: String, maxPixel: Int = 2400, bundle: Bundle = .main) -> UIImage? {
        guard let sample = catalogEntries(bundle: bundle).first(where: { $0.name == name }),
              let url = url(for: sample, bundle: bundle),
              let source = CGImageSourceCreateWithURL(url as CFURL, nil) else { return nil }
        let options: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceShouldCacheImmediately: true,
            kCGImageSourceThumbnailMaxPixelSize: max(64, maxPixel),
        ]
        guard let cg = CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary) else { return nil }
        return UIImage(cgImage: cg)
    }

    /// One credit line per sample, for the Settings credits section.
    static func credits(bundle: Bundle = .main) -> [String] {
        photos(bundle: bundle).compactMap { $0.credit.isEmpty ? nil : "\($0.title): \($0.credit)" }
    }
}
