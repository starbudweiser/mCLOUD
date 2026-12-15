// Tests de la logique pure de synchronisation.
import Foundation

func testParseVfsStats() {   // JSON relevé sur rclone 1.76.1
    let j = #"{"diskCache":{"bytesUsed":4096,"erroredFiles":1,"files":3,"outOfSpace":false,"uploadsInProgress":2,"uploadsQueued":5},"fs":"x"}"#
    check(VfsStats.parse(Data(j.utf8)) == VfsStats(queued: 5, inProgress: 2, errored: 1, bytesUsed: 4096, files: 3, outOfSpace: false), "vfs/stats")
    check(VfsStats.parse(Data("{}".utf8)) == nil, "sans diskCache → nil")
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
    let d = UserDefaults(suiteName: "mcloud.tests.\(UUID().uuidString)")!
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
