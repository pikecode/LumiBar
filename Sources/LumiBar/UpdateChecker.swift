import AppKit
import LumiBarCore

/// GitHub Releases update checker for `pikecode/LumiBar`.
final class UpdateChecker {
    private static let latestReleaseAPI = "https://api.github.com/repos/pikecode/LumiBar/releases/latest"

    private struct GitHubRelease: Decodable {
        let tag_name: String
        let html_url: String
    }

    var currentVersion: String {
        (Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String) ?? "1.1.0"
    }

    func checkForUpdates(language: AppLanguage, onStatus: ((String) -> Void)? = nil) {
        guard VersionComparator.isAllowedReleaseURL(Self.latestReleaseAPI),
              let url = URL(string: Self.latestReleaseAPI) else {
            return
        }

        var request = URLRequest(url: url, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 10)
        request.setValue("application/vnd.github+json", forHTTPHeaderField: "Accept")
        request.setValue("LumiBar/\(currentVersion)", forHTTPHeaderField: "User-Agent")

        URLSession.shared.dataTask(with: request) { [weak self] data, _, error in
            guard let self else { return }
            DispatchQueue.main.async {
                if let error {
                    onStatus?(L10n.text(
                        zh: "检查更新失败：\(error.localizedDescription)",
                        en: "Update check failed: \(error.localizedDescription)",
                        language: language
                    ))
                    return
                }
                guard let data,
                      let release = try? JSONDecoder().decode(GitHubRelease.self, from: data) else {
                    onStatus?(L10n.text(
                        zh: "未找到可用的发布信息",
                        en: "No release information available",
                        language: language
                    ))
                    return
                }

                if VersionComparator.isNewerVersion(remote: release.tag_name, current: self.currentVersion),
                   VersionComparator.isAllowedReleaseURL(release.html_url),
                   let releaseURL = URL(string: release.html_url) {
                    self.presentUpdateAlert(remoteTag: release.tag_name, releaseURL: releaseURL, language: language)
                } else {
                    onStatus?(L10n.text(
                        zh: "已是最新版本 (v\(self.currentVersion))",
                        en: "You're up to date (v\(self.currentVersion))",
                        language: language
                    ))
                }
            }
        }.resume()
    }

    private func presentUpdateAlert(remoteTag: String, releaseURL: URL, language: AppLanguage) {
        NSApp.activate(ignoringOtherApps: true)
        let alert = NSAlert()
        alert.messageText = L10n.text(
            zh: "发现新版本 \(remoteTag)",
            en: "New Version Available: \(remoteTag)",
            language: language
        )
        alert.informativeText = L10n.text(
            zh: "当前版本为 v\(currentVersion)，是否前往 GitHub Releases 下载更新？",
            en: "Current version is v\(currentVersion). Open GitHub Releases to download?",
            language: language
        )
        alert.addButton(withTitle: L10n.text(zh: "前往下载", en: "Download", language: language))
        alert.addButton(withTitle: L10n.text(zh: "稍后", en: "Later", language: language))

        if alert.runModal() == .alertFirstButtonReturn {
            NSWorkspace.shared.open(releaseURL)
        }
    }
}
