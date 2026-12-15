# Barre d'état de synchronisation et déconnexion sans risque — plan de mise en œuvre

> **Pour les agents :** sous-compétence REQUISE : superpowers:subagent-driven-development (recommandé) ou superpowers:executing-plans, tâche par tâche. Les étapes utilisent des cases (`- [ ]`) pour le suivi.

**Objectif :** afficher en direct l'état de synchronisation de chaque compte (barre en bas de fenêtre + icône de la barre des menus) et empêcher démontage, sortie, réautorisation et mise à jour de perdre des fichiers non envoyés.

**Architecture :** chaque `rclone serve webdav` démarre avec son API de contrôle (`--rc`) sur un port local protégé. Un interrogateur (`SyncStatus`) lit `vfs/stats`, `core/stats` et `vfs/queue` et publie un `SyncState` par compte. Toute la logique de décision (déduction de l'état, vidage du cache, attente, type de sortie) est pure, dans `SyncModel.swift`, testée par un petit exécutable de tests. Un panneau d'attente unique (`SyncWait`) sert au démontage, à la sortie et à la réautorisation.

**Technologies :** Swift 5 (swiftc, sans Xcode), SwiftUI + AppKit, `URLSession`, rclone 1.76.1 embarqué, système de design Socle.

**Conception :** [docs/superpowers/specs/2026-12-15-sync-status-bar-design.md](../specs/2026-12-15-sync-status-bar-design.md) — à lire avec ce plan.

## Contraintes globales

- macOS 14+, `-swift-version 5`, `-parse-as-library`, compilation par `swiftc` (voir `build_app.sh`). Aucune nouvelle dépendance.
- Avec les Command Line Tools de macOS 27.3, compiler l'appli avec `SDKROOT=/Library/Developer/CommandLineTools/SDKs/MacOSX26.5.sdk` (greffon de la macro `@State` absent du SDK 27.3). Les tests (Foundation seule) compilent avec le SDK par défaut.
- Point d'accès rc : `127.0.0.1` seulement, `--rc-user mcloud`, mot de passe aléatoire par montage (comme le mot de passe WebDAV), jamais écrit sur disque. Jamais `--rc-serve` ni `--rc-web-gui`.
- « Inconnu » n'est jamais traité comme synchronisé. Rien ne vide un cache contenant des fichiers non envoyés, sauf la suppression du compte après avertissement.
- Délai de retenue à l'extinction / fermeture de session : 30 s.
- Tous les textes d'interface dans `Sources/L10n.swift`, en fr, en, es, it (règle CONTRIBUTING.md). Commentaires de code en français, style compact du dépôt.
- Messages de commit en français, sans ligne « Co-Authored-By ».

## Points à surveiller en relecture

1. **rclone muet ou planté pendant une attente** (processus tué, port fermé) → l'état passe à inconnu après 2 échecs, le panneau le dit et propose Arrêter quand même ; jamais d'éjection « synchronisé ». Test : `testUnknownAfterMisses`, `testWaitUnknownKeepsWaiting` (tâche 1).
2. **Envoi qui échoue en boucle** (`erroredFiles > 0`) → le panneau reste bloqué, pas d'éjection automatique, pas de vidage. Test : `testWaitBlockedOnErrors`, `testNoPurgeWithErrors` (tâche 1).
3. **Double démontage** (clic sur Démonter dans la carte puis dans la barre des menus pendant l'attente) → le second appel ne fait rien, un seul panneau. Vérification manuelle, tâche 6.
4. **Relance de l'appli après « Arrêter quand même »** → le compte affiche toujours « N fichiers en attente du prochain montage » (indicateur persistant). Test : `testLedgerPersists` (tâche 1) + vérification manuelle tâche 4.
5. **Réponse rc arrivée après le démontage** → ne doit pas faire réapparaître le compte dans la barre. Garde : `SyncStatus` ignore les réponses d'un point d'accès qui n'est plus enregistré. Vérification manuelle tâche 3.

---

## Structure des fichiers

| Fichier | Rôle |
|---|---|
| `Sources/SyncModel.swift` (nouveau) | Logique pure, Foundation seule : décodage des réponses rc, `SyncState`, règles (état, sans risque, vidage, attente), type de sortie, registre des non envoyés. |
| `Sources/RcClient.swift` (nouveau) | Appels HTTP vers l'API rc d'un montage. Foundation seule. |
| `Sources/SyncStatus.swift` (nouveau) | Interrogateur `@MainActor`, état publié par compte, ligne de résumé. |
| `Sources/SyncWait.swift` (nouveau) | Panneau d'attente (fenêtre indépendante) et boucle d'attente. |
| `Sources/StatusBar.swift` (nouveau) | Vue SwiftUI de la barre du bas. |
| `Sources/Mounter.swift` | Arguments rc, enregistrement auprès de `SyncStatus`, règle de vidage, `safeUnmount`, `discard`. |
| `Sources/Views.swift` | Barre dans `RootView`, case des Réglages, Démonter protégé, suppression avertie, réautorisation qui attend. |
| `Sources/Presence.swift` | Pastille de l'icône, ligne d'état du menu, Démonter protégé. |
| `Sources/App.swift` | Sortie protégée (utilisateur / système), `busy` du programme de mise à jour. |
| `Sources/Updater.swift` | Installation manuelle, lancement différé de `swap.sh`. |
| `Sources/L10n.swift` | Nouveaux textes (4 langues). |
| `tests/run_tests.sh`, `tests/TestMain.swift`, `tests/SyncModelTests.swift`, `tests/RcClientTests.swift` (nouveaux) | Exécutable de tests. |

**Vérification de compilation** (utilisée par plusieurs tâches) :
```bash
mkdir -p build && SDKROOT=/Library/Developer/CommandLineTools/SDKs/MacOSX26.5.sdk swiftc -swift-version 5 -parse-as-library -target arm64-apple-macos14 -o build/check Sources/*.swift
```
Attendu : aucune ligne `error:`.

**Version Dev pour les essais manuels :** `tools/update_rclone.sh` si `engine/rclone` manque, puis `SDKROOT=…/MacOSX26.5.sdk DEV=1 ./build_app.sh`. Si `/Volumes/SKYRIM/TOOLS/MAC/_TOOLS/sign_app.sh` est absent, signer en local (ad hoc) avec une copie du script :
```bash
sed -e 's|cd "$(dirname "$0")"|cd '"$PWD"'|' \
    -e 's|SIGN_NO_DEEP=1 SIGN_ENTITLEMENTS="$PWD/FinderSync/FinderSync.entitlements" /Volumes/SKYRIM/TOOLS/MAC/_TOOLS/sign_app.sh "$EXT"|codesign -f -s - --entitlements FinderSync/FinderSync.entitlements "$EXT"|' \
    -e 's|SIGN_NO_DEEP=1 /Volumes/SKYRIM/TOOLS/MAC/_TOOLS/sign_app.sh "$APP"|codesign -f -s - "$APP"|' build_app.sh > "$TMPDIR/build_adhoc.sh"
SDKROOT=/Library/Developer/CommandLineTools/SDKs/MacOSX26.5.sdk DEV=1 zsh "$TMPDIR/build_adhoc.sh"
```
La version Dev propose le fournisseur « Dossier local (test) » : pratique pour les essais (l'écriture différée de rclone laisse ~5 s de file d'attente après chaque copie ; copier plusieurs gros fichiers allonge la fenêtre).

---

### Tâche 1 : modèle pur et exécutable de tests

**Fichiers :**
- Créer : `Sources/SyncModel.swift`, `tests/run_tests.sh`, `tests/TestMain.swift`, `tests/SyncModelTests.swift`

**Interfaces :**
- Produit (utilisé par toutes les tâches suivantes) :
  ```swift
  struct VfsStats: Equatable { var queued: Int; var inProgress: Int; var errored: Int; var bytesUsed: Int64; var files: Int; var outOfSpace: Bool
      static func parse(_ data: Data) -> VfsStats? }          // réponse vfs/stats, objet "diskCache"
  struct Transfer: Equatable { var name: String; var percentage: Int; var size: Int64 }
  struct CoreStats: Equatable { var speed: Double; var transferring: [Transfer]
      static func parse(_ data: Data) -> CoreStats? }          // réponse core/stats ; "transferring" absent = []
  struct QueueItem: Equatable { var id: Int64; var name: String; var uploading: Bool
      static func parseList(_ data: Data) -> [QueueItem]? }    // réponse vfs/queue, tableau "queue"
  enum SyncState: Equatable { case synced; case uploading(pending: Int, speed: Double); case attention(failed: Int, outOfSpace: Bool); case unknown; case unsentKept(Int)
      var isSafe: Bool }                                        // vrai seulement pour .synced
  enum WaitOutcome: Equatable { case done, waiting, blocked, timedOut }
  enum SyncRules {
      static let maxMisses = 2
      static let systemQuitLimit: TimeInterval = 30
      static func pending(_ v: VfsStats) -> Int                 // queued + inProgress
      static func state(vfs: VfsStats?, speed: Double, misses: Int) -> SyncState
      static func globalSafe(_ states: [SyncState]) -> Bool
      static func shouldPurge(last: VfsStats?, misses: Int) -> Bool
      static func waitStep(_ states: [SyncState], elapsed: TimeInterval, limit: TimeInterval?) -> WaitOutcome
  }
  enum QuitKind: Equatable { case user, system
      static let reasonKeyword: UInt32 = 0x7768793F             // kAEQuitReason, 'why?'
      static func from(reason: UInt32?) -> QuitKind }
  struct UnsentLedger { let defaults: UserDefaults
      func count(_ id: UUID) -> Int; func set(_ id: UUID, _ n: Int); func clear(_ id: UUID) }   // clé "unsent.<uuid>"
  ```
- Règles à respecter :
  - `state` : `vfs == nil` ou `misses > maxMisses` → `.unknown` ; sinon `errored > 0 || outOfSpace` → `.attention` (prioritaire sur l'envoi) ; sinon `pending > 0` → `.uploading(pending:speed:)` ; sinon `.synced`. Avec 1 ou 2 échecs et des valeurs connues, on garde l'état déduit de ces valeurs.
  - `globalSafe` : vrai si tous les états sont `.synced` (tableau vide → vrai).
  - `shouldPurge` : vrai seulement si `last` non nul, `misses <= maxMisses`, `pending == 0` et `errored == 0`.
  - `waitStep` : tous `.synced` (ou vide) → `.done` ; sinon, si `limit` et `elapsed >= limit` → `.timedOut` ; sinon un `.attention` → `.blocked` ; sinon `.waiting`.
  - `QuitKind.from` : `.system` pour 'logo', 'rlgo', 'rrst', 'rest', 'shut', 'rsdn' ; tout le reste, et `nil`, → `.user`.

- [ ] **Étape 1 : écrire l'exécutable de tests et les tests qui échouent**

`tests/run_tests.sh` (exécutable) :
```bash
#!/bin/zsh
# Compile et lance les tests de la logique pure (Foundation seule, SDK par défaut).
set -euo pipefail
cd "$(dirname "$0")/.."
mkdir -p build
swiftc -swift-version 5 -parse-as-library -o build/tests Sources/SyncModel.swift tests/*.swift
build/tests
```
La tâche 2 ajoute `Sources/RcClient.swift` à la ligne `swiftc`.

`tests/TestMain.swift` : `func check(_ cond: Bool, _ msg: String, file: String = #file, line: Int = #line)` compte les échecs et affiche `ÉCHEC <fichier>:<ligne> <msg>` ; `@main struct TestMain` appelle chaque fonction de test listée dans un tableau `[(String, () async -> Void)]`, affiche `N tests, M échecs` et sort avec `exit(1)` s'il y a des échecs.

`tests/SyncModelTests.swift`, avec ces tests (valeurs exactes) :
```swift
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
```

- [ ] **Étape 2 : lancer les tests, vérifier l'échec**

Commande : `tests/run_tests.sh` — attendu : erreurs de compilation `cannot find 'VfsStats' in scope` (etc.).

- [ ] **Étape 3 : écrire `Sources/SyncModel.swift`** selon les interfaces et règles ci-dessus. Décodage par `JSONSerialization` ou `Decodable` au choix ; les nombres JSON peuvent arriver en entier ou en flottant (`speed`). En-tête : `// mCLOUD — état de synchronisation : décodage des réponses rclone (rc) et règles de décision, sans interface.`

- [ ] **Étape 4 : relancer** `tests/run_tests.sh` — attendu : `12 tests, 0 échecs`, code de sortie 0.

- [ ] **Étape 5 : commit**
```bash
git add Sources/SyncModel.swift tests/
git commit -m "Synchronisation : modèle d'état et tests"
```

---

### Tâche 2 : client rc

**Fichiers :**
- Créer : `Sources/RcClient.swift`, `tests/RcClientTests.swift`
- Modifier : `tests/run_tests.sh` (ajouter `Sources/RcClient.swift` après `Sources/SyncModel.swift`), `tests/TestMain.swift` (liste des tests)

**Interfaces :**
- Consomme : `VfsStats.parse`, `CoreStats.parse`, `QueueItem.parseList` (tâche 1).
- Produit :
  ```swift
  struct RcEndpoint: Equatable { let port: Int; let pass: String; static let user = "mcloud" }
  enum RcClient {
      static func call(_ ep: RcEndpoint, _ command: String, _ params: [String: Any] = [:]) async -> Data?   // POST JSON, auth basique, délai 2 s ; nil si erreur ou statut ≠ 200
      static func vfsStats(_ ep: RcEndpoint) async -> VfsStats?
      static func coreStats(_ ep: RcEndpoint) async -> CoreStats?
      static func queue(_ ep: RcEndpoint) async -> [QueueItem]?
      static func expedite(_ ep: RcEndpoint) async -> Int     // vfs/queue-set-expiry {id, expiry: 0, relative: false} pour chaque élément non "uploading" ; renvoie le nombre traité
  }
  ```
  Utiliser une `URLSession` éphémère dédiée (pas de cache, pas de cookies).

- [ ] **Étape 1 : tests d'intégration qui échouent** (`tests/RcClientTests.swift`). Ils lancent le vrai `engine/rclone` sur un dossier temporaire ; si `engine/rclone` manque, afficher `rclone absent : tests rc ignorés` et sortir de la fonction sans échec.
```swift
// Démarre : engine/rclone serve webdav <tmp>/src --addr 127.0.0.1:<p1> --vfs-cache-mode full --vfs-write-back 30s
//           --cache-dir <tmp>/cache --rc --rc-addr 127.0.0.1:<p2> --rc-user mcloud --rc-pass secret --config /dev/null
// Attendre que <p2> réponde (vfsStats non nil, 10 s max). Ports : en prendre deux libres (bind sur le port 0).
func testRcStatsAndQueue() async {
    // file vide au départ
    check(await RcClient.vfsStats(ep)?.queued == 0, "file vide")
    // PUT d'un fichier de 1 Mo par WebDAV (URLSession, http://127.0.0.1:<p1>/f.bin), puis 1 s
    check(await RcClient.vfsStats(ep)?.queued == 1, "un envoi en attente (écriture différée 30 s)")
    check(await RcClient.queue(ep)?.map(\.name) == ["f.bin"], "nom dans la file")
    check(await RcClient.expedite(ep) == 1, "un élément avancé")
    // attendre jusqu'à 5 s que pending == 0
    check(SyncRules.pending(await RcClient.vfsStats(ep)!) == 0, "envoyé après expedite")
    check(FileManager.default.fileExists(atPath: "<tmp>/src/f.bin"), "fichier arrivé à destination")
}
func testRcBadPassword() async {
    check(await RcClient.vfsStats(RcEndpoint(port: ep.port, pass: "faux")) == nil, "401 → nil")
}
func testRcClosedPort() async {
    // après arrêt du processus
    check(await RcClient.vfsStats(ep) == nil, "port fermé → nil, sans attendre plus de ~2 s")
}
```
Arrêter le processus rclone en fin de test (`terminate()`), même en cas d'échec.

- [ ] **Étape 2 :** `tests/run_tests.sh` — attendu : échec de compilation (`RcClient` introuvable).

- [ ] **Étape 3 : écrire `Sources/RcClient.swift`** selon l'interface. En-tête : `// mCLOUD — appels à l'API de contrôle (rc) d'un montage rclone : état du cache, transferts, file d'envoi.`

- [ ] **Étape 4 :** `tests/run_tests.sh` — attendu : `15 tests, 0 échecs`.

- [ ] **Étape 5 : commit**
```bash
git add Sources/RcClient.swift tests/
git commit -m "Synchronisation : client de l'API rc de rclone"
```

---

### Tâche 3 : montage avec rc, interrogateur `SyncStatus`, règle de vidage

**Fichiers :**
- Créer : `Sources/SyncStatus.swift`
- Modifier : `Sources/Mounter.swift` (`mount`, `purgeCache`, `unmount`, `stop`, `heal`), `Sources/App.swift` (démarrage de l'interrogateur)

**Interfaces :**
- Consomme : tâches 1 et 2.
- Produit :
  ```swift
  struct LiveSync: Equatable { var vfs: VfsStats?; var core: CoreStats?; var queue: [QueueItem]; var misses: Int
      var state: SyncState { SyncRules.state(vfs: vfs, speed: core?.speed ?? 0, misses: misses) } }
  @MainActor final class SyncStatus: ObservableObject {
      static let shared: SyncStatus
      @Published private(set) var live: [UUID: LiveSync]
      let ledger: UnsentLedger                                // UserDefaults.standard
      func start()                                            // boucle : 2 s si la fenêtre principale est visible ou si un compte n'est pas .synced, 10 s sinon
      func register(_ id: UUID, _ ep: RcEndpoint)
      func refresh(_ id: UUID) async                          // interrogation immédiate d'un compte
      func expedite(_ id: UUID) async
      func finish(_ id: UUID) async -> (last: VfsStats?, misses: Int)   // dernière interrogation, puis retrait du compte
      func unregister(_ id: UUID)
      func state(_ a: Account) -> SyncState?                  // nil = arrêté proprement (absent de la barre)
      var states: [SyncState] { get }                         // états non nil de tous les comptes
      var globalSafe: Bool { get }
      var hasPendingWork: Bool { get }                        // un compte monté a pending > 0 ou errored > 0
  }
  // Mounter
  func isWanted(_ id: UUID) -> Bool
  func unmount(_ a: Account) async                            // signature inchangée ; applique la règle de vidage
  ```
- Règles :
  - `mount` : générer `rcPort = Self.freePort()` et `rcPass` comme `pass` ; ajouter `--rc`, `--rc-addr 127.0.0.1:<rcPort>`, `--rc-user mcloud`, `--rc-pass <rcPass>` ; une fois l'état `.on`, `SyncStatus.shared.register(a.id, RcEndpoint(port: rcPort, pass: rcPass))`.
  - Interrogation : `vfsStats` à chaque tour ; `coreStats` et `queue` seulement quand `pending > 0`. Un appel nil incrémente `misses`, une réponse le remet à 0 et remplace `vfs`. Une réponse pour un compte qui n'est plus enregistré est ignorée (point de relecture 5). Quand l'état d'un compte est `.synced`, `ledger.clear(id)`.
  - `state(a)` : entrée `live` → son état ; sinon, si `Mounter.isWanted(a.id)` et l'état du montage est `.starting`, `.healing` ou `.error` → `.unknown` ; sinon, si `ledger.count(a.id) > 0` → `.unsentKept(n)` ; sinon `nil`.
  - `unmount` : avant `stop`, `let r = await SyncStatus.shared.finish(a.id)`. En mode minimal, vider le cache seulement si `SyncRules.shouldPurge(last: r.last, misses: r.misses)`. Si le cache est conservé avec des fichiers non envoyés (ou état inconnu), `ledger.set(a.id, max(1, pending))`.
  - `stop` et `heal` : `SyncStatus.shared.unregister(id)` (le remontage enregistrera le nouveau port).
  - `App.swift` : `SyncStatus.shared.start()` après `Mounter.shared.startMonitoring()`.

- [ ] **Étape 1 :** écrire `Sources/SyncStatus.swift` et modifier `Mounter.swift` et `App.swift` comme ci-dessus.
- [ ] **Étape 2 :** vérification de compilation (commande en tête du plan) — attendu : aucune erreur. Puis `tests/run_tests.sh` — attendu : `15 tests, 0 échecs`.
- [ ] **Étape 3 : essai manuel (version Dev, compte « Dossier local (test) ») :** monter ; dans un terminal, `ps -ax | grep "rclone serve"` montre `--rc-addr 127.0.0.1:` et aucun `--rc-serve`. Copier 3 gros fichiers dans le disque, éjecter tout de suite depuis la carte : le dossier `~/Library/Application Support/fr.stephan.mcloud.dev/cache/<uuid>` existe encore après l'éjection (pas de vidage) et `defaults read fr.stephan.mcloud.dev` contient `unsent.<uuid>`. Remonter, attendre ~10 s, éjecter : le dossier est vidé et la clé a disparu.
- [ ] **Étape 4 : commit**
```bash
git add Sources/SyncStatus.swift Sources/Mounter.swift Sources/App.swift
git commit -m "Synchronisation : interrogation rc des montages et cache conservé s'il reste des envois"
```

---

### Tâche 4 : barre d'état, case des Réglages, textes

**Fichiers :**
- Créer : `Sources/StatusBar.swift`
- Modifier : `Sources/Views.swift` (`RootView`, `SettingsView`), `Sources/L10n.swift`

**Interfaces :**
- Consomme : `SyncStatus.shared` (`live`, `state(_:)`, `globalSafe`), `Store.shared.accounts`, `Providers.find`.
- Produit : `struct StatusBar: View`, réglage `@AppStorage("showStatusBar")` (défaut `true`), et ces clés de texte (fr / en ; es et it à traduire dans le même esprit) utilisées aussi par les tâches 5 à 8 :

| Clé | fr | en |
|---|---|---|
| `sync.synced` | synchronisé | synced |
| `sync.uploading` | ↑ %d en attente | ↑ %d waiting |
| `sync.failed` | ⚠ %d en échec | ⚠ %d failed |
| `sync.nospace` | ⚠ disque plein | ⚠ disk full |
| `sync.unknown` | état inconnu | status unknown |
| `sync.kept` | %d en attente du prochain montage | %d waiting for next mount |
| `sync.none` | Aucun disque monté | No drive mounted |
| `sync.safe` | ✓ Déconnexion sans risque | ✓ Safe to disconnect |
| `sync.notsafe` | ↑ Synchronisation… déconnexion déconseillée | ↑ Syncing… not safe to disconnect |
| `sync.notfull` | Pas entièrement synchronisé | Not fully synced |
| `sync.menu.safe` | ✓ Tout est synchronisé — déconnexion sans risque | ✓ All synced — safe to disconnect |
| `sync.menu.uploading` | ↑ %d fichier(s) en cours d'envoi (%@) | ↑ %d file(s) uploading (%@) |
| `sync.cache` | cache %@ | cache %@ |
| `set.statusbar` | Afficher la barre d'état de synchronisation | Show sync status bar |

- Rendu (détail au choix, style Socle) : `RootView` place `StatusBar()` sous le `Group` des onglets si `showStatusBar`. Un élément par compte dont `state(a) != nil` : symbole du service, nom, texte d'état (`sync.synced · sync.cache` avec `ByteCountFormatter`, `sync.uploading` + vitesse, `sync.failed`/`sync.nospace`, `sync.unknown`, `sync.kept`). À droite : `sync.safe` (couleur succès), `sync.notsafe` si un compte est en envoi / attention / inconnu, `sync.notfull` si seuls des `unsentKept` empêchent. `.help(...)` sur chaque élément : fichiers en transfert avec pourcentage, 5 premiers noms en attente, taille et nombre de fichiers du cache. Hauteur fixe, même vide (`sync.none`).
- Réglages : case `set.statusbar` dans la carte Général, sous « Lancer à l'ouverture de session ».

- [ ] **Étape 1 :** ajouter les textes, `StatusBar.swift`, et les modifications de `Views.swift`.
- [ ] **Étape 2 :** vérification de compilation — attendu : aucune erreur.
- [ ] **Étape 3 : essai manuel (version Dev) :** sans montage → « Aucun disque monté ». Monter le dossier local → « synchronisé · cache … » et « ✓ Déconnexion sans risque ». Copier plusieurs gros fichiers → « ↑ N en attente » puis retour à synchronisé en quelques secondes. Décocher la case → la barre disparaît, recocher → revient. Refaire l'éjection rapide de la tâche 3, quitter l'appli, la relancer : le compte affiche « N en attente du prochain montage » et la droite « Pas entièrement synchronisé » (point de relecture 4). Passer la langue du système en anglais ou lancer avec `-AppleLanguages '(en)'` : textes traduits.
- [ ] **Étape 4 : commit**
```bash
git add Sources/StatusBar.swift Sources/Views.swift Sources/L10n.swift
git commit -m "Synchronisation : barre d'état en bas de la fenêtre et réglage pour la masquer"
```

---

### Tâche 5 : icône et menu de la barre des menus

**Fichiers :** modifier `Sources/Presence.swift` (`install`, `refreshIcon`, `icon`, `makeMenu`).

**Interfaces :**
- Consomme : `SyncStatus.shared` (`globalSafe`, `states`, `live`), clés `sync.menu.safe`, `sync.menu.uploading`, `sync.notfull`, `sync.unknown`.
- Produit : `static func icon(alert: Bool, active: Bool, uploading: Bool) -> NSImage` (remplace l'ancienne signature ; seul appelant : `refreshIcon`).
- Règles : `uploading` = un compte `.uploading` ou `.attention`. Pastille : petite flèche vers le haut en bas à droite du nuage, dessinée dans la même image modèle (`isTemplate`). S'abonner aussi à `SyncStatus.shared.objectWillChange` dans `install()`. Menu : première ligne désactivée — `sync.menu.safe` si `globalSafe`, sinon `sync.menu.uploading` avec le total en attente et les noms des comptes concernés, ou `sync.notfull` / `sync.unknown` selon le cas — puis un séparateur. Infobulle de l'icône : la même ligne (sans le « mCLOUD » actuel quand un état est connu).

- [ ] **Étape 1 :** modifier `Presence.swift`.
- [ ] **Étape 2 :** vérification de compilation — attendu : aucune erreur.
- [ ] **Étape 3 : essai manuel :** pendant une copie, la flèche apparaît sur l'icône, le menu commence par « ↑ N fichier(s) en cours d'envoi (Dossier local) » ; une fois envoyé, flèche partie et « ✓ Tout est synchronisé… ». Essayer en apparence claire et sombre.
- [ ] **Étape 4 : commit**
```bash
git add Sources/Presence.swift
git commit -m "Synchronisation : état sur l'icône et dans le menu de la barre des menus"
```

---

### Tâche 6 : panneau d'attente et démontage protégé

**Fichiers :**
- Créer : `Sources/SyncWait.swift`
- Modifier : `Sources/Mounter.swift` (`safeUnmount`), `Sources/Views.swift` (menu « … » de la carte), `Sources/Presence.swift` (`toggle`), `Sources/L10n.swift`

**Interfaces :**
- Consomme : `SyncStatus` (`refresh`, `expedite`, `state`, `live`), `SyncRules.waitStep`, `SyncRules.systemQuitLimit`.
- Produit :
  ```swift
  enum WaitMode { case unmount, quitUser, quitSystem }
  enum WaitResult: Equatable { case synced, stopAnyway, cancelled }
  @MainActor enum SyncWait {
      static private(set) var isShowing: Bool
      /// Avance les envois, interroge chaque seconde, et ne montre le panneau que s'il reste quelque chose à attendre.
      static func until(_ accounts: [Account], mode: WaitMode) async -> WaitResult
      /// Même boucle sans panneau (réautorisation) : `update` reçoit l'état à chaque tour, `cancelled` est lu à chaque tour.
      static func loop(_ accounts: [Account], limit: TimeInterval?, update: @escaping (WaitOutcome, Int) -> Void, cancelled: @escaping () -> Bool) async -> WaitResult
  }
  // Mounter
  func safeUnmount(_ a: Account) async      // ignore l'appel si une attente est déjà en cours pour ce compte
  ```
- Règles de `until` : `expedite` puis `refresh` de chaque compte ; si `waitStep` donne `.done` → `.synced` sans panneau. Sinon fenêtre indépendante (comme `About`, `present()`, centrée sur la fenêtre principale si visible), contenu SwiftUI style Socle : titre `wait.title` avec le total restant et les noms de comptes, ligne d'état selon l'issue (`.waiting` → nombre restant ; `.blocked` → `wait.failed` ; un compte `.unknown` → `wait.unknown`). Boutons selon le mode : `.unmount` → **Arrêter quand même** ; `.quitUser` → **Arrêter quand même** et **Annuler** ; `.quitSystem` → **Arrêter quand même** seul, et `.timedOut` après `systemQuitLimit` renvoie `.stopAnyway`. `.done` ferme le panneau et renvoie `.synced`. En `.blocked`, ne jamais renvoyer `.synced` : le panneau reste ouvert (rclone réessaie de lui-même ; le texte invite à attendre ou à arrêter).
- `safeUnmount` : garde `Set<UUID>` des attentes en cours ; `_ = await SyncWait.until([a], mode: .unmount)` puis `await unmount(a)` (la règle de vidage de la tâche 3 protège le cache après Arrêter quand même).
- Menu « … » de la carte et `Presence.toggle` : appeler `safeUnmount` au lieu de `unmount`.
- Textes (fr / en ; es et it à traduire) : `wait.title` « Envoi de %d fichier(s) vers %@… » / « Uploading %d file(s) to %@… » ; `wait.failed` « Certains envois ont échoué. rclone réessaie ; vous pouvez attendre ou arrêter (les fichiers restent sur ce Mac et partiront au prochain montage). » / « Some uploads failed. rclone is retrying; you can wait or stop (the files stay on this Mac and will upload on the next mount). » ; `wait.unknown` « %@ ne répond pas pour l'instant. » / « %@ isn't responding right now. » ; `wait.stop` « Arrêter quand même » / « Stop anyway » ; `wait.cancel` « Annuler » / « Cancel ».

- [ ] **Étape 1 :** écrire `SyncWait.swift`, `safeUnmount`, brancher les deux appelants, ajouter les textes.
- [ ] **Étape 2 :** vérification de compilation — attendu : aucune erreur ; `tests/run_tests.sh` — attendu : `15 tests, 0 échecs`.
- [ ] **Étape 3 : essai manuel :** (a) copier plusieurs gros fichiers puis Démonter depuis la carte → panneau, le nombre baisse, éjection automatique, cache vidé. (b) Même chose, Arrêter quand même → éjecté tout de suite, cache conservé, barre « N en attente du prochain montage ». (c) Pendant le panneau, Démonter depuis la barre des menus → rien de plus, un seul panneau (point de relecture 3). (d) Fenêtre principale fermée, démontage depuis la barre des menus → le panneau s'affiche quand même. (e) Pendant le panneau, `kill` du processus `rclone serve` du compte → le panneau indique que le compte ne répond pas, sans éjection « synchronisé » (point de relecture 1).
- [ ] **Étape 4 : commit**
```bash
git add Sources/SyncWait.swift Sources/Mounter.swift Sources/Views.swift Sources/Presence.swift Sources/L10n.swift
git commit -m "Synchronisation : démontage qui attend la fin des envois"
```

---

### Tâche 7 : sortie, extinction et mise à jour protégées

**Fichiers :** modifier `Sources/App.swift` (`applicationShouldTerminate`, `applicationWillTerminate`, closure `busy`), `Sources/Updater.swift` (`start`, `tick`, `install`, `swapAndRelaunch`), `Sources/Views.swift` (bouton Installer des Réglages).

**Interfaces :**
- Consomme : `SyncWait.until`, `SyncWait.isShowing`, `QuitKind`, `SyncStatus.shared.hasPendingWork`, `Mounter.shared.unmountAll()`.
- Produit (Updater) :
  ```swift
  func start(busy: @escaping () -> Bool, mountBusy: @escaping () -> Bool)   // busy = montage OU envois ; mountBusy = démarrage/reconnexion seulement
  func install(manual: Bool = false) async                                  // manual : contrôles avec mountBusy au lieu de busy
  func launchPendingSwap()                                                  // lance swap.sh préparé, s'il y en a un
  func cancelPendingSwap()                                                  // oublie swap.sh et supprime son dossier de travail
  ```
- Règles :
  - `applicationShouldTerminate` : si aucun compte n'est monté → `.terminateNow`. Sinon lire la raison : `NSAppleEventManager.shared().currentAppleEvent?.attributeDescriptor(forKeyword: QuitKind.reasonKeyword)?.enumCodeValue` → `QuitKind.from`. Tâche : `SyncWait.until(comptes montés, mode: .system ? .quitSystem : .quitUser)` ; `.cancelled` → `Updater.shared.cancelPendingSwap()` puis `reply(toApplicationShouldTerminate: false)` ; sinon `unmountAll()` puis `reply(true)`. Renvoyer `.terminateLater`.
  - `applicationWillTerminate` : `Updater.shared.launchPendingSwap()` (la sortie est alors certaine, avec ou sans montage).
  - `swapAndRelaunch` : écrit `swap.sh`, le garde en attente (sans le lancer), puis `NSApp.terminate(nil)`. Le `exit(0)` de secours après 1 s n'est armé que si `!SyncWait.isShowing` au moment où il se déclencherait ; dans ce cas il appelle d'abord `launchPendingSwap()`.
  - Closure `busy` dans `App.swift` : `{ démarrage/reconnexion en cours || SyncStatus.shared.hasPendingWork }` ; `mountBusy` : l'ancienne condition seule.
  - Bouton Installer des Réglages : `upd.install(manual: true)`.

- [ ] **Étape 1 :** modifier `App.swift`, `Updater.swift`, `Views.swift`.
- [ ] **Étape 2 :** vérification de compilation — attendu : aucune erreur.
- [ ] **Étape 3 : essai manuel :** (a) pendant des envois, ⌘Q → panneau ; Annuler → l'appli reste ouverte, disque toujours monté. (b) ⌘Q puis attendre → quitte seule une fois envoyé. (c) ⌘Q puis Arrêter quand même → quitte, cache conservé. (d) Extinction simulée : `osascript -e 'tell application "System Events" to log out'` pendant des envois (enregistrer son travail avant) → panneau sans Annuler, l'appli quitte au plus tard ~30 s après. (e) Mise à jour : vérifier par lecture du code qu'aucun `swap.sh` n'est lancé avant `applicationWillTerminate` et qu'Annuler appelle `cancelPendingSwap()` (une vraie mise à jour demande une version publiée signée par l'équipe).
- [ ] **Étape 4 : commit**
```bash
git add Sources/App.swift Sources/Updater.swift Sources/Views.swift
git commit -m "Synchronisation : sortie, fermeture de session et mise à jour attendent les envois"
```

---

### Tâche 8 : suppression avertie et réautorisation qui attend

**Fichiers :** modifier `Sources/Views.swift` (`EditAccountView` : confirmation de suppression, `reauthorize()`), `Sources/Mounter.swift` (`discard`), `Sources/L10n.swift`.

**Interfaces :**
- Consomme : `SyncStatus.shared.state(_:)`, `SyncStatus.shared.ledger`, `SyncWait.loop`, `SyncRules.pending`.
- Produit (Mounter) : `func discard(_ a: Account) async` — éjecte, arrête rclone, supprime `cache/<uuid>` quel que soit son contenu, `ledger.clear(a.id)`, `SyncStatus.shared.unregister(a.id)`.
- Règles :
  - Suppression : nombre de fichiers non envoyés = `pending + errored` du compte monté, ou `n` si `.unsentKept(n)`, ou 1 si `.unknown`. S'il est > 0, la confirmation affiche en plus `edit.delete.unsent` (« %d fichier(s) n'ont pas encore été envoyés et seront perdus. » / « %d file(s) haven't been uploaded yet and will be lost. »). Le bouton Supprimer appelle `discard` (au lieu de `unmount`), puis `Rclone.deleteRemote`, puis `Store.shared.remove`. Pas de panneau d'attente.
  - Réautorisation : après `createRemote` réussi et avant `unmount`, si le compte est monté, `SyncWait.loop([account], limit: nil, …)` ; l'état occupé de la feuille affiche `reauth.waiting` (« Envoi de %d fichier(s) avant de basculer… » / « Uploading %d file(s) before switching… ») ou `wait.failed` si `.blocked`, avec un bouton Annuler. Annuler → supprimer le **nouveau** remote (`Rclone.deleteRemote(remote)`), garder l'ancien, `busy = false`. `.synced` → suite actuelle (démonter, basculer, supprimer l'ancien, remonter).

- [ ] **Étape 1 :** modifier `Views.swift`, `Mounter.swift`, `L10n.swift`.
- [ ] **Étape 2 :** vérification de compilation — attendu : aucune erreur ; `tests/run_tests.sh` — attendu : `15 tests, 0 échecs`.
- [ ] **Étape 3 : essai manuel :** (a) pendant des envois, Modifier → Supprimer → la confirmation mentionne les fichiers qui seront perdus ; Annuler ne change rien ; Supprimer retire le compte et son dossier de cache. (b) Compte sans envoi → confirmation habituelle sans avertissement. (c) Réautorisation (fournisseur OAuth avec identifiant d'application, si disponible) pendant des envois → la feuille attend puis bascule ; Annuler pendant l'attente laisse le compte sur l'ancien remote (`rclone.conf` ne contient pas le nouveau nom).
- [ ] **Étape 4 : commit**
```bash
git add Sources/Views.swift Sources/Mounter.swift Sources/L10n.swift
git commit -m "Synchronisation : suppression avertie et réautorisation après les envois"
```

---

### Fin

- [ ] Relecture complète de la branche par rapport à la conception (chaque section 1 à 7).
- [ ] Construire la version Dev et refaire rapidement les essais (a) des tâches 6 et 7.
- [ ] Ne pas publier de version (`release.sh`) ni pousser sans l'accord de l'utilisateur.
