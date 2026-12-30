import CryptoKit
import Foundation
import SwiftUI
import UIKit

private final class ThreadSafeImageMemoryCache: @unchecked Sendable {
    private let cache = NSCache<NSString, UIImage>()

    init(countLimit: Int, totalCostLimit: Int) {
        cache.countLimit = countLimit
        cache.totalCostLimit = totalCostLimit
    }

    func object(forKey key: String) -> UIImage? {
        cache.object(forKey: key as NSString)
    }

    func setObject(_ image: UIImage, forKey key: String, cost: Int) {
        cache.setObject(image, forKey: key as NSString, cost: cost)
    }

    func removeAllObjects() {
        cache.removeAllObjects()
    }
}

actor ArtworkImageCache {
    static let shared: ArtworkImageCache = {
        #if DEBUG
        let env = ProcessInfo.processInfo.environment
        if let scenario = env["BRO_WATCH_UI_MOCK_SCENARIO"], !scenario.isEmpty {
            let tempDir = FileManager.default.temporaryDirectory
                .appendingPathComponent("bro-watch-uitest-artwork-\(UUID().uuidString)", isDirectory: true)
            return ArtworkImageCache(
                diskDirectory: tempDir,
                protocolClasses: [DebugMockURLProtocol.self]
            )
        }
        #endif
        return ArtworkImageCache()
    }()

    static let defaultMemoryCountLimit = 150
    static let defaultMemoryCostLimit = 50 * 1024 * 1024
    static let defaultDiskByteLimit = 100 * 1024 * 1024

    private let memoryCache: ThreadSafeImageMemoryCache
    private let diskDirectory: URL
    private let maxDiskBytes: Int
    private let session: URLSession
    private var inFlight: [String: Task<UIImage?, Never>] = [:]

    static func makeSessionConfiguration(protocolClasses: [AnyClass]? = nil) -> URLSessionConfiguration {
        let config = URLSessionConfiguration.ephemeral
        config.httpCookieStorage = nil
        config.httpShouldSetCookies = false
        config.httpCookieAcceptPolicy = .never
        config.urlCache = nil
        config.requestCachePolicy = .reloadIgnoringLocalCacheData
        config.timeoutIntervalForRequest = 15
        config.timeoutIntervalForResource = 30
        if let protocolClasses {
            config.protocolClasses = protocolClasses
        }
        return config
    }

    init(
        diskDirectory: URL? = nil,
        memoryCountLimit: Int = defaultMemoryCountLimit,
        memoryCostLimit: Int = defaultMemoryCostLimit,
        maxDiskBytes: Int = defaultDiskByteLimit,
        protocolClasses: [AnyClass]? = nil
    ) {
        self.memoryCache = ThreadSafeImageMemoryCache(
            countLimit: memoryCountLimit,
            totalCostLimit: memoryCostLimit
        )

        if let diskDirectory {
            self.diskDirectory = diskDirectory
        } else {
            let cachesBase = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask).first
                ?? FileManager.default.temporaryDirectory
            self.diskDirectory = cachesBase.appendingPathComponent("BroWatchArtworkCache", isDirectory: true)
        }
        self.maxDiskBytes = max(1024 * 64, maxDiskBytes)
        self.session = URLSession(configuration: Self.makeSessionConfiguration(protocolClasses: protocolClasses))

        try? FileManager.default.createDirectory(at: self.diskDirectory, withIntermediateDirectories: true)
    }

    nonisolated func cachedMemoryImage(for rawURLString: String?) -> UIImage? {
        guard let url = Self.validatedHTTPURL(rawURLString) else {
            return nil
        }
        return memoryCache.object(forKey: url.absoluteString)
    }

    func image(for rawURLString: String?) async -> UIImage? {
        guard let url = Self.validatedHTTPURL(rawURLString) else {
            return nil
        }
        let key = url.absoluteString

        if let cached = memoryCache.object(forKey: key) {
            return cached
        }

        if let diskImage = loadFromDisk(forKey: key) {
            storeInMemory(diskImage, forKey: key)
            return diskImage
        }

        if let existingTask = inFlight[key] {
            return await existingTask.value
        }

        let session = self.session
        let task = Task<UIImage?, Never> {
            await Self.fetchRemoteImage(url: url, session: session)
        }
        inFlight[key] = task

        let fetched = await task.value
        inFlight[key] = nil

        if let fetched {
            storeInMemory(fetched, forKey: key)
            if let data = fetched.jpegData(compressionQuality: 0.88) ?? fetched.pngData() {
                storeOnDisk(data, forKey: key)
            }
        }
        return fetched
    }

    func clearMemoryCache() {
        memoryCache.removeAllObjects()
    }

    func clearAll() {
        memoryCache.removeAllObjects()
        try? FileManager.default.removeItem(at: diskDirectory)
        try? FileManager.default.createDirectory(at: diskDirectory, withIntermediateDirectories: true)
    }

    // MARK: - Helpers

    private static func validatedHTTPURL(_ raw: String?) -> URL? {
        guard let trimmed = raw?.trimmingCharacters(in: .whitespacesAndNewlines),
              !trimmed.isEmpty,
              let url = URL(string: trimmed),
              let scheme = url.scheme?.lowercased(),
              scheme == "http" || scheme == "https" else {
            return nil
        }
        return url
    }

    private static func fetchRemoteImage(url: URL, session: URLSession) async -> UIImage? {
        var request = URLRequest(url: url, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 15)
        request.setValue("image/*,*/*;q=0.8", forHTTPHeaderField: "Accept")
        do {
            let (data, response) = try await session.data(for: request)
            guard let http = response as? HTTPURLResponse,
                  (200...299).contains(http.statusCode),
                  !data.isEmpty,
                  let image = UIImage(data: data) else {
                return nil
            }
            return image
        } catch {
            return nil
        }
    }

    private func storeInMemory(_ image: UIImage, forKey key: String) {
        let pixelWidth = Int(image.size.width * image.scale)
        let pixelHeight = Int(image.size.height * image.scale)
        let estimatedCost = max(1, pixelWidth * pixelHeight * 4)
        memoryCache.setObject(image, forKey: key, cost: estimatedCost)
    }

    private func diskFileURL(forKey key: String) -> URL {
        let digest = SHA256.hash(data: Data(key.utf8))
        let filename = digest.map { String(format: "%02x", $0) }.joined()
        return diskDirectory.appendingPathComponent(filename)
    }

    private func loadFromDisk(forKey key: String) -> UIImage? {
        let fileURL = diskFileURL(forKey: key)
        guard let data = try? Data(contentsOf: fileURL),
              let image = UIImage(data: data) else {
            return nil
        }
        // Touch modification date for LRU eviction ordering
        try? FileManager.default.setAttributes([.modificationDate: Date()], ofItemAtPath: fileURL.path)
        return image
    }

    private func storeOnDisk(_ data: Data, forKey key: String) {
        try? FileManager.default.createDirectory(at: diskDirectory, withIntermediateDirectories: true)
        let fileURL = diskFileURL(forKey: key)
        try? data.write(to: fileURL, options: .atomic)
        evictDiskIfNeeded()
    }

    private func evictDiskIfNeeded() {
        let fm = FileManager.default
        let keys: [URLResourceKey] = [.fileSizeKey, .contentModificationDateKey]
        guard let urls = try? fm.contentsOfDirectory(
            at: diskDirectory,
            includingPropertiesForKeys: keys,
            options: [.skipsHiddenFiles]
        ) else {
            return
        }

        var entries: [(url: URL, size: Int, modified: Date)] = []
        var totalBytes = 0
        for url in urls {
            guard let values = try? url.resourceValues(forKeys: Set(keys)),
                  let size = values.fileSize else {
                continue
            }
            let modified = values.contentModificationDate ?? .distantPast
            entries.append((url: url, size: size, modified: modified))
            totalBytes += size
        }

        guard totalBytes > maxDiskBytes else { return }

        let targetBytes = Int(Double(maxDiskBytes) * 0.8)
        let oldestFirst = entries.sorted { $0.modified < $1.modified }
        for entry in oldestFirst {
            guard totalBytes > targetBytes else { break }
            try? fm.removeItem(at: entry.url)
            totalBytes -= entry.size
        }
    }
}

struct ArtworkImageView: View {
    let urlString: String?
    let mediaType: CatalogMediaType
    let cornerRadius: CGFloat
    let contentMode: ContentMode
    let cache: ArtworkImageCache

    @State private var loadedImage: UIImage?

    init(
        urlString: String?,
        mediaType: CatalogMediaType = .movie,
        cornerRadius: CGFloat = BroRadius.tile,
        contentMode: ContentMode = .fill,
        cache: ArtworkImageCache = .shared
    ) {
        self.urlString = urlString
        self.mediaType = mediaType
        self.cornerRadius = cornerRadius
        self.contentMode = contentMode
        self.cache = cache
        _loadedImage = State(initialValue: cache.cachedMemoryImage(for: urlString))
    }

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)

        placeholderView
            .overlay {
                if let loadedImage {
                    Image(uiImage: loadedImage)
                        .resizable()
                        .aspectRatio(contentMode: contentMode)
                        .transition(.opacity)
                }
            }
            .clipped()
            .clipShape(shape)
            .task(id: urlString) {
                if let cached = cache.cachedMemoryImage(for: urlString) {
                    loadedImage = cached
                    return
                }
                loadedImage = nil
                guard let urlString, !urlString.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
                    return
                }
                let image = await cache.image(for: urlString)
                guard !Task.isCancelled else { return }
                withAnimation(.easeOut(duration: 0.18)) {
                    loadedImage = image
                }
            }
    }

    private var placeholderView: some View {
        let darkPaperEnd = Color(
            uiColor: BroActivePalette.shared.palette.paperUIColor.resolvedColor(
                with: UITraitCollection(userInterfaceStyle: .dark)
            )
        )

        return ZStack {
            LinearGradient(
                colors: [
                    BroColor.heroSurface,
                    darkPaperEnd,
                ],
                startPoint: .topLeading,
                endPoint: .bottomTrailing
            )

            Image(systemName: mediaType.systemImage)
                .font(.title3.weight(.semibold))
                .foregroundStyle(BroColor.heroHighlight.opacity(0.65))
                .accessibilityHidden(true)
        }
    }
}
