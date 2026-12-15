// mCLOUD — barre d'état de synchronisation (bas de la fenêtre) : verdict global seulement ; le détail par compte est sur chaque carte.
import SwiftUI

struct StatusBar: View {
    @ObservedObject private var sync = SyncStatus.shared
    @ObservedObject private var store = Store.shared
    @ObservedObject private var mounter = Mounter.shared   // état inconnu / non envoyés dépendent du montage

    var body: some View {
        let states = store.accounts.compactMap { sync.state($0) }
        HStack(spacing: Socle.M.space3) {
            if states.isEmpty {
                Text(L("sync.none")).socle(Socle.T.meta).foregroundStyle(Socle.C.textSubtle)
            } else {
                verdict(states)
            }
            Spacer(minLength: 0)
        }
        .padding(.horizontal, Socle.M.space4)
        .frame(height: 32)
        .frame(maxWidth: .infinity)
        .background(Socle.C.surface)
        .overlay(alignment: .top) { Rectangle().fill(Socle.C.border).frame(height: 1) }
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

/// Libellé, couleur et bulle de l'état de synchronisation d'un compte, affichés sur sa carte.
enum SyncLabel {
    /// « 0 Ko » plutôt que « Zéro Ko » pour un cache vide.
    static func bytes(_ n: Int64) -> String {
        let f = ByteCountFormatter(); f.countStyle = .file; f.allowsNonnumericFormatting = false
        return f.string(fromByteCount: n)
    }

    static func text(_ s: SyncState, _ l: LiveSync?) -> String {
        switch s {
        case .synced:
            // téléchargement en cours : la vitesse plutôt que la taille du cache
            if let speed = l?.core?.speed, speed > 0 { return L("sync.synced") + " · ↓ " + bytes(Int64(speed)) + "/s" }
            guard let v = l?.vfs else { return L("sync.synced") }
            return L("sync.synced") + " · " + L("sync.cache", bytes(v.bytesUsed))
        case .uploading(let n, let speed): return L("sync.uploading", n) + (speed > 0 ? " · " + bytes(Int64(speed)) + "/s" : "")
        case .attention(let f, let space): return space ? L("sync.nospace") : L("sync.failed", f)
        case .unknown: return L("sync.unknown")
        case .unsentKept(let n): return L("sync.kept", n)
        }
    }

    static func color(_ s: SyncState) -> Color {
        switch s {
        case .synced: return Socle.C.textMuted
        case .attention: return Socle.C.danger
        case .uploading, .unknown, .unsentKept: return Socle.C.warning
        }
    }

    /// Bulle : transferts en cours (avec %), 5 premiers noms en attente, taille et nombre de fichiers du cache.
    static func tip(_ s: SyncState, _ l: LiveSync?) -> String {
        guard let l else { return text(s, nil) }
        var lines = (l.core?.transferring ?? []).map { "\($0.name) — \($0.percentage) %" }
        lines += l.queue.prefix(5).map { $0.name }
        if let v = l.vfs { lines.append(L("sync.cache", bytes(v.bytesUsed)) + " · \(v.files)") }
        return lines.isEmpty ? text(s, l) : lines.joined(separator: "\n")
    }
}
