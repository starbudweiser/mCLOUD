// mCLOUD — barre d'état de synchronisation (bas de la fenêtre) : un élément par disque, verdict global à droite.
import SwiftUI

struct StatusBar: View {
    @ObservedObject private var sync = SyncStatus.shared
    @ObservedObject private var store = Store.shared
    @ObservedObject private var mounter = Mounter.shared   // état inconnu / non envoyés dépendent du montage

    private static func bytes(_ n: Int64) -> String { ByteCountFormatter.string(fromByteCount: n, countStyle: .file) }

    var body: some View {
        let items = store.accounts.compactMap { a in sync.state(a).map { (a, $0) } }
        HStack(spacing: Socle.M.space3) {
            if items.isEmpty {
                Text(L("sync.none")).socle(Socle.T.meta).foregroundStyle(Socle.C.textSubtle)
            } else {
                ForEach(items, id: \.0.id) { a, s in item(a, s) }
            }
            Spacer(minLength: Socle.M.space3)
            if !items.isEmpty { verdict(items.map { $0.1 }).layoutPriority(1) }   // jamais rogné par les comptes
        }
        .padding(.horizontal, Socle.M.space4)
        .frame(height: 32)
        .frame(maxWidth: .infinity)
        .background(Socle.C.surface)
        .overlay(alignment: .top) { Rectangle().fill(Socle.C.border).frame(height: 1) }
    }

    private func item(_ a: Account, _ s: SyncState) -> some View {
        HStack(spacing: 5) {
            Image(systemName: Providers.find(a.provider)?.symbol ?? "cloud").foregroundStyle(Socle.C.textMuted)
            Text(a.name).socle(Socle.T.meta)
            Text(label(a, s)).socle(Socle.T.meta).foregroundStyle(color(s))
        }
        .lineLimit(1)
        .help(tip(a, s))
    }

    private func label(_ a: Account, _ s: SyncState) -> String {
        switch s {
        case .synced:
            // téléchargement en cours : la vitesse plutôt que la taille du cache
            if let speed = sync.live[a.id]?.core?.speed, speed > 0 { return L("sync.synced") + " · ↓ " + Self.bytes(Int64(speed)) + "/s" }
            guard let v = sync.live[a.id]?.vfs else { return L("sync.synced") }
            return L("sync.synced") + " · " + L("sync.cache", Self.bytes(v.bytesUsed))
        case .uploading(let n, let speed): return L("sync.uploading", n) + (speed > 0 ? " · " + Self.bytes(Int64(speed)) + "/s" : "")
        case .attention(let f, let space): return space ? L("sync.nospace") : L("sync.failed", f)
        case .unknown: return L("sync.unknown")
        case .unsentKept(let n): return L("sync.kept", n)
        }
    }

    private func color(_ s: SyncState) -> Color {
        switch s {
        case .synced: return Socle.C.textMuted
        case .attention: return Socle.C.danger
        case .uploading, .unknown, .unsentKept: return Socle.C.warning
        }
    }

    /// Bulle : transferts en cours (avec %), 5 premiers noms en attente, taille et nombre de fichiers du cache.
    private func tip(_ a: Account, _ s: SyncState) -> String {
        guard let l = sync.live[a.id] else { return label(a, s) }
        var lines = (l.core?.transferring ?? []).map { "\($0.name) — \($0.percentage) %" }
        lines += l.queue.prefix(5).map { $0.name }
        if let v = l.vfs { lines.append(L("sync.cache", Self.bytes(v.bytesUsed)) + " · \(v.files)") }
        return lines.joined(separator: "\n")
    }

    @ViewBuilder private func verdict(_ states: [SyncState]) -> some View {
        if sync.globalSafe {
            Text(L("sync.safe")).socle(Socle.T.meta).foregroundStyle(Socle.C.success)
        } else if states.contains(where: { if case .unsentKept = $0 { return false } else { return !$0.isSafe } }) {
            Text(L("sync.notsafe")).socle(Socle.T.meta).foregroundStyle(Socle.C.warning)
        } else {
            Text(L("sync.notfull")).socle(Socle.T.meta).foregroundStyle(Socle.C.warning)
        }
    }
}
