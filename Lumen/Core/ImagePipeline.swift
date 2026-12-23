import SwiftUI
#if canImport(UIKit)
import UIKit
#endif

/// Pictures from the server, kept ready in memory (already unpacked) so shelves don't reload or flicker when you scroll
/// back, with the same picture never fetched twice at once. Unpacking happens off the main thread, so scrolling stays
/// smooth. Files stay in the app's disk cache too (URLCache), so they survive a relaunch.
final class ImagePipeline: @unchecked Sendable {
    static let shared = ImagePipeline()

    private let memory = NSCache<NSURL, UIImage>()
    private var inFlight: [URL: Task<UIImage?, Never>] = [:]
    private let lock = NSLock()
    /// Pictures the server says don't exist: no point asking again.
    private var missing: Set<URL> = []
    /// Pictures have their own connections, so songs being saved or a stuck request can't hold them up.
    private let session: URLSession = {
        let config = URLSessionConfiguration.default
        config.timeoutIntervalForRequest = 15
        config.timeoutIntervalForResource = 60
        return URLSession(configuration: config)
    }()

    private init() {
        #if os(tvOS)
        memory.totalCostLimit = 220 * 1024 * 1024
        #else
        memory.totalCostLimit = 140 * 1024 * 1024
        #endif
    }

    /// Already unpacked and in memory (instant, no flicker).
    func cached(_ url: URL?) -> UIImage? {
        guard let url else { return nil }
        return memory.object(forKey: url as NSURL)
    }

    func load(_ url: URL) async -> UIImage? {
        if let hit = cached(url) { return hit }
        lock.lock()
        if let running = inFlight[url] { lock.unlock(); return await running.value }
        let task = Task.detached(priority: .userInitiated) { [memory, session, weak self] () -> UIImage? in
            guard let (data, response) = try? await session.data(from: url) else { return nil }
            let status = (response as? HTTPURLResponse)?.statusCode ?? 200
            if status == 404 { self?.markMissing(url) }
            guard (200..<300).contains(status), let raw = UIImage(data: data) else { return nil }
            let img = await raw.byPreparingForDisplay() ?? raw
            let cost = Int(img.size.width * img.scale * img.size.height * img.scale * 4)
            memory.setObject(img, forKey: url as NSURL, cost: cost)
            return img
        }
        inFlight[url] = task
        lock.unlock()
        let img = await task.value
        lock.lock(); inFlight[url] = nil; lock.unlock()
        return img
    }

    private func markMissing(_ url: URL) { lock.lock(); missing.insert(url); lock.unlock() }
    private func isMissing(_ url: URL) -> Bool { lock.lock(); defer { lock.unlock() }; return missing.contains(url) }

    /// Keeps trying while the picture is on screen (a poor connection used to leave it blank for good).
    func loadPatiently(_ url: URL) async -> UIImage? {
        for wait in [2.0, 4, 8, 15, 30, 30, 60, 60] {
            if let image = await load(url) { return image }
            if isMissing(url) || Task.isCancelled { return nil }
            try? await Task.sleep(for: .seconds(wait))
            if Task.isCancelled { return nil }
        }
        return await load(url)
    }

    /// Starts fetching pictures that are about to be needed (the next shelf, the page you're about to open).
    func prefetch(_ urls: [URL?]) {
        for case let url? in urls where cached(url) == nil {
            Task.detached(priority: .utility) { _ = await self.load(url) }
        }
    }
}

/// An image from the server through the pipeline above: shows straight away if it's been seen before.
struct CachedImage<Placeholder: View>: View {
    let url: URL?
    var contentMode: ContentMode = .fill
    @ViewBuilder var placeholder: () -> Placeholder
    @State private var image: UIImage?

    init(url: URL?, contentMode: ContentMode = .fill, @ViewBuilder placeholder: @escaping () -> Placeholder) {
        self.url = url
        self.contentMode = contentMode
        self.placeholder = placeholder
        _image = State(initialValue: ImagePipeline.shared.cached(url))
    }

    var body: some View {
        ZStack {
            if let image {
                Image(uiImage: image).resizable().aspectRatio(contentMode: contentMode)
                    .transition(.opacity)
            } else {
                placeholder()
            }
        }
        .task(id: url) {
            guard let url else { image = nil; return }
            if let hit = ImagePipeline.shared.cached(url) { image = hit; return }
            let loaded = await ImagePipeline.shared.loadPatiently(url)
            if !Task.isCancelled { withAnimation(.easeOut(duration: 0.2)) { image = loaded } }
        }
    }
}

extension CachedImage where Placeholder == Color {
    init(url: URL?, contentMode: ContentMode = .fill) {
        self.init(url: url, contentMode: contentMode) { Color.clear }
    }
}

/// Saved copies of screens (Home, a show's page) so they appear instantly next time, then refresh quietly.
enum ScreenCache {
    private static var dir: URL {
        let d = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask)[0].appendingPathComponent("screens", isDirectory: true)
        try? FileManager.default.createDirectory(at: d, withIntermediateDirectories: true)
        return d
    }
    private static let memory = NSCache<NSString, NSData>()

    private static func file(_ key: String) -> URL {
        let safe = key.map { $0.isLetter || $0.isNumber ? $0 : "_" }
        return dir.appendingPathComponent(String(safe)).appendingPathExtension("json")
    }

    static func load<T: Decodable>(_ type: T.Type, _ key: String) -> T? {
        let data = (memory.object(forKey: key as NSString) as Data?) ?? (try? Data(contentsOf: file(key)))
        guard let data else { return nil }
        return try? JSONDecoder().decode(T.self, from: data)
    }

    static func save<T: Encodable>(_ value: T, _ key: String) {
        guard let data = try? JSONEncoder().encode(value) else { return }
        memory.setObject(data as NSData, forKey: key as NSString)
        let url = file(key)
        DispatchQueue.global(qos: .utility).async { try? data.write(to: url, options: .atomic) }
    }
}
