// mCLOUD — interrogateur de l'API rc des montages : état de synchronisation par compte, sans jamais conclure « synchronisé » à l'aveugle.
import AppKit
import Foundation

struct LiveSync: Equatable {
    var vfs: VfsStats?; var core: CoreStats?; var queue: [QueueItem]; var misses: Int
    var state: SyncState { SyncRules.state(vfs: vfs, speed: core?.speed ?? 0, misses: misses) }
}

@MainActor
final class SyncStatus: ObservableObject {
    static let shared = SyncStatus()
    @Published private(set) var live: [UUID: LiveSync] = [:]
    let ledger = UnsentLedger(defaults: .standard)
    private var endpoints: [UUID: RcEndpoint] = [:]
    private var lastUnsent: [UUID: Int] = [:]   // dernier nombre connu d'envois + échecs, conservé après unregister
    private var generations: [UUID: Int] = [:]  // identité de l'enregistrement : change à chaque (re)montage
    private var nextGeneration = 0
    private var loop: Task<Void, Never>?

    /// Boucle d'interrogation : 2 s si la fenêtre principale est visible ou si un compte n'est pas synchronisé, 10 s sinon.
    func start() {
        guard loop == nil else { return }
        loop = Task { @MainActor in
            while !Task.isCancelled {
                for id in Array(self.endpoints.keys) { await self.refresh(id) }
                let visible = NSApp.windows.contains { $0.isVisible && $0.title == "mCLOUD" }
                let busy = self.live.values.contains { $0.state != .synced }
                try? await Task.sleep(nanoseconds: (visible || busy ? 2 : 10) * 1_000_000_000)
            }
        }
    }

    func register(_ id: UUID, _ ep: RcEndpoint) {
        endpoints[id] = ep
        nextGeneration += 1; generations[id] = nextGeneration
        live[id] = LiveSync(vfs: nil, core: nil, queue: [], misses: 0)
        Task { await refresh(id) }
    }

    func unregister(_ id: UUID) { endpoints[id] = nil; live[id] = nil; generations[id] = nil }

    /// Change à chaque montage : les numéros de la file rclone repartent de 1 après un remontage.
    func generation(_ id: UUID) -> Int? { generations[id] }

    /// Interrogation immédiate : vfs/stats et core/stats (téléchargements compris) toujours, vfs/queue seulement s'il reste des envois.
    @discardableResult
    func refresh(_ id: UUID) async -> Bool {
        guard let ep = endpoints[id] else { return false }
        let v = await RcClient.vfsStats(ep)
        var core: CoreStats?; var queue: [QueueItem] = []
        if v != nil { core = await RcClient.coreStats(ep) }
        if let v, SyncRules.pending(v) > 0 { queue = await RcClient.queue(ep) ?? [] }
        guard endpoints[id] == ep, var l = live[id] else { return false }   // compte retiré ou remonté entre-temps : réponse ignorée
        if let v { l.vfs = v; l.core = core; l.queue = queue; l.misses = 0; lastUnsent[id] = SyncRules.pending(v) + v.errored } else { l.misses += 1 }
        if live[id] != l { live[id] = l }   // pas de redessin quand rien n'a changé
        if l.state == .synced { ledger.clear(id) }
        return v != nil
    }

    func lastKnownUnsent(_ id: UUID) -> Int { lastUnsent[id] ?? 0 }

    func expedite(_ id: UUID) async {
        guard let ep = endpoints[id] else { return }
        _ = await RcClient.expedite(ep)
        await refresh(id)
    }

    /// Avance un seul élément de la file (sans relecture : l'appelant interroge ensuite).
    func expedite(_ id: UUID, item: Int64) async {
        guard let ep = endpoints[id] else { return }
        _ = await RcClient.expedite(ep, item: item)
    }

    /// Dernière interrogation avant l'arrêt, puis retrait du compte. `last` = nil si cet ultime appel a échoué (une lecture plus ancienne ne compte pas).
    func finish(_ id: UUID) async -> (last: VfsStats?, misses: Int) {
        let ok = await refresh(id)
        let l = live[id]
        unregister(id)
        return (ok ? l?.vfs : nil, l?.misses ?? 0)
    }

    /// nil = arrêté proprement (absent de la barre).
    func state(_ a: Account) -> SyncState? {
        if let l = live[a.id] { return l.state }
        if Mounter.shared.isWanted(a.id) {
            switch Mounter.shared.state(a) { case .starting, .healing, .error: return .unknown; default: break }
        }
        let n = ledger.count(a.id)
        return n > 0 ? .unsentKept(n) : nil
    }

    var states: [SyncState] { Store.shared.accounts.compactMap { state($0) } }
    var globalSafe: Bool { SyncRules.globalSafe(states) }
    var hasPendingWork: Bool {
        live.values.contains { l in l.vfs.map { SyncRules.pending($0) > 0 || $0.errored > 0 } ?? false }
    }
}
