import AppKit
import Foundation

/// Checks GitHub Releases for newer versions and performs one-click in-app self-updates.
final class Updater: NSObject, ObservableObject, URLSessionDownloadDelegate {
    static let shared = Updater()
    static let repo = "Max-Reisinger/cat-cursor"
    static let latestAPI = URL(string: "https://api.github.com/repos/\(repo)/releases/latest")!
    static let fallbackDownload = URL(string: "https://github.com/\(repo)/releases/latest/download/Cat-Cursor-Mac.zip")!
    static let releasesPage = URL(string: "https://github.com/\(repo)/releases")!
    static let allowedHosts: Set<String> = ["github.com", "objects.githubusercontent.com", "release-assets.githubusercontent.com", "codeload.github.com"]

    struct Release: Equatable {
        let tag: String
        let version: String
        let notes: String
        let downloadURL: URL
        let pageURL: URL
    }

    enum State: Equatable {
        case idle
        case checking
        case upToDate
        case available(Release)
        case downloading(Double)
        case installing
        case failed(String)
    }

    @Published var state: State = .idle
    @Published var lastChecked: Date?

    private let skipKey = "updater.skippedTag"
    private var timer: Timer?
    private var promptedTags = Set<String>()
    private var activeRelease: Release?
    private var downloadSession: URLSession?
    private var downloadTask: URLSessionDownloadTask?

    static var currentVersion: String {
        (Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String) ?? "1.6"
    }

    var availableRelease: Release? {
        if case .available(let r) = state { return r }
        return nil
    }

    /// Compares semantic versions like "v1.6" vs "1.5.2".
    static func isNewer(_ remote: String, than current: String) -> Bool {
        func parts(_ s: String) -> [Int] {
            let clean = s.trimmingCharacters(in: .whitespacesAndNewlines)
                .replacingOccurrences(of: "^[vV]", with: "", options: .regularExpression)
            let base = clean.split(separator: "-", maxSplits: 1).first.map(String.init) ?? clean
            return base.split(separator: ".").map { Int($0) ?? 0 }
        }
        let a = parts(remote), b = parts(current), n = max(a.count, b.count)
        guard !a.isEmpty else { return false }
        for i in 0..<n {
            let av = i < a.count ? a[i] : 0
            let bv = i < b.count ? b[i] : 0
            if av != bv { return av > bv }
        }
        return false
    }

    static func isTrustedURL(_ url: URL) -> Bool {
        guard url.scheme == "https", let host = url.host?.lowercased() else { return false }
        return allowedHosts.contains(host) || host.hasSuffix(".githubusercontent.com")
    }

    func startBackgroundChecks() {
        guard ProcessInfo.processInfo.environment["CATCURSOR_DIR"] == nil else { return }
        timer?.invalidate()
        DispatchQueue.main.asyncAfter(deadline: .now() + 4.0) { [weak self] in
            self?.check(manual: false)
        }
        timer = Timer.scheduledTimer(withTimeInterval: 6 * 3600, repeats: true) { [weak self] _ in
            self?.check(manual: false)
        }
    }

    func skip(_ tag: String) {
        UserDefaults.standard.set(tag, forKey: skipKey)
        state = .idle
    }

    func check(manual: Bool) {
        if case .downloading = state { return }
        if case .installing = state { return }
        if manual { state = .checking }

        var req = URLRequest(url: Self.latestAPI, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 10)
        req.setValue("application/vnd.github+json", forHTTPHeaderField: "Accept")
        req.setValue("CatCursor/\(Self.currentVersion)", forHTTPHeaderField: "User-Agent")

        URLSession.shared.dataTask(with: req) { [weak self] data, resp, err in
            DispatchQueue.main.async {
                guard let self else { return }
                if let err {
                    if manual { self.state = .failed(err.localizedDescription) }
                    return
                }
                guard let http = resp as? HTTPURLResponse, http.statusCode == 200,
                      let data,
                      let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
                      let tag = json["tag_name"] as? String else {
                    if manual { self.state = .failed(L("update.failed")) }
                    return
                }
                self.lastChecked = Date()
                let version = tag.hasPrefix("v") || tag.hasPrefix("V") ? String(tag.dropFirst()) : tag
                let notes = (json["body"] as? String ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
                let pageURL = (json["html_url"] as? String).flatMap(URL.init(string:)).flatMap { Self.isTrustedURL($0) ? $0 : nil } ?? Self.releasesPage

                var dlURL = Self.fallbackDownload
                if let assets = json["assets"] as? [[String: Any]] {
                    if let zip = assets.first(where: { ($0["name"] as? String)?.lowercased().hasSuffix(".zip") == true }),
                       let s = zip["browser_download_url"] as? String,
                       let u = URL(string: s), Self.isTrustedURL(u) {
                        dlURL = u
                    }
                }

                guard Self.isNewer(tag, than: Self.currentVersion) else {
                    if manual { self.state = .upToDate }
                    return
                }

                let skipped = UserDefaults.standard.string(forKey: self.skipKey)
                if !manual && skipped == tag { return }

                let rel = Release(tag: tag, version: version, notes: notes, downloadURL: dlURL, pageURL: pageURL)
                self.state = .available(rel)

                if !self.promptedTags.contains(tag) || manual {
                    self.promptedTags.insert(tag)
                    self.prompt(rel)
                }
            }
        }.resume()
    }

    private func prompt(_ rel: Release) {
        NSApp.activate(ignoringOtherApps: true)
        let alert = NSAlert()
        alert.messageText = L("update.alertTitle", ["version": "v\(rel.version)"])
        var body = L("update.alertBody", ["current": "v\(Self.currentVersion)"])
        if !rel.notes.isEmpty {
            let trimmed = rel.notes.split(separator: "\n").prefix(6).joined(separator: "\n")
            body += "\n\n" + trimmed
        }
        alert.informativeText = body
        alert.alertStyle = .informational
        alert.addButton(withTitle: L("update.now"))
        alert.addButton(withTitle: L("update.later"))
        alert.addButton(withTitle: L("update.skip"))

        let res = alert.runModal()
        if res == .alertFirstButtonReturn {
            install(rel)
        } else if res == .alertThirdButtonReturn {
            skip(rel.tag)
        }
    }

    func install(_ rel: Release) {
        guard Self.isTrustedURL(rel.downloadURL) else {
            NSWorkspace.shared.open(rel.pageURL)
            return
        }
        // Only perform in-place replacement when running from a writable .app bundle.
        let bundleURL = Bundle.main.bundleURL
        let parentPath = bundleURL.deletingLastPathComponent().path
        guard bundleURL.pathExtension == "app", FileManager.default.isWritableFile(atPath: parentPath) else {
            NSWorkspace.shared.open(rel.downloadURL)
            return
        }

        activeRelease = rel
        state = .downloading(0)
        downloadSession?.invalidateAndCancel()
        let cfg = URLSessionConfiguration.ephemeral
        cfg.timeoutIntervalForRequest = 30
        cfg.timeoutIntervalForResource = 300
        let session = URLSession(configuration: cfg, delegate: self, delegateQueue: .main)
        downloadSession = session
        var req = URLRequest(url: rel.downloadURL)
        req.setValue("CatCursor/\(Self.currentVersion)", forHTTPHeaderField: "User-Agent")
        let task = session.downloadTask(with: req)
        downloadTask = task
        task.resume()
    }

    // MARK: URLSessionDownloadDelegate

    func urlSession(_ session: URLSession, downloadTask: URLSessionDownloadTask, didWriteData bytesWritten: Int64, totalBytesWritten: Int64, totalBytesExpectedToWrite: Int64) {
        let p = totalBytesExpectedToWrite > 0 ? min(1, max(0, Double(totalBytesWritten) / Double(totalBytesExpectedToWrite))) : 0.1
        state = .downloading(p)
    }

    func urlSession(_ session: URLSession, downloadTask: URLSessionDownloadTask, didFinishDownloadingTo location: URL) {
        guard let rel = activeRelease else { return }
        if let http = downloadTask.response as? HTTPURLResponse, http.statusCode != 200 {
            state = .failed("HTTP \(http.statusCode)")
            return
        }

        let fm = FileManager.default
        let tmpDir = fm.temporaryDirectory.appendingPathComponent("catcursor-update-\(UUID().uuidString)")
        let zipURL = tmpDir.appendingPathComponent("Cat-Cursor.zip")
        do {
            try fm.createDirectory(at: tmpDir, withIntermediateDirectories: true)
            try fm.moveItem(at: location, to: zipURL)
        } catch {
            state = .failed(error.localizedDescription)
            return
        }

        state = .installing
        let targetApp = Bundle.main.bundleURL.path

        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            // Extract with ditto to preserve permissions and code signature.
            let unzip = Process()
            unzip.executableURL = URL(fileURLWithPath: "/usr/bin/ditto")
            unzip.arguments = ["-x", "-k", zipURL.path, tmpDir.path]
            do {
                try unzip.run()
                unzip.waitUntilExit()
            } catch {
                DispatchQueue.main.async { self?.state = .failed(error.localizedDescription) }
                return
            }

            let newApp = tmpDir.appendingPathComponent("Cat Cursor.app")
            let newBin = newApp.appendingPathComponent("Contents/MacOS/CatCursor")
            guard unzip.terminationStatus == 0, fm.isExecutableFile(atPath: newBin.path) else {
                DispatchQueue.main.async {
                    self?.state = .failed(L("update.failed"))
                    NSWorkspace.shared.open(rel.pageURL)
                }
                return
            }

            // Detached updater script: wait for current PID, atomically swap .app, relaunch.
            let scriptURL = tmpDir.appendingPathComponent("apply_update.sh")
            let script = """
            #!/bin/sh
            PID="$1"
            DEST="$2"
            SRC="$3"
            TMP="$4"
            i=0
            while kill -0 "$PID" 2>/dev/null && [ $i -lt 75 ]; do
                sleep 0.2
                i=$((i + 1))
            done
            rm -rf "$DEST.old"
            if mv "$DEST" "$DEST.old"; then
                if mv "$SRC" "$DEST"; then
                    rm -rf "$DEST.old"
                else
                    mv "$DEST.old" "$DEST" 2>/dev/null
                fi
            fi
            open -n "$DEST"
            rm -rf "$TMP"
            """
            do {
                try script.write(to: scriptURL, atomically: true, encoding: .utf8)
                try fm.setAttributes([.posixPermissions: 0o755], ofItemAtPath: scriptURL.path)
                let runner = Process()
                runner.executableURL = URL(fileURLWithPath: "/bin/sh")
                runner.arguments = [scriptURL.path, "\(ProcessInfo.processInfo.processIdentifier)", targetApp, newApp.path, tmpDir.path]
                try runner.run()
                DispatchQueue.main.async {
                    NSApp.terminate(nil)
                }
            } catch {
                DispatchQueue.main.async {
                    self?.state = .failed(error.localizedDescription)
                    NSWorkspace.shared.open(rel.pageURL)
                }
            }
        }
    }

    func urlSession(_ session: URLSession, task: URLSessionTask, didCompleteWithError error: Error?) {
        if let error {
            state = .failed(error.localizedDescription)
        }
    }
}
