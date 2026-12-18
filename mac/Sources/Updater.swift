import AppKit
import Security

/// Keeps Harf up to date from its GitHub releases. Once a day (unless switched off) it asks GitHub for the latest
/// release; nothing about the person or what they type is sent. When there is a newer one and the person agrees,
/// it downloads the .dmg, checks that the Harf in it is signed by the same developer as this one and notarized by
/// Apple, puts it in place of this one and opens it.
final class Updater: ObservableObject {
    struct Release {
        let version: String
        let page: URL
        let dmg: URL
    }

    enum Status: Equatable {
        case idle, checking, upToDate, failed
        case available(String)
        case downloading(String, Int)
    }

    @Published private(set) var status: Status = .idle
    @Published var checksAutomatically: Bool {
        didSet { defaults.set(checksAutomatically, forKey: "checkForUpdates") }
    }
    /// Asks whether to install `release`; Harf shows the alert.
    var onAvailable: ((Release) -> Void)?
    var onFailed: ((Error, Release?) -> Void)?

    private(set) var release: Release?
    private let defaults = UserDefaults.standard
    private var timer: Timer?
    static let downloads = URL(string: "https://github.com/abdulbosit/harf/releases/latest")!

    var version: String { Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "0" }

    init() {
        checksAutomatically = UserDefaults.standard.object(forKey: "checkForUpdates") as? Bool ?? true
    }

    /// Checks a minute after launch, then once a day.
    func start() {
        timer = Timer.scheduledTimer(withTimeInterval: 60, repeats: false) { [weak self] _ in
            self?.checkIfDue()
            self?.timer = Timer.scheduledTimer(withTimeInterval: 60 * 60, repeats: true) { _ in self?.checkIfDue() }
        }
    }

    private func checkIfDue() {
        let last = defaults.object(forKey: "lastUpdateCheck") as? Date ?? .distantPast
        guard checksAutomatically, Date().timeIntervalSince(last) > 24 * 60 * 60 else { return }
        check(byHand: false)
    }

    /// By hand, the result is shown even when there is nothing new; automatically, a version is offered once.
    /// GitHub's page for the latest release redirects to that release's tag: one small request, which isn't counted
    /// against GitHub's API limit (60 an hour per address, quickly used up behind a carrier's shared address).
    func check(byHand: Bool) {
        guard status != .checking, !isDownloading else { return }
        status = .checking
        var request = URLRequest(url: Self.downloads)
        request.httpMethod = "HEAD"
        request.setValue("Harf/\(version)", forHTTPHeaderField: "User-Agent")
        URLSession.shared.dataTask(with: request) { [weak self] _, response, error in
            DispatchQueue.main.async { self?.checked(response, error, byHand: byHand) }
        }.resume()
    }

    private var isDownloading: Bool {
        if case .downloading = status { return true }
        return false
    }

    private func checked(_ response: URLResponse?, _ error: Error?, byHand: Bool) {
        // …/releases/tag/v0.3.0: the release page, and the version.
        guard let page = response?.url, (response as? HTTPURLResponse)?.statusCode == 200,
              page.deletingLastPathComponent().lastPathComponent == "tag" else {
            status = .failed
            if byHand { onFailed?(error ?? UpdateError.unreadable, nil) }
            return
        }
        defaults.set(Date(), forKey: "lastUpdateCheck")
        let tag = page.lastPathComponent
        let newest = tag.hasPrefix("v") ? String(tag.dropFirst()) : tag
        guard Self.isNewer(newest, than: version) else {
            release = nil
            status = .upToDate
            return
        }
        // build.sh names the disk image Harf-<version>.dmg.
        let dmg = URL(string: "https://github.com/abdulbosit/harf/releases/download/\(tag)/Harf-\(newest).dmg")!
        let found = Release(version: newest, page: page, dmg: dmg)
        release = found
        status = .available(newest)
        // Offered once by itself; after "Later" it waits in the menu.
        if byHand || defaults.string(forKey: "offeredUpdate") != newest {
            defaults.set(newest, forKey: "offeredUpdate")
            onAvailable?(found)
        }
    }

    static func isNewer(_ a: String, than b: String) -> Bool {
        let x = a.split(separator: ".").map { Int($0) ?? 0 }, y = b.split(separator: ".").map { Int($0) ?? 0 }
        for i in 0..<max(x.count, y.count) {
            let p = i < x.count ? x[i] : 0, q = i < y.count ? y[i] : 0
            if p != q { return p > q }
        }
        return false
    }

    // MARK: Installing

    enum UpdateError: LocalizedError {
        case unreadable, noApp, notOurs, notNotarized, cannotReplace
        var errorDescription: String? {
            switch self {
            case .unreadable: return "GitHub could not be reached, or its answer could not be read."
            case .noApp: return "The download has no Harf in it."
            case .notOurs: return "The downloaded Harf is not signed by the same developer as this one."
            case .notNotarized: return "Apple has not notarized the downloaded Harf."
            case .cannotReplace: return "Harf can't replace itself in its folder."
            }
        }
    }

    private var download: URLSessionDownloadTask?
    private var progress: NSKeyValueObservation?

    func install(_ release: Release) {
        guard !isDownloading else { return }
        status = .downloading(release.version, 0)
        let task = URLSession.shared.downloadTask(with: release.dmg) { [weak self] file, _, error in
            // The file is gone when this returns: keep it.
            var kept: URL?
            if let file {
                let copy = FileManager.default.temporaryDirectory.appendingPathComponent("Harf-\(release.version)-\(UUID().uuidString).dmg")
                if (try? FileManager.default.moveItem(at: file, to: copy)) != nil { kept = copy }
            }
            DispatchQueue.main.async {
                guard let self else { return }
                self.progress = nil
                guard let kept else {
                    self.failed(error ?? UpdateError.unreadable, release)
                    return
                }
                DispatchQueue.global(qos: .userInitiated).async {
                    let result = Result { try self.replaceApp(Bundle.main.bundleURL, with: kept) }
                    DispatchQueue.main.async {
                        switch result {
                        case .success: self.relaunch()
                        case let .failure(error): self.failed(error, release)
                        }
                    }
                }
            }
        }
        progress = task.progress.observe(\.fractionCompleted) { [weak self] progress, _ in
            DispatchQueue.main.async { self?.status = .downloading(release.version, Int(progress.fractionCompleted * 100)) }
        }
        download = task
        task.resume()
    }

    private func failed(_ error: Error, _ release: Release) {
        status = .available(release.version)
        onFailed?(error, release)
    }

    /// Off the main thread: mounts the .dmg, checks the Harf in it and puts it in place of `current`.
    func replaceApp(_ current: URL, with dmg: URL) throws {
        let mount = FileManager.default.temporaryDirectory.appendingPathComponent("Harf-update-\(UUID().uuidString)")
        defer {
            run("/usr/bin/hdiutil", ["detach", "-quiet", "-force", mount.path])
            try? FileManager.default.removeItem(at: dmg)
            try? FileManager.default.removeItem(at: mount)
        }
        guard run("/usr/bin/hdiutil", ["attach", "-nobrowse", "-readonly", "-noautoopen", "-mountpoint", mount.path, dmg.path]) else {
            throw UpdateError.unreadable
        }
        let newApp = mount.appendingPathComponent("Harf.app")
        guard FileManager.default.fileExists(atPath: newApp.path) else { throw UpdateError.noApp }
        guard Self.signedLikeThisApp(newApp) else { throw UpdateError.notOurs }
        guard run("/usr/sbin/spctl", ["--assess", "--type", "execute", newApp.path]) else { throw UpdateError.notNotarized }

        let folder = current.deletingLastPathComponent()
        guard FileManager.default.isWritableFile(atPath: folder.path) else { throw UpdateError.cannotReplace }
        let staged = folder.appendingPathComponent(".Harf-\(UUID().uuidString).app")
        guard run("/usr/bin/ditto", [newApp.path, staged.path]) else { throw UpdateError.cannotReplace }
        do {
            _ = try FileManager.default.replaceItemAt(current, withItemAt: staged)
        } catch {
            try? FileManager.default.removeItem(at: staged)
            throw error
        }
    }

    /// True when `app` meets this Harf's own designated requirement: the same identifier and developer team.
    /// A build signed without a Developer ID has no such requirement to meet, so it never updates itself.
    static func signedLikeThisApp(_ app: URL) -> Bool {
        var me: SecCode?
        var mine: SecStaticCode?
        var requirement: SecRequirement?
        var other: SecStaticCode?
        guard SecCodeCopySelf([], &me) == errSecSuccess, let me,
              SecCodeCopyStaticCode(me, [], &mine) == errSecSuccess, let mine,
              SecCodeCopyDesignatedRequirement(mine, [], &requirement) == errSecSuccess, let requirement,
              SecStaticCodeCreateWithPath(app as CFURL, [], &other) == errSecSuccess, let other else { return false }
        var text: CFString?
        SecRequirementCopyString(requirement, [], &text)
        guard (text as String?)?.contains("certificate leaf[subject.OU]") == true else { return false }
        return SecStaticCodeCheckValidity(other, SecCSFlags(rawValue: kSecCSCheckAllArchitectures), requirement) == errSecSuccess
    }

    @discardableResult
    private func run(_ tool: String, _ arguments: [String]) -> Bool {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: tool)
        process.arguments = arguments
        process.standardOutput = FileHandle.nullDevice
        process.standardError = FileHandle.nullDevice
        guard (try? process.run()) != nil else { return false }
        process.waitUntilExit()
        return process.terminationStatus == 0
    }

    /// Opens the new Harf once this one has quit.
    private func relaunch() {
        let path = Bundle.main.bundleURL.path
        let opener = Process()
        opener.executableURL = URL(fileURLWithPath: "/bin/sh")
        opener.arguments = ["-c", "while kill -0 \(getpid()) 2>/dev/null; do sleep 0.2; done; /usr/bin/open \"$0\"", path]
        try? opener.run()
        NSApp.terminate(nil)
    }
}
