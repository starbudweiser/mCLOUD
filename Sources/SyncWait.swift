// mCLOUD — attente de la fin des envois avant de démonter ou de quitter : boucle d'interrogation et panneau (fenêtre indépendante).
import AppKit
import SwiftUI

enum WaitMode { case unmount, quitUser, quitSystem }
enum WaitResult: Equatable { case synced, stopAnyway, cancelled }

/// Contenu du panneau, mis à jour à chaque tour de la boucle.
@MainActor
private final class WaitModel: ObservableObject {
    @Published var mode: WaitMode           // .quitUser devient .quitSystem si l'extinction arrive pendant l'attente
    @Published var title = ""
    @Published var detail = ""
    @Published var alert = false            // échec ou compte muet : ligne en couleur
    var choice: WaitResult?                 // bouton choisi, lu par la boucle
    init(mode: WaitMode) { self.mode = mode }
}

private struct WaitView: View {
    @ObservedObject var model: WaitModel
    let choose: (WaitResult) -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: Socle.M.space3) {
            HStack(spacing: Socle.M.space2) {
                ProgressView().controlSize(.small)
                Text(model.title).socle(Socle.T.title).fixedSize(horizontal: false, vertical: true)
            }
            Text(model.detail).socle(Socle.T.body)
                .foregroundStyle(model.alert ? Socle.C.warning : Socle.C.textMuted)
                .fixedSize(horizontal: false, vertical: true)
            HStack {
                Spacer()
                if model.mode == .quitUser {
                    Button(L("wait.cancel")) { choose(.cancelled) }.buttonStyle(SocleButtonStyle(.secondary)).btnWidth(110)
                }
                Button(L("wait.stop")) { choose(.stopAnyway) }.buttonStyle(SocleButtonStyle(.primary)).btnWidth(170)
            }
        }
        .padding(Socle.M.space5).frame(width: 420, alignment: .leading).background(Socle.C.surface)
    }
}

/// Éléments déjà avancés par compte ; remis à zéro quand le compte est remonté (numéros de file repartis de 1).
private struct Sent {
    var ids: [UUID: Set<Int64>] = [:]
    var gen: [UUID: Int?] = [:]
}

@MainActor
enum SyncWait {
    static private(set) var isShowing = false
    private static var open = 0             // panneaux ouverts (un par attente : deux comptes démontés à la fois)
    private static var quitModels: [WaitModel] = []   // attentes de sortie en cours, panneau affiché ou non
    private static var systemDeadline: Date?           // extinction arrivée pendant une sortie : limite commune
    private static var panels: [(accounts: Set<UUID>, quit: Bool, window: NSWindow)] = []   // panneaux affichés, pour les remontrer

    /// Second Démonter du même compte : remet son panneau au premier plan (appli sans Dock ni ⌘Tab).
    static func reveal(_ id: UUID) { panels.last { !$0.quit && $0.accounts.contains(id) }?.window.present() }
    /// Second ⌘Q pendant la sortie : remet le panneau de sortie au premier plan.
    static func revealQuit() { panels.last { $0.quit }?.window.present() }

    /// Vrai si une extinction / fermeture de session est arrivée pendant l'attente de sortie en cours.
    static var systemEscalated: Bool { systemDeadline != nil }

    /// Extinction pendant une sortie déjà en attente : plus d'Annuler, et Arrêter quand même au plus tard 30 s après.
    static func escalateToSystem() {
        let d = Date().addingTimeInterval(SyncRules.systemQuitLimit)
        systemDeadline = min(systemDeadline ?? d, d)
        for m in quitModels where m.mode == .quitUser { m.mode = .quitSystem }
    }
    /// Nouvelle sortie : oublie l'extinction d'une sortie précédente (annulée). Gardée après l'attente pour que l'appelant la lise.
    static func resetEscalation() { systemDeadline = nil }
    private static var deadlinePassed: Bool { systemDeadline.map { Date() >= $0 } ?? false }

    /// Avance les envois, interroge chaque seconde, et ne montre le panneau que s'il reste quelque chose à attendre.
    static func until(_ accounts: [Account], mode: WaitMode) async -> WaitResult {
        let start = Date()                  // le délai d'extinction court dès l'appel
        let limit = mode == .quitSystem ? SyncRules.systemQuitLimit : nil
        let quit = mode != .unmount
        let model = WaitModel(mode: mode == .quitUser && systemEscalated ? .quitSystem : mode)
        if quit { quitModels.append(model) }
        defer { if quit { quitModels.removeAll { $0 === model } } }
        let escalated = { quit && deadlinePassed }
        var sent = Sent()
        await kick(accounts, &sent, halt: { escalated() || limit.map { Date().timeIntervalSince(start) >= $0 } == true })
        let first = outcome(accounts, elapsed: 0, limit: nil)
        if first == .done { return .synced }
        if escalated() { return .stopAnyway }
        fill(model, accounts, first, remaining(accounts))
        let window = makeWindow(model)
        open += 1; isShowing = true
        panels.append((Set(accounts.map(\.id)), quit, window))
        defer { window.orderOut(nil); window.close(); open -= 1; isShowing = open > 0; panels.removeAll { $0.window === window } }
        // délai dépassé (extinction, dès l'appel ou survenue en cours) : .stopAnyway, comme le bouton
        return await run(accounts, start: start, limit: limit, sent: sent, update: { o, n in fill(model, accounts, o, n) },
                         stop: { escalated() ? .stopAnyway : model.choice })
    }

    /// Même boucle sans panneau (réautorisation) : `update` reçoit l'état à chaque tour, `cancelled` est lu à chaque tour.
    /// `blockedStops` : un échec d'envoi rend .stopAnyway au lieu d'attendre (jeton expiré : l'attente ne finirait jamais).
    static func loop(_ accounts: [Account], limit: TimeInterval?, blockedStops: Bool = false, update: @escaping (WaitOutcome, Int) -> Void, cancelled: @escaping () -> Bool) async -> WaitResult {
        let start = Date()
        var sent = Sent()
        await kick(accounts, &sent, halt: { cancelled() || Task.isCancelled || limit.map { Date().timeIntervalSince(start) >= $0 } == true })
        return await run(accounts, start: start, limit: limit, blockedStops: blockedStops, sent: sent, update: update, stop: { cancelled() ? .cancelled : nil })
    }

    // MARK: Boucle

    /// `stop` rend le choix de l'utilisateur (nil = continuer) ; lu toutes les 100 ms pour que le bouton réponde aussitôt.
    private static func run(_ accounts: [Account], start: Date, limit: TimeInterval?, blockedStops: Bool = false, sent: Sent, update: (WaitOutcome, Int) -> Void, stop: () -> WaitResult?) async -> WaitResult {
        var sent = sent
        // bouton, annulation ou délai dépassé : on interrompt le travail du tour pour répondre tout de suite
        let halt = { stop() != nil || Task.isCancelled || limit.map { Date().timeIntervalSince(start) >= $0 } == true }
        while true {
            if let c = stop() { return c }
            if Task.isCancelled { return .cancelled }
            let o = outcome(accounts, elapsed: Date().timeIntervalSince(start), limit: limit)
            update(o, remaining(accounts))
            switch o {
            case .done: return .synced
            case .timedOut: return .stopAnyway
            case .blocked where blockedStops: return .stopAnyway
            case .waiting, .blocked: break            // bloqué : jamais « synchronisé », rclone réessaie de lui-même
            }
            for _ in 0..<10 {
                try? await Task.sleep(nanoseconds: 100_000_000)
                if let c = stop() { return c }
                if Task.isCancelled { return .cancelled }
            }
            await work(accounts, &sent, halt: halt)
        }
    }

    /// Premier tour : lecture de la file, puis avance de tout ce qui attend.
    private static func kick(_ accounts: [Account], _ sent: inout Sent, halt: () -> Bool) async {
        for a in accounts { await SyncStatus.shared.refresh(a.id) }
        await work(accounts, &sent, halt: halt)
    }

    /// Avance une seule fois chaque élément pas encore avancé (fichiers écrits pendant l'attente compris), puis relit l'état.
    /// Un élément avancé mais en attente d'une place d'envoi reste `uploading: false` : `sent` évite de le renvoyer à chaque tour.
    private static func work(_ accounts: [Account], _ sent: inout Sent, halt: () -> Bool) async {
        for a in accounts {
            let g = SyncStatus.shared.generation(a.id)
            if sent.gen[a.id] != .some(g) { sent.gen[a.id] = .some(g); sent.ids[a.id] = [] }   // remonté : nouveaux numéros
            let done = sent.ids[a.id] ?? []
            for it in SyncStatus.shared.live[a.id]?.queue ?? [] where !it.uploading && !done.contains(it.id) {
                if halt() { return }
                sent.ids[a.id, default: []].insert(it.id)      // noté même en cas d'échec : il partira au délai normal
                await SyncStatus.shared.expedite(a.id, item: it.id)
            }
            if halt() { return }
            await SyncStatus.shared.refresh(a.id)
        }
    }

    /// Compte arrêté (nil) ou non envoyés déjà conservés : rien qu'une attente puisse résoudre.
    private static func waitState(_ a: Account) -> SyncState {
        switch SyncStatus.shared.state(a) {
        case nil, .unsentKept?: return .synced
        case let s?: return s
        }
    }

    private static func outcome(_ accounts: [Account], elapsed: TimeInterval, limit: TimeInterval?) -> WaitOutcome {
        SyncRules.waitStep(accounts.map(waitState), elapsed: elapsed, limit: limit)
    }

    /// Fichiers restants : lecture rc en direct, sinon dernier nombre connu (compte muet ou en reconnexion).
    private static func pending(_ a: Account) -> Int {
        let s = waitState(a)
        if s == .synced { return 0 }
        if s != .unknown, let v = SyncStatus.shared.live[a.id]?.vfs { return SyncRules.pending(v) + v.errored }
        return SyncStatus.shared.lastKnownUnsent(a.id)
    }

    private static func remaining(_ accounts: [Account]) -> Int { accounts.reduce(0) { $0 + pending($1) } }

    // MARK: Panneau

    private static func fill(_ m: WaitModel, _ accounts: [Account], _ o: WaitOutcome, _ n: Int) {
        let busy = accounts.filter { waitState($0) != .synced }
        let names = (busy.isEmpty ? accounts : busy).map(\.name).joined(separator: ", ")
        m.title = L("wait.title", n, names as NSString)
        let mute = busy.filter { waitState($0) == .unknown }.map(\.name)
        if o == .blocked { m.detail = L("wait.failed"); m.alert = true }
        else if !mute.isEmpty { m.detail = L("wait.unknown", mute.joined(separator: ", ") as NSString); m.alert = true }
        else {
            let speed = busy.compactMap { SyncStatus.shared.live[$0.id]?.core?.speed }.reduce(0, +)
            m.detail = L("sync.uploading", n) + (speed > 0 ? " · " + ByteCountFormatter.string(fromByteCount: Int64(speed), countStyle: .file) + "/s" : "")
            m.alert = false
        }
    }

    /// Fenêtre sans bouton de fermeture : on n'en sort que par un bouton ou la fin des envois (isShowing reste exact).
    private static func makeWindow(_ model: WaitModel) -> NSWindow {
        let w = NSWindow(contentRect: .zero, styleMask: [.titled], backing: .buffered, defer: false)
        w.title = Brand.name
        w.isReleasedWhenClosed = false
        w.level = .floating                 // jamais caché derrière une autre appli (mode barre de menus : ni Dock ni ⌘Tab)
        w.backgroundColor = NSColor(Socle.C.surface)
        let host = NSHostingView(rootView: WaitView(model: model) { c in model.choice = c })
        w.contentView = host
        w.setContentSize(host.fittingSize)
        if let main = NSApp.windows.first(where: { $0 !== w && $0.isVisible && $0.canBecomeMain }) {
            let f = main.frame
            w.setFrameOrigin(NSPoint(x: f.midX - w.frame.width / 2, y: f.midY - w.frame.height / 2))
        } else { w.socleCenter() }
        w.present()
        return w
    }
}
