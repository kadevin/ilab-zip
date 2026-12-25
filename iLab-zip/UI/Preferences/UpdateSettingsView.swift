import AppKit
import SwiftUI

/// 偏好设置 — 检查更新与下载最新版本
struct UpdateSettingsView: View {
    private enum UpdateState {
        case idle
        case checking
        case upToDate
        case available(UpdateChecker.UpdateInfo)
        case downloading(Double)
        case downloaded(URL)
        case failed(String)
    }

    @State private var state: UpdateState = .idle
    private let checker = UpdateChecker()

    private var isBusy: Bool {
        switch state {
        case .checking, .downloading: return true
        default: return false
        }
    }

    var body: some View {
        Section(NSLocalizedString("settings.updates", comment: "检查更新")) {
            HStack {
                Text(String(format: NSLocalizedString("settings.updates.currentVersion", comment: "当前版本"), UpdateChecker.currentVersion()))
                    .foregroundStyle(.secondary)
                Spacer()
                Button {
                    Task { await checkForUpdates() }
                } label: {
                    Text(NSLocalizedString("settings.updates.check", comment: "检查更新"))
                }
                .disabled(isBusy)
            }

            switch state {
            case .idle:
                EmptyView()
            case .checking:
                HStack(spacing: 8) {
                    ProgressView()
                        .controlSize(.small)
                    Text(NSLocalizedString("settings.updates.checking", comment: "正在检查更新..."))
                        .foregroundStyle(.secondary)
                }
            case .upToDate:
                Text(NSLocalizedString("settings.updates.upToDate", comment: "已是最新版本"))
                    .foregroundStyle(.secondary)
            case .available(let update):
                VStack(alignment: .leading, spacing: 8) {
                    Text(String(format: NSLocalizedString("settings.updates.available", comment: "发现新版本 %@"), update.version))
                        .font(.headline)
                    HStack {
                        Button {
                            Task { await download(update) }
                        } label: {
                            Label(NSLocalizedString("settings.updates.download", comment: "下载最新版本"), systemImage: "arrow.down.circle")
                        }
                        Button(NSLocalizedString("settings.updates.releasePage", comment: "前往 GitHub Release 页面")) {
                            NSWorkspace.shared.open(update.releaseNotesURL)
                        }
                    }
                }
            case .downloading(let progress):
                VStack(alignment: .leading, spacing: 6) {
                    ProgressView(value: progress)
                    Text(NSLocalizedString("settings.updates.downloading", comment: "正在下载..."))
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            case .downloaded(let url):
                VStack(alignment: .leading, spacing: 8) {
                    Text(NSLocalizedString("settings.updates.downloaded", comment: "已下载到“下载”文件夹，请打开 .dmg 并替换旧版应用"))
                        .foregroundStyle(.secondary)
                    HStack {
                        Button(NSLocalizedString("settings.updates.reveal", comment: "在 Finder 中显示")) {
                            UpdateChecker.revealInFinder(url)
                        }
                        Button(NSLocalizedString("settings.updates.releasePage", comment: "前往 GitHub Release 页面")) {
                            NSWorkspace.shared.open(UpdateChecker.releasesPageURL)
                        }
                    }
                }
            case .failed(let message):
                VStack(alignment: .leading, spacing: 8) {
                    Text(message)
                        .font(.caption)
                        .foregroundStyle(.red)
                    Button(NSLocalizedString("settings.updates.releasePage", comment: "前往 GitHub Release 页面")) {
                        NSWorkspace.shared.open(UpdateChecker.releasesPageURL)
                    }
                }
            }
        }
    }

    @MainActor
    private func checkForUpdates() async {
        state = .checking
        do {
            if let update = try await checker.checkForUpdates() {
                state = .available(update)
            } else {
                state = .upToDate
            }
        } catch {
            state = .failed(error.localizedDescription)
        }
    }

    @MainActor
    private func download(_ update: UpdateChecker.UpdateInfo) async {
        state = .downloading(0)
        do {
            let url = try await checker.download(update) { fraction in
                self.state = .downloading(fraction)
            }
            state = .downloaded(url)
            UpdateChecker.revealInFinder(url)
        } catch {
            state = .failed(error.localizedDescription)
        }
    }
}
