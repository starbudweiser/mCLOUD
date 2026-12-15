// Tests d'intégration du client rc : lancent le vrai engine/rclone sur un dossier temporaire.
import Foundation

private func freePort() -> Int {
    let s = socket(AF_INET, SOCK_STREAM, 0); defer { close(s) }
    var addr = sockaddr_in(); addr.sin_family = sa_family_t(AF_INET); addr.sin_addr.s_addr = inet_addr("127.0.0.1"); addr.sin_port = 0
    addr.sin_len = UInt8(MemoryLayout<sockaddr_in>.size)
    _ = withUnsafePointer(to: &addr) { $0.withMemoryRebound(to: sockaddr.self, capacity: 1) { bind(s, $0, socklen_t(MemoryLayout<sockaddr_in>.size)) } }
    var len = socklen_t(MemoryLayout<sockaddr_in>.size)
    _ = withUnsafeMutablePointer(to: &addr) { $0.withMemoryRebound(to: sockaddr.self, capacity: 1) { getsockname(s, $0, &len) } }
    return Int(UInt16(bigEndian: addr.sin_port))
}

private let rcloneURL = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().appendingPathComponent("engine/rclone")

/// Lance rclone serve webdav avec --rc ; nil si rclone absent ou rc muet après 10 s.
private func startRclone() async -> (p: Process, tmp: URL, ep: RcEndpoint, web: Int)? {
    guard FileManager.default.isExecutableFile(atPath: rcloneURL.path) else { return nil }
    let tmp = FileManager.default.temporaryDirectory.appendingPathComponent("mcloud-rc-\(UUID().uuidString)")
    try? FileManager.default.createDirectory(at: tmp.appendingPathComponent("src"), withIntermediateDirectories: true)
    let web = freePort(), rc = freePort()
    let p = Process()
    p.executableURL = rcloneURL
    p.arguments = ["serve", "webdav", tmp.appendingPathComponent("src").path, "--addr", "127.0.0.1:\(web)", "--vfs-cache-mode", "full",
                   "--vfs-write-back", "30s", "--cache-dir", tmp.appendingPathComponent("cache").path, "--rc", "--rc-addr", "127.0.0.1:\(rc)",
                   "--rc-user", RcEndpoint.user, "--rc-pass", "secret", "--config", "/dev/null"]
    p.standardOutput = FileHandle.nullDevice; p.standardError = FileHandle.nullDevice
    do { try p.run() } catch { try? FileManager.default.removeItem(at: tmp); return nil }
    let ep = RcEndpoint(port: rc, pass: "secret")
    for _ in 0..<40 {
        if await RcClient.vfsStats(ep) != nil { return (p, tmp, ep, web) }
        try? await Task.sleep(nanoseconds: 250_000_000)
    }
    p.terminate(); try? FileManager.default.removeItem(at: tmp)
    return nil
}

private func stop(_ p: Process, _ tmp: URL) {
    p.terminate(); p.waitUntilExit()
    try? FileManager.default.removeItem(at: tmp)
}

func testRcStatsAndQueue() async {
    guard FileManager.default.isExecutableFile(atPath: rcloneURL.path) else { print("rclone absent : tests rc ignorés"); return }
    guard let r = await startRclone() else { check(false, "rclone rc injoignable"); return }
    defer { stop(r.p, r.tmp) }
    check(await RcClient.vfsStats(r.ep)?.queued == 0, "file vide")
    var req = URLRequest(url: URL(string: "http://127.0.0.1:\(r.web)/f.bin")!)
    req.httpMethod = "PUT"
    let put = try? await URLSession.shared.upload(for: req, from: Data(count: 1_000_000))
    check((put?.1 as? HTTPURLResponse).map { (200..<300).contains($0.statusCode) } ?? false, "PUT WebDAV")
    try? await Task.sleep(nanoseconds: 1_000_000_000)
    check(await RcClient.vfsStats(r.ep)?.queued == 1, "un envoi en attente (écriture différée 30 s)")
    check(await RcClient.queue(r.ep)?.map(\.name) == ["f.bin"], "nom dans la file")
    check(await RcClient.expedite(r.ep) == 1, "un élément avancé")
    for _ in 0..<20 {
        if let s = await RcClient.vfsStats(r.ep), SyncRules.pending(s) == 0 { break }
        try? await Task.sleep(nanoseconds: 250_000_000)
    }
    check((await RcClient.vfsStats(r.ep)).map(SyncRules.pending) == 0, "envoyé après expedite")
    check(FileManager.default.fileExists(atPath: r.tmp.appendingPathComponent("src/f.bin").path), "fichier arrivé à destination")
    check(await RcClient.coreStats(r.ep) != nil, "core/stats décodé")
}

func testRcBadPassword() async {
    guard let r = await startRclone() else { if !FileManager.default.isExecutableFile(atPath: rcloneURL.path) { print("rclone absent : tests rc ignorés") } else { check(false, "rclone rc injoignable") }; return }
    defer { stop(r.p, r.tmp) }
    check(await RcClient.vfsStats(RcEndpoint(port: r.ep.port, pass: "faux")) == nil, "401 → nil")
}

func testRcClosedPort() async {
    guard let r = await startRclone() else { if !FileManager.default.isExecutableFile(atPath: rcloneURL.path) { print("rclone absent : tests rc ignorés") } else { check(false, "rclone rc injoignable") }; return }
    stop(r.p, r.tmp)
    let t0 = Date()
    check(await RcClient.vfsStats(r.ep) == nil, "port fermé → nil")
    check(Date().timeIntervalSince(t0) < 3, "port fermé : réponse en moins de ~2 s")
}

/// Lance rclone serve webdav sur `<remote>:` (remote local défini par variables d'environnement, chemin vide comme dans
/// mCLOUD : rclone sert le dossier courant `src`) ; nil si rc muet après 10 s.
private func serveRemote(_ remote: String, tmp: URL, writeBack: String) async -> (p: Process, ep: RcEndpoint, web: Int)? {
    let web = freePort(), rc = freePort()
    let p = Process()
    p.executableURL = rcloneURL
    p.currentDirectoryURL = tmp.appendingPathComponent("src")
    p.environment = ProcessInfo.processInfo.environment.merging(["RCLONE_CONFIG_\(remote.uppercased())_TYPE": "local"]) { $1 }
    p.arguments = ["serve", "webdav", "\(remote):", "--addr", "127.0.0.1:\(web)", "--vfs-cache-mode", "full",
                   "--vfs-write-back", writeBack, "--cache-dir", tmp.appendingPathComponent("cache").path, "--rc", "--rc-addr", "127.0.0.1:\(rc)",
                   "--rc-user", RcEndpoint.user, "--rc-pass", "secret", "--config", "/dev/null"]
    p.standardOutput = FileHandle.nullDevice; p.standardError = FileHandle.nullDevice
    do { try p.run() } catch { return nil }
    let ep = RcEndpoint(port: rc, pass: "secret")
    for _ in 0..<40 {
        if await RcClient.vfsStats(ep) != nil { return (p, ep, web) }
        try? await Task.sleep(nanoseconds: 250_000_000)
    }
    p.terminate(); p.waitUntilExit()
    return nil
}

/// Réautorisation : un fichier non envoyé sous l'ancien nom de remote part bien sous le nouveau une fois le cache déplacé.
func testRcCacheMigrationUploads() async {
    guard FileManager.default.isExecutableFile(atPath: rcloneURL.path) else { print("rclone absent : tests rc ignorés"); return }
    let tmp = FileManager.default.temporaryDirectory.appendingPathComponent("mcloud-mig-\(UUID().uuidString)")
    let src = tmp.appendingPathComponent("src"), cache = tmp.appendingPathComponent("cache")
    try? FileManager.default.createDirectory(at: src, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: tmp) }
    guard let a = await serveRemote("mcolda", tmp: tmp, writeBack: "30s") else { check(false, "rclone A injoignable"); return }
    var req = URLRequest(url: URL(string: "http://127.0.0.1:\(a.web)/f.bin")!)
    req.httpMethod = "PUT"
    let put = try? await URLSession.shared.upload(for: req, from: Data(repeating: 7, count: 500_000))
    check((put?.1 as? HTTPURLResponse).map { (200..<300).contains($0.statusCode) } ?? false, "PUT WebDAV")
    try? await Task.sleep(nanoseconds: 1_000_000_000)
    check(await RcClient.vfsStats(a.ep)?.queued == 1, "en attente sous A")
    a.p.terminate(); a.p.waitUntilExit()   // arrêt comme Mounter.stop (SIGTERM) : le fichier reste en attente dans le cache
    check(!FileManager.default.fileExists(atPath: src.appendingPathComponent("f.bin").path), "pas envoyé avant la migration")
    check(FileManager.default.fileExists(atPath: cache.appendingPathComponent("vfs/mcolda").path), "cache sous vfs/<A>")
    check(FileManager.default.fileExists(atPath: cache.appendingPathComponent("vfsMeta/mcolda").path), "métadonnées sous vfsMeta/<A>")
    do { try CacheMigration.migrate(cache: cache, from: "mcolda", to: "mcnewb") } catch { check(false, "migration : \(error)"); return }
    guard let b = await serveRemote("mcnewb", tmp: tmp, writeBack: "1s") else { check(false, "rclone B injoignable"); return }
    defer { b.p.terminate(); b.p.waitUntilExit() }
    let dest = src.appendingPathComponent("f.bin")
    for _ in 0..<40 {
        if (try? Data(contentsOf: dest))?.count == 500_000 { break }
        try? await Task.sleep(nanoseconds: 250_000_000)
    }
    check((try? Data(contentsOf: dest)) == Data(repeating: 7, count: 500_000), "fichier envoyé sous B après migration")
    check((await RcClient.vfsStats(b.ep)).map(SyncRules.pending) == 0, "plus rien en attente sous B")
}
