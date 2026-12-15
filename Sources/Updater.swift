// mCLOUD — mise à jour depuis les releases GitHub : recherche, téléchargement, vérification de la signature, remplacement.
import Foundation
import SwiftUI

@MainActor
final class Updater: ObservableObject {
    static let shared = Updater()

    enum State: Equatable {
        case idle
        case checking
        case upToDate
        case available(version: String)
        case downloading
        case failed(String)
    }

    static let repo = "starbudweiser/mCLOUD"
    static let teamID = "35KLMK53PN"                   // seule signature acceptée pour une mise à jour
    private let interval: TimeInterval = 24 * 3600

    /// Vrai pendant un démarrage / une reconnexion ou des envois : l'installation automatique attend leur fin.
    var isBusy: () -> Bool = { false }
    /// Démarrage / reconnexion seulement : l'installation manuelle passe outre les envois (la sortie les attend).
    var isMountBusy: () -> Bool = { false }
    /// Dossier de travail dont le swap.sh attend la sortie certaine, et version qu'il installe.
    private var pendingSwap: (work: URL, version: String)?
    private var timer: Timer?

    @Published private(set) var state: State = .idle
    private var assetURL: URL?
    private var checking = false

    var currentVersion: String { Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "0" }
    var autoUpdate: Bool { UserDefaults.standard.object(forKey: "autoUpdate") as? Bool ?? true }

    /// Démarre la surveillance : une recherche par jour, vérifiée toutes les 10 minutes.
    func start(busy: @escaping () -> Bool, mountBusy: @escaping () -> Bool) {
        isBusy = busy; isMountBusy = mountBusy
        guard timer == nil else { return }
        let t = Timer(timeInterval: 600, repeats: true) { _ in Task { @MainActor in Updater.shared.tick(busy: Updater.shared.isBusy()) } }
        t.tolerance = 120
        RunLoop.main.add(t, forMode: .common)
        timer = t
        tick(busy: busy())
    }

    /// Appelé par le planificateur : une recherche par jour, et installation automatique dès qu'aucune sauvegarde ne tourne.
    func tick(busy: Bool) {
        let last = UserDefaults.standard.object(forKey: "updateLastCheck") as? Date ?? .distantPast
        if state == .idle || state == .upToDate, Date().timeIntervalSince(last) > interval, autoUpdate {
            Task { await check() }
        }
        if autoUpdate, !busy, case .available = state { Task { await install() } }
    }

    func check() async {
        guard !checking, state != .downloading else { return }
        checking = true; state = .checking
        defer { checking = false }
        do {
            var req = URLRequest(url: URL(string: "https://api.github.com/repos/\(Self.repo)/releases/latest")!)
            req.setValue("application/vnd.github+json", forHTTPHeaderField: "Accept")
            req.timeoutInterval = 20
            let (data, resp) = try await URLSession.shared.data(for: req)
            guard (resp as? HTTPURLResponse)?.statusCode == 200,
                  let json = try JSONSerialization.jsonObject(with: data) as? [String: Any],
                  let tag = json["tag_name"] as? String else { throw UpdateError.noRelease }
            UserDefaults.standard.set(Date(), forKey: "updateLastCheck")
            let assets = json["assets"] as? [[String: Any]] ?? []
            let zip = assets.first { ($0["name"] as? String)?.hasSuffix(".zip") == true }
            guard VersionCompare.isNewer(tag, than: currentVersion) else { state = .upToDate; return }
            guard let s = zip?["browser_download_url"] as? String, let url = URL(string: s) else { throw UpdateError.noRelease }
            assetURL = url
            state = .available(version: tag.trimmingCharacters(in: CharacterSet(charactersIn: "vV")))
        } catch {
            state = .failed(error.localizedDescription)
        }
    }

    /// Télécharge la nouvelle version, vérifie sa signature, puis remplace l'appli et la relance.
    /// `manual` : bouton Installer, seuls démarrage et reconnexion l'empêchent (les envois sont attendus à la sortie).
    func install(manual: Bool = false) async {
        guard case .available(let version) = state, let url = assetURL else { return }
        let busy = manual ? isMountBusy : isBusy
        guard !busy() else { return }              // jamais pendant un traitement en cours
        state = .downloading
        do {
            let work = FileManager.default.temporaryDirectory.appendingPathComponent("mCLOUD-update-\(UUID().uuidString)")
            try FileManager.default.createDirectory(at: work, withIntermediateDirectories: true)
            let (tmp, resp) = try await URLSession.shared.download(from: url)
            guard (resp as? HTTPURLResponse)?.statusCode == 200 else { throw UpdateError.download }
            let zip = work.appendingPathComponent("update.zip")
            try FileManager.default.moveItem(at: tmp, to: zip)
            let out = work.appendingPathComponent("out")
            try await Self.run("/usr/bin/ditto", ["-x", "-k", zip.path, out.path])
            let app = out.appendingPathComponent("mCLOUD.app")
            try await Self.verify(app)
            guard !busy() else { state = .available(version: version); return }   // un traitement a démarré entre-temps
            try swapAndRelaunch(new: app, work: work, version: version)
        } catch {
            state = .failed(error.localizedDescription)
        }
    }

    enum UpdateError: LocalizedError {
        case noRelease, download, badSignature, badVersion
        var errorDescription: String? {
            switch self {
            case .noRelease: return L("upd.err.none")
            case .download: return L("upd.err.download")
            case .badSignature: return L("upd.err.signature")
            case .badVersion: return L("upd.err.version")
            }
        }
    }

    /// La nouvelle appli doit être valide, signée par la même équipe et plus récente.
    private static func verify(_ app: URL) async throws {
        try await run("/usr/bin/codesign", ["--verify", "--deep", "--strict", app.path])
        let info = try await run("/usr/bin/codesign", ["-dv", "--verbose=2", app.path])
        guard info.contains("TeamIdentifier=\(teamID)") else { throw UpdateError.badSignature }
        guard let plist = NSDictionary(contentsOf: app.appendingPathComponent("Contents/Info.plist")),
              plist["CFBundleIdentifier"] as? String == Bundle.main.bundleIdentifier,
              let v = plist["CFBundleShortVersionString"] as? String,
              VersionCompare.isNewer(v, than: Updater.shared.currentVersion) else { throw UpdateError.badVersion }
    }

    /// Un petit script détaché attend la fin de l'appli, remplace le paquet puis relance la nouvelle version.
    /// Écrit ici, lancé seulement à la sortie certaine (`applicationWillTerminate`) : Annuler dans le panneau ne laisse rien derrière.
    private func swapAndRelaunch(new: URL, work: URL, version: String) throws {
        let target = Bundle.main.bundlePath
        let script = work.appendingPathComponent("swap.sh")
        let body = """
        #!/bin/sh
        while kill -0 \(ProcessInfo.processInfo.processIdentifier) 2>/dev/null; do sleep 0.3; done
        rm -rf "\(target)" && /usr/bin/ditto "\(new.path)" "\(target)" && /usr/bin/open -g "\(target)"
        rm -rf "\(work.path)"
        """
        try body.write(to: script, atomically: true, encoding: .utf8)
        pendingSwap = (work, version)
        NSApp.terminate(nil)
        // terminate() peut rester sans effet derrière une fenêtre modale. Sortie en cours (attente, démontage) : elle décide.
        // Sinon, swap.sh est lancé avec exit(0) ou oublié, jamais laissé en attente (panneau ouvert ou envois restants).
        DispatchQueue.main.asyncAfter(deadline: .now() + 1) {
            MainActor.assumeIsolated {
                guard !AppDelegate.quitting, Updater.shared.pendingSwap != nil else { return }
                if SyncWait.isShowing || SyncStatus.shared.hasPendingWork { Updater.shared.cancelPendingSwap(); return }
                Updater.shared.launchPendingSwap()
                exit(0)
            }
        }
    }

    /// Lance le swap.sh préparé, s'il y en a un.
    func launchPendingSwap() {
        guard let p = pendingSwap else { return }
        pendingSwap = nil
        let proc = Process()
        proc.executableURL = URL(fileURLWithPath: "/bin/sh")
        proc.arguments = [p.work.appendingPathComponent("swap.sh").path]
        proc.standardOutput = FileHandle.nullDevice; proc.standardError = FileHandle.nullDevice
        try? proc.run()
    }

    /// Oublie le swap.sh préparé et supprime son dossier de travail ; la mise à jour reste proposée.
    func cancelPendingSwap() {
        guard let p = pendingSwap else { return }
        pendingSwap = nil
        try? FileManager.default.removeItem(at: p.work)
        if state == .downloading { state = .available(version: p.version) }
    }

    @discardableResult
    private static func run(_ exe: String, _ args: [String]) async throws -> String {
        try await withCheckedThrowingContinuation { cont in
            DispatchQueue.global().async {
                let p = Process(), pipe = Pipe()
                p.executableURL = URL(fileURLWithPath: exe); p.arguments = args
                p.standardOutput = pipe; p.standardError = pipe
                do { try p.run() } catch { cont.resume(throwing: error); return }
                let data = pipe.fileHandleForReading.readDataToEndOfFile()
                p.waitUntilExit()
                let text = String(decoding: data, as: UTF8.self)
                if p.terminationStatus == 0 { cont.resume(returning: text) }
                else { cont.resume(throwing: exe.hasSuffix("codesign") ? UpdateError.badSignature : UpdateError.download) }
            }
        }
    }
}
