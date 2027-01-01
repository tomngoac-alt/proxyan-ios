import Foundation
import UIKit

struct AppUpdateInfo: Equatable {
    let version: String
    let tagName: String
    let releaseNotes: String
    let ipaDownloadUrl: String
    let releasePageUrl: String
}

final class UpdateChecker: ObservableObject {
    @Published var availableUpdate: AppUpdateInfo?
    @Published var isChecking: Bool = false
    @Published var statusText: String = ""
    @Published var actionMessage: String = ""

    private let latestReleaseApi = "https://api.github.com/repos/tomngoac-alt/proxyan-ios/releases/latest"
    private var lastSilentCheckDate: Date?

    var currentVersion: String {
        (Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String) ?? "5.2.1"
    }

    func checkForUpdates(silent: Bool = false) {
        guard !isChecking else { return }
        if silent, let last = lastSilentCheckDate, Date().timeIntervalSince(last) < 600 {
            return
        }
        isChecking = true
        lastSilentCheckDate = Date()
        if !silent {
            statusText = "Đang kiểm tra bản mới..."
        }

        guard let url = URL(string: latestReleaseApi) else {
            isChecking = false
            return
        }
        var req = URLRequest(url: url)
        req.timeoutInterval = 8.0
        req.cachePolicy = .reloadIgnoringLocalAndRemoteCacheData
        req.setValue("Proxyan-iOS/\(currentVersion)", forHTTPHeaderField: "User-Agent")

        URLSession.shared.dataTask(with: req) { [weak self] data, response, error in
            DispatchQueue.main.async {
                guard let self = self else { return }
                self.isChecking = false

                if let error = error {
                    if !silent { self.statusText = "Không thể kiểm tra: \(error.localizedDescription)" }
                    return
                }
                if let http = response as? HTTPURLResponse, http.statusCode == 403 || http.statusCode == 429 {
                    if !silent { self.statusText = "GitHub giới hạn tần suất, vui lòng thử lại sau ít phút." }
                    return
                }
                guard let data = data,
                      let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
                      let tagName = json["tag_name"] as? String else {
                    if !silent { self.statusText = "Không đọc được thông tin phiên bản." }
                    return
                }

                let remoteVer = Self.extractSemver(from: tagName)
                let htmlUrl = (json["html_url"] as? String) ?? "https://github.com/tomngoac-alt/proxyan-ios/releases"
                let notes = (json["body"] as? String) ?? ""

                var ipaUrl = htmlUrl
                if let assets = json["assets"] as? [[String: Any]] {
                    if let ipaAsset = assets.first(where: { (($0["name"] as? String) ?? "").lowercased().hasSuffix(".ipa") }),
                       let dl = ipaAsset["browser_download_url"] as? String {
                        ipaUrl = dl
                    }
                }

                if Self.isNewer(remote: remoteVer, current: self.currentVersion) {
                    self.availableUpdate = AppUpdateInfo(
                        version: remoteVer,
                        tagName: tagName,
                        releaseNotes: notes,
                        ipaDownloadUrl: ipaUrl,
                        releasePageUrl: htmlUrl
                    )
                    self.statusText = "Có phiên bản mới v\(remoteVer)!"
                } else {
                    self.availableUpdate = nil
                    if !silent {
                        self.statusText = "✓ Bạn đang dùng bản mới nhất (v\(self.currentVersion))"
                    }
                }
            }
        }.resume()
    }

    /// Opens TrollStore directly (`apple-magnifier://install?url=...`) or falls back to Safari `.ipa` download.
    func installWithTrollStore(_ info: AppUpdateInfo) {
        let encoded = info.ipaDownloadUrl.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed) ?? info.ipaDownloadUrl
        if let tsUrl = URL(string: "apple-magnifier://install?url=\(encoded)") {
            UIApplication.shared.open(tsUrl, options: [:]) { success in
                DispatchQueue.main.async {
                    if success {
                        self.actionMessage = "Đang mở TrollStore để cài v\(info.version)..."
                    } else {
                        self.actionMessage = "Không tìm thấy TrollStore — chuyển sang Safari tải .ipa"
                        self.downloadInSafari(info)
                    }
                }
            }
        } else {
            downloadInSafari(info)
        }
    }

    func downloadInSafari(_ info: AppUpdateInfo) {
        if let url = URL(string: info.ipaDownloadUrl) {
            UIApplication.shared.open(url)
        } else if let page = URL(string: info.releasePageUrl) {
            UIApplication.shared.open(page)
        }
    }

    func openReleasePage(_ info: AppUpdateInfo) {
        if let page = URL(string: info.releasePageUrl) {
            UIApplication.shared.open(page)
        }
    }

    private static func extractSemver(from tag: String) -> String {
        let clean = tag.lowercased().replacingOccurrences(of: "v", with: "")
        let parts = clean.split(separator: "-").first.map(String.init) ?? clean
        return parts
    }

    private static func isNewer(remote: String, current: String) -> Bool {
        let rParts = remote.split(separator: ".").compactMap { Int($0) }
        let cParts = current.split(separator: ".").compactMap { Int($0) }
        guard !rParts.isEmpty else { return false }
        let count = max(rParts.count, cParts.count)
        for i in 0..<count {
            let rv = i < rParts.count ? rParts[i] : 0
            let cv = i < cParts.count ? cParts[i] : 0
            if rv != cv { return rv > cv }
        }
        return false
    }
}
