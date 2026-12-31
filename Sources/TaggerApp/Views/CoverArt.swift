import AppKit
import ImageIO
import SwiftUI
import TaggerCore

/// Decoding and caching of cover thumbnails; reading and decoding happen off the main actor.
@MainActor
enum CoverThumbnails {
    private final class Entry {
        let image: CGImage?
        init(_ image: CGImage?) { self.image = image }
    }

    private static let cache: NSCache<NSString, Entry> = {
        let cache = NSCache<NSString, Entry>()
        cache.countLimit = 600
        return cache
    }()

    nonisolated static func decode(_ data: Data, maxPixel: Int) -> CGImage? {
        guard let source = CGImageSourceCreateWithData(data as CFData, nil) else { return nil }
        let options: [CFString: Any] = [kCGImageSourceCreateThumbnailFromImageAlways: true,
                                        kCGImageSourceThumbnailMaxPixelSize: maxPixel,
                                        kCGImageSourceCreateThumbnailWithTransform: true]
        return CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary)
    }

    /// Thumbnail of the front cover stored in the file. The cache key holds the file's size, date and inode
    /// (a save replaces the file), so a changed file is read again.
    static func stored(in url: URL, maxPixel: Int) async -> CGImage? {
        let attributes = try? FileManager.default.attributesOfItem(atPath: url.path)
        let size = (attributes?[.size] as? NSNumber)?.int64Value ?? 0
        let inode = (attributes?[.systemFileNumber] as? NSNumber)?.int64Value ?? 0
        let date = (attributes?[.modificationDate] as? Date)?.timeIntervalSinceReferenceDate ?? 0
        let key = "\(url.path)|\(size)|\(inode)|\(date)|\(maxPixel)" as NSString
        if let hit = cache.object(forKey: key) { return hit.image }
        let image = await Task.detached(priority: .utility) { () -> CGImage? in
            guard let data = (try? TagWriter.readFromDisk(url))?.cover else { return nil }
            return decode(data, maxPixel: maxPixel)
        }.value
        cache.setObject(Entry(image), forKey: key)
        return image
    }
}

/// A square cover; the brand gradient with the logo stands in while there is none.
struct CoverImage: View {
    enum Source: Equatable {
        case data(Data?)
        /// The cover stored in the file; `status` makes a save or undo look at the file again.
        case file(URL, status: RowStatus)
    }

    let source: Source
    var size: CGFloat
    var cornerRadius: CGFloat
    @ViewState private var image: CGImage?

    var body: some View {
        ZStack {
            BrandGradient()
            if let image {
                Image(decorative: image, scale: 2)
                    .resizable()
                    .scaledToFill()
            } else {
                LogoMark(color: .white.opacity(0.55))
                    .padding(size * 0.26)
            }
        }
        .frame(width: size, height: size)
        .clipShape(.rect(cornerRadius: cornerRadius))
        .task(id: source) { await load() }
    }

    private func load() async {
        let pixels = Int(size * 2)
        let loaded: CGImage?
        switch source {
        case .data(nil):
            loaded = nil
        case let .data(data?):
            loaded = await Task.detached(priority: .userInitiated) {
                CoverThumbnails.decode(data, maxPixel: pixels)
            }.value
        case let .file(url, _):
            // Rows that only fly past while scrolling never read their file.
            try? await Task.sleep(for: .milliseconds(60))
            guard !Task.isCancelled else { return }
            loaded = await CoverThumbnails.stored(in: url, maxPixel: pixels)
        }
        guard !Task.isCancelled else { return }
        image = loaded
    }
}

extension FileRow {
    /// The cover a save would leave on the file (the pending one while it is ticked).
    var coverSource: CoverImage.Source {
        if let pending, pending.fields.contains(.cover) { return .data(pending.values.cover) }
        if let pending { return .data(pending.original.cover) }
        if let original { return .data(original.cover) }
        return .file(id, status: status)
    }

    /// The value a save would leave in the file; `nil` while the file's tags are not loaded or it is empty.
    func effective(_ field: TagField) -> String? {
        let value: String? = if let pending {
            pending.fields.contains(field) ? pending.values[text: field] : pending.original[text: field]
        } else {
            original?[text: field]
        }
        let trimmed = value?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        return trimmed.isEmpty ? nil : trimmed
    }

    /// Title for display: the tag, or the file name while there is none.
    var displayTitle: String { effective(.title) ?? (title.isEmpty ? fileName : title) }
    var displayArtist: String { effective(.artist) ?? (artist.isEmpty ? "Unbekannter Artist" : artist) }
}
