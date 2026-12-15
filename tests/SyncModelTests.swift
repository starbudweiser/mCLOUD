// Tests de la logique pure de synchronisation.
import Foundation

func testParseVfsStats() {   // JSON relevé sur rclone 1.76.1
    let j = #"{"diskCache":{"bytesUsed":4096,"erroredFiles":1,"files":3,"outOfSpace":false,"uploadsInProgress":2,"uploadsQueued":5},"fs":"x"}"#
    check(VfsStats.parse(Data(j.utf8)) == VfsStats(queued: 5, inProgress: 2, errored: 1, bytesUsed: 4096, files: 3, outOfSpace: false), "vfs/stats")
    check(VfsStats.parse(Data("{}".utf8)) == nil, "sans diskCache → nil")
    check(VfsStats.parse(Data(#"{"diskCache":{}}"#.utf8)) == nil, "diskCache vide → nil, jamais « 0 en attente »")
    let noErr = #"{"diskCache":{"uploadsQueued":0,"uploadsInProgress":0}}"#
    check(VfsStats.parse(Data(noErr.utf8)) == nil, "erroredFiles absent → nil")
    let noQueued = #"{"diskCache":{"uploadsInProgress":0,"erroredFiles":0}}"#
    check(VfsStats.parse(Data(noQueued.utf8)) == nil, "uploadsQueued absent → nil")
    let text = #"{"diskCache":{"uploadsQueued":"0","uploadsInProgress":0,"erroredFiles":0}}"#
    check(VfsStats.parse(Data(text.utf8)) == nil, "compteur non numérique → nil")
    let minimal = #"{"diskCache":{"uploadsQueued":1,"uploadsInProgress":0,"erroredFiles":0}}"#
    check(VfsStats.parse(Data(minimal.utf8))?.queued == 1, "trois compteurs suffisent")
}
func testParseQueue() {
    let j = #"{"queue":[{"name":"f.bin","id":1,"size":3000000,"expiry":28.9,"tries":0,"delay":30,"uploading":false}]}"#
    check(QueueItem.parseList(Data(j.utf8)) == [QueueItem(id: 1, name: "f.bin", uploading: false)], "vfs/queue")
}
func testParseCoreStats() {
    let j = #"{"speed":2100000.5,"transferring":[{"name":"a.mov","percentage":42,"size":900}]}"#
    check(CoreStats.parse(Data(j.utf8)) == CoreStats(speed: 2100000.5, transferring: [Transfer(name: "a.mov", percentage: 42, size: 900)]), "core/stats")
    check(CoreStats.parse(Data(#"{"speed":0}"#.utf8))?.transferring == [], "sans transferring")
}
func testStateRules() {
    let clean = VfsStats(queued: 0, inProgress: 0, errored: 0, bytesUsed: 0, files: 0, outOfSpace: false)
    var v = clean
    check(SyncRules.state(vfs: clean, speed: 0, misses: 0) == .synced, "synchronisé")
    v.queued = 3; v.inProgress = 1
    check(SyncRules.state(vfs: v, speed: 10, misses: 0) == .uploading(pending: 4, speed: 10), "envoi")
    v.errored = 2
    check(SyncRules.state(vfs: v, speed: 10, misses: 0) == .attention(failed: 2, outOfSpace: false), "échec prioritaire")
    var full = clean; full.outOfSpace = true
    check(SyncRules.state(vfs: full, speed: 0, misses: 0) == .attention(failed: 0, outOfSpace: true), "plus d'espace")
}
func testUnknownAfterMisses() {
    let clean = VfsStats(queued: 0, inProgress: 0, errored: 0, bytesUsed: 0, files: 0, outOfSpace: false)
    check(SyncRules.state(vfs: clean, speed: 0, misses: 2) == .synced, "2 échecs : dernières valeurs")
    check(SyncRules.state(vfs: clean, speed: 0, misses: 3) == .unknown, "3 échecs : inconnu")
    check(SyncRules.state(vfs: nil, speed: 0, misses: 0) == .unknown, "jamais répondu")
    check(!SyncState.unknown.isSafe && !SyncState.unsentKept(1).isSafe && SyncState.synced.isSafe, "isSafe")
}
func testGlobalSafe() {
    check(SyncRules.globalSafe([]), "aucun compte")
    check(SyncRules.globalSafe([.synced, .synced]), "tous synchronisés")
    check(!SyncRules.globalSafe([.synced, .unknown]), "inconnu")
    check(!SyncRules.globalSafe([.synced, .unsentKept(2)]), "non envoyés conservés")
}
func testNoPurgeWithErrors() {
    let clean = VfsStats(queued: 0, inProgress: 0, errored: 0, bytesUsed: 0, files: 0, outOfSpace: false)
    var v = clean
    check(SyncRules.shouldPurge(last: clean, misses: 0), "propre : vider")
    check(!SyncRules.shouldPurge(last: nil, misses: 0), "rc muet : garder")
    check(!SyncRules.shouldPurge(last: clean, misses: 3), "trop d'échecs : garder")
    v.queued = 1; check(!SyncRules.shouldPurge(last: v, misses: 0), "en attente : garder")
    v = clean; v.errored = 1; check(!SyncRules.shouldPurge(last: v, misses: 0), "en échec : garder")
}
func testWaitSteps() {
    check(SyncRules.waitStep([.synced], elapsed: 0, limit: nil) == .done, "fini")
    check(SyncRules.waitStep([], elapsed: 0, limit: nil) == .done, "rien à attendre")
    check(SyncRules.waitStep([.uploading(pending: 1, speed: 0)], elapsed: 31, limit: 30) == .timedOut, "délai système")
    check(SyncRules.waitStep([.uploading(pending: 1, speed: 0)], elapsed: 500, limit: nil) == .waiting, "pas de délai pour l'utilisateur")
}
func testWaitBlockedOnErrors() {
    check(SyncRules.waitStep([.synced, .attention(failed: 1, outOfSpace: false)], elapsed: 0, limit: nil) == .blocked, "échec bloque")
}
func testWaitUnknownKeepsWaiting() {
    check(SyncRules.waitStep([.unknown], elapsed: 0, limit: nil) == .waiting, "inconnu : on attend, jamais fini")
}
func testQuitKind() {
    func fcc(_ s: String) -> UInt32 { s.utf8.reduce(0) { $0 << 8 | UInt32($1) } }
    for s in ["logo", "rlgo", "rrst", "rest", "shut", "rsdn"] { check(QuitKind.from(reason: fcc(s)) == .system, s) }
    check(QuitKind.from(reason: nil) == .user, "nil"); check(QuitKind.from(reason: fcc("quit")) == .user, "autre")
    check(QuitKind.reasonKeyword == fcc("why?"), "mot-clé")
}
func testLedgerPersists() {
    let suite = "mcloud.tests.\(UUID().uuidString)"
    let d = UserDefaults(suiteName: suite)!
    defer { d.removePersistentDomain(forName: suite) }
    let id = UUID()
    UnsentLedger(defaults: d).set(id, 4)
    check(UnsentLedger(defaults: d).count(id) == 4, "relu par une autre instance")
    UnsentLedger(defaults: d).clear(id)
    check(UnsentLedger(defaults: d).count(id) == 0, "effacé")
}
func testCloseDecision() {
    let clean = VfsStats(queued: 0, inProgress: 0, errored: 0, bytesUsed: 0, files: 0, outOfSpace: false)
    var v = clean; v.queued = 2; v.errored = 1
    check(SyncRules.closeDecision(last: clean, lastKnown: 0, cacheHasFiles: true) == (true, nil), "lecture propre : vider")
    check(SyncRules.closeDecision(last: v, lastKnown: 0, cacheHasFiles: true) == (false, 3), "envois : garder et noter")
    check(SyncRules.closeDecision(last: nil, lastKnown: 0, cacheHasFiles: true) == (false, 1), "sans lecture, cache plein : noter au moins 1")
    check(SyncRules.closeDecision(last: nil, lastKnown: 4, cacheHasFiles: true) == (false, 4), "sans lecture : dernier nombre connu")
    check(SyncRules.closeDecision(last: nil, lastKnown: 4, cacheHasFiles: false) == (false, nil), "sans lecture, cache vide : rien")
}
func testUnsentCount() {
    var v = VfsStats(queued: 2, inProgress: 1, errored: 1, bytesUsed: 0, files: 0, outOfSpace: false)
    check(SyncRules.unsentCount(state: .uploading(pending: 3, speed: 0), vfs: v) == 4, "file + échecs")
    v = VfsStats(queued: 0, inProgress: 0, errored: 0, bytesUsed: 0, files: 0, outOfSpace: false)
    check(SyncRules.unsentCount(state: .synced, vfs: v) == 0, "synchronisé")
    check(SyncRules.unsentCount(state: .unsentKept(5), vfs: nil) == 5, "conservés")
    check(SyncRules.unsentCount(state: .unknown, vfs: v) == 1, "inconnu : 1")
    check(SyncRules.unsentCount(state: nil, vfs: nil) == 0, "arrêté propre")
}
func testCacheMigrationPaths() {
    let c = URL(fileURLWithPath: "/c/uuid")
    let m = CacheMigration.moves(cache: c, from: "mcdrive", to: "mcdrive2")
    check(m.map(\.from.path) == ["/c/uuid/vfs/mcdrive", "/c/uuid/vfsMeta/mcdrive"], "sources vfs et vfsMeta")
    check(m.map(\.to.path) == ["/c/uuid/vfs/mcdrive2", "/c/uuid/vfsMeta/mcdrive2"], "destinations sous le nouveau nom")
}
func testCacheMigrationMerge() {
    let fm = FileManager.default
    let c = fm.temporaryDirectory.appendingPathComponent("mcloud-mig-\(UUID().uuidString)")
    defer { try? fm.removeItem(at: c) }
    func write(_ p: String, _ s: String) {
        let u = c.appendingPathComponent(p)
        try? fm.createDirectory(at: u.deletingLastPathComponent(), withIntermediateDirectories: true)
        try? Data(s.utf8).write(to: u)
    }
    func read(_ p: String) -> String? { (try? Data(contentsOf: c.appendingPathComponent(p))).map { String(decoding: $0, as: UTF8.self) } }
    write("vfs/a/d/f.txt", "new"); write("vfsMeta/a/d/f.txt", "{}"); write("vfs/b/d/f.txt", "stale"); write("vfs/b/d/g.txt", "keep")
    do { try CacheMigration.migrate(cache: c, from: "a", to: "b") } catch { check(false, "migration : \(error)") }
    check(read("vfs/b/d/f.txt") == "new", "fusion : la version de l'ancien nom l'emporte")
    check(read("vfs/b/d/g.txt") == "keep", "fusion : le reste est gardé")
    check(read("vfsMeta/b/d/f.txt") == "{}", "vfsMeta déplacé")
    check(!fm.fileExists(atPath: c.appendingPathComponent("vfs/a").path) && !fm.fileExists(atPath: c.appendingPathComponent("vfsMeta/a").path), "ancien nom vidé")
    do { try CacheMigration.migrate(cache: c, from: "absent", to: "b") } catch { check(false, "rien à déplacer : pas d'erreur") }
}
