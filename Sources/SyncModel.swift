// mCLOUD — état de synchronisation : décodage des réponses rclone (rc) et règles de décision, sans interface.
import Foundation

private func int64(_ v: Any?) -> Int64 { (v as? NSNumber)?.int64Value ?? 0 }
private func object(_ data: Data) -> [String: Any]? { try? JSONSerialization.jsonObject(with: data) as? [String: Any] }

/// Réponse vfs/stats (objet "diskCache").
struct VfsStats: Equatable {
    var queued: Int; var inProgress: Int; var errored: Int
    var bytesUsed: Int64; var files: Int; var outOfSpace: Bool
    static func parse(_ data: Data) -> VfsStats? {
        // compteurs d'envoi obligatoires : un JSON changé ne doit jamais se lire « 0 en attente » (vidage du cache)
        guard let c = object(data)?["diskCache"] as? [String: Any], let q = c["uploadsQueued"] as? NSNumber,
              let p = c["uploadsInProgress"] as? NSNumber, let e = c["erroredFiles"] as? NSNumber else { return nil }
        return VfsStats(queued: q.intValue, inProgress: p.intValue, errored: e.intValue, bytesUsed: int64(c["bytesUsed"]),
                        files: Int(int64(c["files"])), outOfSpace: c["outOfSpace"] as? Bool ?? false)
    }
}

struct Transfer: Equatable { var name: String; var percentage: Int; var size: Int64 }

/// Réponse core/stats ("transferring" absent = vide).
struct CoreStats: Equatable {
    var speed: Double; var transferring: [Transfer]
    static func parse(_ data: Data) -> CoreStats? {
        guard let o = object(data), let speed = (o["speed"] as? NSNumber)?.doubleValue else { return nil }
        let t = (o["transferring"] as? [[String: Any]] ?? []).map {
            Transfer(name: $0["name"] as? String ?? "", percentage: Int(int64($0["percentage"])), size: int64($0["size"]))
        }
        return CoreStats(speed: speed, transferring: t)
    }
}

/// Réponse vfs/queue (tableau "queue").
struct QueueItem: Equatable {
    var id: Int64; var name: String; var uploading: Bool
    static func parseList(_ data: Data) -> [QueueItem]? {
        guard let q = object(data)?["queue"] as? [[String: Any]] else { return nil }
        return q.map { QueueItem(id: int64($0["id"]), name: $0["name"] as? String ?? "", uploading: $0["uploading"] as? Bool ?? false) }
    }
}

enum SyncState: Equatable {
    case synced
    case uploading(pending: Int, speed: Double)
    case attention(failed: Int, outOfSpace: Bool)
    case unknown
    case unsentKept(Int)            // fichiers non envoyés conservés dans le cache (arrêt forcé)
    var isSafe: Bool { self == .synced }
}

enum WaitOutcome: Equatable { case done, waiting, blocked, timedOut }

enum SyncRules {
    static let maxMisses = 2
    static let systemQuitLimit: TimeInterval = 30

    static func pending(_ v: VfsStats) -> Int { v.queued + v.inProgress }

    /// Fichiers non envoyés d'un compte, pour avertir avant suppression : file + échecs si monté, n si conservés, 1 si inconnu.
    static func unsentCount(state: SyncState?, vfs: VfsStats?) -> Int {
        if let v = vfs, state != .unknown { return pending(v) + v.errored }
        switch state {
        case .unsentKept(let n)?: return n
        case .unknown?: return 1
        default: return 0
        }
    }

    /// Inconnu si rc n'a jamais répondu ou trop d'échecs de suite ; l'échec prime sur l'envoi.
    static func state(vfs: VfsStats?, speed: Double, misses: Int) -> SyncState {
        guard let v = vfs, misses <= maxMisses else { return .unknown }
        if v.errored > 0 || v.outOfSpace { return .attention(failed: v.errored, outOfSpace: v.outOfSpace) }
        let p = pending(v)
        return p > 0 ? .uploading(pending: p, speed: speed) : .synced
    }

    static func globalSafe(_ states: [SyncState]) -> Bool { states.allSatisfy { $0.isSafe } }

    /// Vider le cache seulement si on sait qu'il ne contient rien d'à envoyer.
    static func shouldPurge(last: VfsStats?, misses: Int) -> Bool {
        guard let v = last, misses <= maxMisses else { return false }
        return pending(v) == 0 && v.errored == 0
    }

    /// Décision à l'arrêt d'un compte : vider le cache, et/ou noter n fichiers non envoyés conservés.
    /// `last` = lecture faite par l'ultime appel rc seulement (nil si cet appel a échoué ou si rclone était déjà tombé).
    static func closeDecision(last: VfsStats?, lastKnown: Int, cacheHasFiles: Bool) -> (purge: Bool, mark: Int?) {
        if let v = last {
            return shouldPurge(last: v, misses: 0) ? (true, nil) : (false, max(1, pending(v) + v.errored))
        }
        return cacheHasFiles ? (false, max(1, lastKnown)) : (false, nil)
    }

    static func waitStep(_ states: [SyncState], elapsed: TimeInterval, limit: TimeInterval?) -> WaitOutcome {
        if globalSafe(states) { return .done }
        if let l = limit, elapsed >= l { return .timedOut }
        if states.contains(where: { if case .attention = $0 { return true } else { return false } }) { return .blocked }
        return .waiting
    }
}

enum QuitKind: Equatable {
    case user, system
    static let reasonKeyword: UInt32 = 0x7768793F      // kAEQuitReason, 'why?'
    private static let systemReasons: Set<UInt32> = Set(["logo", "rlgo", "rrst", "rest", "shut", "rsdn"].map {
        $0.utf8.reduce(0) { $0 << 8 | UInt32($1) }
    })
    static func from(reason: UInt32?) -> QuitKind {
        guard let r = reason else { return .user }
        return systemReasons.contains(r) ? .system : .user
    }
}

/// Nombre de fichiers non envoyés conservés par compte (persiste entre deux lancements).
struct UnsentLedger {
    let defaults: UserDefaults
    private func key(_ id: UUID) -> String { "unsent.\(id.uuidString)" }
    func count(_ id: UUID) -> Int { defaults.integer(forKey: key(id)) }
    func set(_ id: UUID, _ n: Int) { defaults.set(n, forKey: key(id)) }
    func clear(_ id: UUID) { defaults.removeObject(forKey: key(id)) }
}

/// Cache rclone d'un compte : `<cache>/vfs/<remote>/…` et `<cache>/vfsMeta/<remote>/…` (relevé sur rclone 1.76.1).
/// Changer de nom de remote (réautorisation) sans déplacer ces dossiers laisserait les non envoyés orphelins.
enum CacheMigration {
    static func moves(cache: URL, from old: String, to new: String) -> [(from: URL, to: URL)] {
        ["vfs", "vfsMeta"].map { (cache.appendingPathComponent($0).appendingPathComponent(old), cache.appendingPathComponent($0).appendingPathComponent(new)) }
    }

    /// Déplace le cache de `old` vers `new` (rclone arrêté) ; fusionne si `new` existe déjà, la version de `old` l'emporte.
    static func migrate(cache: URL, from old: String, to new: String) throws {
        guard old != new else { return }
        for m in moves(cache: cache, from: old, to: new) where FileManager.default.fileExists(atPath: m.from.path) {
            try merge(m.from, into: m.to)
        }
    }

    static func merge(_ src: URL, into dst: URL) throws {
        let fm = FileManager.default
        var dstDir: ObjCBool = false, srcDir: ObjCBool = false
        guard fm.fileExists(atPath: dst.path, isDirectory: &dstDir) else {
            try fm.createDirectory(at: dst.deletingLastPathComponent(), withIntermediateDirectories: true)
            try fm.moveItem(at: src, to: dst); return
        }
        _ = fm.fileExists(atPath: src.path, isDirectory: &srcDir)
        if dstDir.boolValue && srcDir.boolValue {
            for c in try fm.contentsOfDirectory(atPath: src.path) {
                try merge(src.appendingPathComponent(c), into: dst.appendingPathComponent(c))
            }
            try fm.removeItem(at: src)
        } else {
            try fm.removeItem(at: dst); try fm.moveItem(at: src, to: dst)
        }
    }
}
