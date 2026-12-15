// mCLOUD — appels à l'API de contrôle (rc) d'un montage rclone : état du cache, transferts, file d'envoi.
import Foundation

struct RcEndpoint: Equatable {
    let port: Int; let pass: String
    static let user = "mcloud"
}

enum RcClient {
    /// Session éphémère dédiée : ni cache, ni cookies, ni proxy.
    private static let session: URLSession = {
        let c = URLSessionConfiguration.ephemeral
        c.urlCache = nil; c.httpCookieStorage = nil; c.requestCachePolicy = .reloadIgnoringLocalCacheData
        c.timeoutIntervalForRequest = 2; c.timeoutIntervalForResource = 2
        c.connectionProxyDictionary = [:]   // boucle locale : jamais par un proxy
        return URLSession(configuration: c)
    }()

    /// POST JSON + auth basique, délai 2 s ; nil si erreur ou statut ≠ 200.
    static func call(_ ep: RcEndpoint, _ command: String, _ params: [String: Any] = [:]) async -> Data? {
        guard let url = URL(string: "http://127.0.0.1:\(ep.port)/\(command)"),
              let body = try? JSONSerialization.data(withJSONObject: params) else { return nil }
        var req = URLRequest(url: url, timeoutInterval: 2)
        req.httpMethod = "POST"
        req.httpBody = body
        req.setValue("application/json", forHTTPHeaderField: "Content-Type")
        let cred = Data("\(RcEndpoint.user):\(ep.pass)".utf8).base64EncodedString()
        req.setValue("Basic \(cred)", forHTTPHeaderField: "Authorization")
        guard let (data, resp) = try? await session.data(for: req), (resp as? HTTPURLResponse)?.statusCode == 200 else { return nil }
        return data
    }

    static func vfsStats(_ ep: RcEndpoint) async -> VfsStats? { await call(ep, "vfs/stats").flatMap(VfsStats.parse) }
    static func coreStats(_ ep: RcEndpoint) async -> CoreStats? { await call(ep, "core/stats").flatMap(CoreStats.parse) }
    static func queue(_ ep: RcEndpoint) async -> [QueueItem]? { await call(ep, "vfs/queue").flatMap(QueueItem.parseList) }

    /// Avance l'envoi de chaque élément en attente (hors envoi en cours) ; renvoie le nombre traité.
    static func expedite(_ ep: RcEndpoint) async -> Int {
        var n = 0
        for it in await queue(ep) ?? [] where !it.uploading {
            if await expedite(ep, item: it.id) { n += 1 }
        }
        return n
    }

    /// Avance l'envoi d'un seul élément de la file (expiration immédiate).
    static func expedite(_ ep: RcEndpoint, item: Int64) async -> Bool {
        await call(ep, "vfs/queue-set-expiry", ["id": item, "expiry": 0, "relative": false]) != nil
    }
}
