import SwiftUI
import UIKit

/// Loads server artwork (posters, backdrops, logos, avatars) once and keeps it decoded and ready to draw.
///
/// SwiftUI's own `AsyncImage` keeps nothing in memory: every time a poster scrolls back into view it fetches
/// and decodes the picture again, which is what made rows of posters stutter (most of all on Apple TV).
/// Here a picture is downloaded once (two posters asking for the same picture share one download), decoded off
/// the main thread, and kept in a memory cache that the system empties by itself when memory runs low.
/// The 512 MB `URLCache` set up at launch still keeps the downloaded files on disk between launches.
final class ImagePipeline: @unchecked Sendable {
    static let shared = ImagePipeline()

    /// Pictures are never kept bigger than this many pixels on their longest side.
    private let maxPixels: CGFloat = 2560

    private let memory: NSCache<NSURL, UIImage> = {
        let cache = NSCache<NSURL, UIImage>()
        #if os(tvOS)
        cache.totalCostLimit = 220 * 1024 * 1024
        #else
        cache.totalCostLimit = 140 * 1024 * 1024
        #endif
        return cache
    }()

    private let lock = NSLock()
    private var inFlight: [URL: Task<UIImage?, Never>] = [:]

    private let session: URLSession = {
        let config = URLSessionConfiguration.default
        config.urlCache = URLCache.shared
        config.httpMaximumConnectionsPerHost = 8
        config.timeoutIntervalForRequest = 30
        return URLSession(configuration: config)
    }()

    /// The picture, if it's already decoded in memory. Cheap enough to call while building a view.
    func cached(_ url: URL) -> UIImage? {
        memory.object(forKey: url as NSURL)
    }

    /// The picture, downloading and decoding it if needed. If the poster asking for it scrolls away, the download
    /// still finishes and the picture is kept, so it's ready the moment it scrolls back.
    func image(for url: URL) async -> UIImage? {
        if let hit = cached(url) { return hit }
        let task: Task<UIImage?, Never> = lock.withLock {
            if let running = inFlight[url] { return running }
            let started = Task.detached(priority: .userInitiated) { [weak self] () -> UIImage? in
                guard let self else { return nil }
                let image = await self.fetch(url)
                self.lock.withLock { self.inFlight[url] = nil }
                return image
            }
            inFlight[url] = started
            return started
        }
        return await task.value
    }

    private func fetch(_ url: URL) async -> UIImage? {
        guard let result = try? await session.data(from: url) else { return nil }
        if let http = result.1 as? HTTPURLResponse, !(200..<300).contains(http.statusCode) { return nil }
        guard let decoded = UIImage(data: result.0) else { return nil }

        // Decode now, off the main thread, so drawing it later costs nothing. Very large pictures are shrunk.
        let longest = max(decoded.size.width, decoded.size.height) * decoded.scale
        let ready: UIImage
        if longest > maxPixels {
            let factor = maxPixels / longest
            let size = CGSize(width: (decoded.size.width * factor).rounded(), height: (decoded.size.height * factor).rounded())
            ready = await decoded.byPreparingThumbnail(ofSize: size) ?? decoded
        } else {
            ready = await decoded.byPreparingForDisplay() ?? decoded
        }

        let cost = Int(ready.size.width * ready.scale * ready.size.height * ready.scale * 4)
        memory.setObject(ready, forKey: url as NSURL, cost: cost)
        return ready
    }
}

private struct ImageLoadFailed: Error {}

/// A drop-in replacement for `AsyncImage(url:transaction:content:)` that uses `ImagePipeline`.
/// A picture that's already in memory shows on the very first frame, with no placeholder flash.
struct CachedImage<Content: View>: View {
    let url: URL?
    let transaction: Transaction
    let content: (AsyncImagePhase) -> Content

    @State private var phase: AsyncImagePhase
    @State private var shownURL: URL?

    init(url: URL?,
         transaction: Transaction = Transaction(),
         @ViewBuilder content: @escaping (AsyncImagePhase) -> Content) {
        self.url = url
        self.transaction = transaction
        self.content = content
        if let url, let hit = ImagePipeline.shared.cached(url) {
            _phase = State(initialValue: .success(Image(uiImage: hit)))
            _shownURL = State(initialValue: url)
        } else {
            _phase = State(initialValue: .empty)
            _shownURL = State(initialValue: nil)
        }
    }

    var body: some View {
        ZStack {
            // Always present (even when `content` draws nothing yet) so the load below always starts.
            Color.clear.frame(width: 0, height: 0)
                .task(id: url) { await load() }
            content(phase)
        }
    }

    @MainActor private func load() async {
        guard let url else {
            phase = .empty
            shownURL = nil
            return
        }
        if shownURL == url, case .success = phase { return }
        if let hit = ImagePipeline.shared.cached(url) {
            phase = .success(Image(uiImage: hit))
            shownURL = url
            return
        }
        if shownURL != url { phase = .empty }
        let image = await ImagePipeline.shared.image(for: url)
        guard !Task.isCancelled else { return }
        withTransaction(transaction) {
            if let image {
                phase = .success(Image(uiImage: image))
            } else {
                phase = .failure(ImageLoadFailed())
            }
            shownURL = url
        }
    }
}
