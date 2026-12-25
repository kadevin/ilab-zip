import Foundation
import AppKit

/// GitHub Releases 更新检查与下载
final class UpdateChecker {
    static let apiURL = URL(string: "https://api.github.com/repos/kadevin/ilab-zip/releases/latest")!
    static let releasesPageURL = URL(string: "https://github.com/kadevin/ilab-zip/releases/latest")!

    struct GitHubRelease: Decodable {
        let tagName: String
        let draft: Bool
        let prerelease: Bool
        let htmlURL: URL
        let assets: [Asset]

        struct Asset: Decodable, Equatable {
            let name: String
            let browserDownloadURL: URL

            enum CodingKeys: String, CodingKey {
                case name
                case browserDownloadURL = "browser_download_url"
            }
        }

        enum CodingKeys: String, CodingKey {
            case tagName = "tag_name"
            case draft
            case prerelease
            case htmlURL = "html_url"
            case assets
        }
    }

    struct UpdateInfo: Equatable {
        let version: String
        let assetName: String
        let dmgURL: URL
        let releaseNotesURL: URL
    }

    enum UpdateCheckError: LocalizedError {
        case rateLimited
        case httpStatus(Int)
        case invalidResponse
        case noMatchingAsset(String)
        case network(String)
        case downloadFailed(String)

        var errorDescription: String? {
            switch self {
            case .rateLimited:
                return NSLocalizedString("settings.updates.error.rateLimited", comment: "GitHub API 限流")
            case .httpStatus(let code):
                return String(format: NSLocalizedString("settings.updates.error.httpStatus", comment: "HTTP 错误"), code)
            case .invalidResponse:
                return NSLocalizedString("settings.updates.error.invalidResponse", comment: "更新信息解析失败")
            case .noMatchingAsset(let arch):
                return String(format: NSLocalizedString("settings.updates.error.noAsset", comment: "未找到匹配安装包"), arch)
            case .network(let detail):
                return String(format: NSLocalizedString("settings.updates.error.network", comment: "网络错误"), detail)
            case .downloadFailed(let detail):
                return String(format: NSLocalizedString("settings.updates.error.download", comment: "下载失败"), detail)
            }
        }
    }

    /// 当前应用版本
    static func currentVersion() -> String {
        Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "0.0.0"
    }

    /// 当前二进制芯片架构，与发布资产名一致
    static func archSuffix() -> String {
        #if arch(arm64)
        return "arm64"
        #else
        return "x86_64"
        #endif
    }

    /// 语义版本比较：忽略前缀 v 与预发布后缀
    static func isNewer(_ remoteVersion: String, than localVersion: String) -> Bool {
        let remote = numericComponents(remoteVersion)
        let local = numericComponents(localVersion)
        let count = max(remote.count, local.count)
        for index in 0..<count {
            let r = index < remote.count ? remote[index] : 0
            let l = index < local.count ? local[index] : 0
            if r != l { return r > l }
        }
        return false
    }

    private static func numericComponents(_ version: String) -> [Int] {
        var trimmed = version.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.hasPrefix("v") || trimmed.hasPrefix("V") {
            trimmed.removeFirst()
        }
        let core = trimmed.split(separator: "-").first.map(String.init) ?? trimmed
        return core.split(separator: ".").map { Int($0) ?? 0 }
    }

    /// 从 Release 资产中选择与当前芯片匹配的 dmg
    static func matchingAsset(in release: GitHubRelease, arch: String = archSuffix()) -> GitHubRelease.Asset? {
        let suffix = "-\(arch).dmg"
        return release.assets.first { $0.name.hasSuffix(suffix) }
    }

    /// 仅查询，不下载；已是最新版本时返回 nil
    func checkForUpdates() async throws -> UpdateInfo? {
        var request = URLRequest(url: Self.apiURL)
        request.setValue("application/vnd.github+json", forHTTPHeaderField: "Accept")
        request.setValue("iLab-zip/\(Self.currentVersion())", forHTTPHeaderField: "User-Agent")
        request.timeoutInterval = 15

        let data: Data
        let statusCode: Int
        do {
            let (responseData, response) = try await URLSession.shared.data(for: request)
            data = responseData
            statusCode = (response as? HTTPURLResponse)?.statusCode ?? 0
        } catch {
            throw UpdateCheckError.network(error.localizedDescription)
        }

        if statusCode == 403 || statusCode == 429 {
            throw UpdateCheckError.rateLimited
        }
        guard (200..<300).contains(statusCode) else {
            throw UpdateCheckError.httpStatus(statusCode)
        }

        let release: GitHubRelease
        do {
            release = try JSONDecoder().decode(GitHubRelease.self, from: data)
        } catch {
            throw UpdateCheckError.invalidResponse
        }

        guard !release.draft, !release.prerelease else { return nil }
        let version = Self.versionFromTag(release.tagName)
        guard Self.isNewer(version, than: Self.currentVersion()) else { return nil }
        guard let asset = Self.matchingAsset(in: release) else {
            throw UpdateCheckError.noMatchingAsset(Self.archSuffix())
        }

        return UpdateInfo(
            version: version,
            assetName: asset.name,
            dmgURL: asset.browserDownloadURL,
            releaseNotesURL: release.htmlURL
        )
    }

    private static func versionFromTag(_ tag: String) -> String {
        if tag.hasPrefix("v") || tag.hasPrefix("V") {
            return String(tag.dropFirst())
        }
        return tag
    }

    /// 下载 dmg 到 ~/Downloads，返回最终文件路径
    @discardableResult
    func download(_ update: UpdateInfo, progressHandler: @escaping @MainActor (Double) -> Void) async throws -> URL {
        let downloadsDirectory = FileManager.default.urls(for: .downloadsDirectory, in: .userDomainMask)[0]
        let destination = downloadsDirectory.appendingPathComponent(update.assetName)
        let delegate = DownloadDelegate(destination: destination, onProgress: progressHandler)
        let session = URLSession(configuration: .default, delegate: delegate, delegateQueue: nil)
        defer { session.invalidateAndCancel() }

        return try await withCheckedThrowingContinuation { continuation in
            delegate.completion = { result in
                switch result {
                case .success(let url): continuation.resume(returning: url)
                case .failure(let error): continuation.resume(throwing: error)
                }
            }
            session.downloadTask(with: update.dmgURL).resume()
        }
    }

    static func revealInFinder(_ url: URL) {
        NSWorkspace.shared.activateFileViewerSelecting([url])
    }

    private final class DownloadDelegate: NSObject, URLSessionDownloadDelegate {
        let destination: URL
        let onProgress: @MainActor (Double) -> Void
        var completion: ((Result<URL, Error>) -> Void)?

        init(destination: URL, onProgress: @escaping @MainActor (Double) -> Void) {
            self.destination = destination
            self.onProgress = onProgress
        }

        private func finish(_ result: Result<URL, Error>) {
            let handler = completion
            completion = nil
            handler?(result)
        }

        func urlSession(_ session: URLSession, downloadTask: URLSessionDownloadTask,
                        didWriteData bytesWritten: Int64, totalBytesWritten: Int64,
                        totalBytesExpectedToWrite: Int64) {
            guard totalBytesExpectedToWrite > 0 else { return }
            let fraction = min(1.0, Double(totalBytesWritten) / Double(totalBytesExpectedToWrite))
            Task { @MainActor in onProgress(fraction) }
        }

        func urlSession(_ session: URLSession, downloadTask: URLSessionDownloadTask,
                        didFinishDownloadingTo location: URL) {
            let statusCode = (downloadTask.response as? HTTPURLResponse)?.statusCode ?? 0
            guard (200..<300).contains(statusCode) else {
                finish(.failure(UpdateCheckError.downloadFailed("HTTP \(statusCode)")))
                return
            }
            do {
                if FileManager.default.fileExists(atPath: destination.path) {
                    try FileManager.default.removeItem(at: destination)
                }
                try FileManager.default.moveItem(at: location, to: destination)
                finish(.success(destination))
            } catch {
                finish(.failure(UpdateCheckError.downloadFailed(error.localizedDescription)))
            }
        }

        func urlSession(_ session: URLSession, task: URLSessionTask, didCompleteWithError error: Error?) {
            if let error {
                finish(.failure(UpdateCheckError.network(error.localizedDescription)))
            }
        }
    }
}
