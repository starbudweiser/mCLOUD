// mCLOUD — point d'entrée : fenêtre, barre de menus, montage au lancement, veille et mise à jour.
import AppKit
import SwiftUI

@main
struct MCloudMain {
    static func main() {
        let app = NSApplication.shared
        let delegate = AppDelegate()
        app.delegate = delegate
        withExtendedLifetime(delegate) { app.run() }
    }
}

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate, NSWindowDelegate {
    private var window: NSWindow?

    func applicationDidFinishLaunching(_ n: Notification) {
        Socle.apply(.dark)
        Socle.brand("mCLOUD", color: Color(nsColor: BrandStyle.color))
        Presence.shared.openMain = { [weak self] in self?.showMain() }
        Presence.shared.apply()
        NSApp.servicesProvider = ShareLink.shared
        NSUpdateDynamicServices()
        Mounter.shared.startMonitoring()
        SyncStatus.shared.start()
        Veille.shared.start()
        let mountBusy = { Mounter.shared.states.values.contains { $0 == .starting || $0 == .healing } }
        Updater.shared.start(busy: { mountBusy() || SyncStatus.shared.hasPendingWork }, mountBusy: mountBusy)
        if !CommandLine.arguments.contains("--silent") { showMain() }
        Task { await Mounter.shared.mountAtLaunch() }
    }

    func showMain() {
        if window == nil {
            let w = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 780, height: 520), styleMask: [.titled, .closable, .miniaturizable, .resizable],
                             backing: .buffered, defer: false)
            w.title = "mCLOUD"
            w.isOpaque = true
            w.backgroundColor = NSColor(Socle.C.bg)
            w.minSize = NSSize(width: 720, height: 460)
            w.isReleasedWhenClosed = false
            let host = NSHostingView(rootView: RootView())
            host.sizingOptions = []   // la fenêtre garde sa taille d'un onglet à l'autre
            w.contentView = host
            WindowChrome.apply(w)
            w.delegate = self
            w.setFrameAutosaveName("mCLOUDMain")
            if !w.setFrameUsingName("mCLOUDMain") { w.socleCenter() }
            window = w
        }
        if CommandLine.arguments.contains("--discret") { window?.orderBack(nil) } else { window?.present() }   // essais : sans prendre le focus
        placeButtons()
    }

    // Bandeau de titre : macOS replace les boutons de fenêtre, on les recentre.
    private func placeButtons() { DispatchQueue.main.async { [weak self] in if let w = self?.window { WindowChrome.placeButtons(w) } } }
    func windowDidResize(_ n: Notification) { if let w = window { WindowChrome.placeButtons(w) } }
    func windowDidBecomeKey(_ n: Notification) { placeButtons() }
    func windowDidResignKey(_ n: Notification) { placeButtons() }
    func windowDidExitFullScreen(_ n: Notification) { placeButtons() }

    func applicationShouldTerminateAfterLastWindowClosed(_ s: NSApplication) -> Bool { false }
    func applicationShouldHandleReopen(_ s: NSApplication, hasVisibleWindows: Bool) -> Bool { showMain(); return true }

    /// Vrai entre `.terminateLater` et la réponse : la sortie attend les envois.
    static private(set) var quitting = false
    /// Sortie confirmée demandée par le système (extinction, fermeture de session) : pas de remplacement de l'appli.
    private var systemQuit = false

    /// Attend la fin des envois puis démonte avant de quitter. Extinction / fermeture de session : sans Annuler, 30 s au plus.
    func applicationShouldTerminate(_ s: NSApplication) -> NSApplication.TerminateReply {
        // raison lue tout de suite : l'événement Apple courant ne vaut que pendant cet appel
        let reason = NSAppleEventManager.shared().currentAppleEvent?.attributeDescriptor(forKeyword: AEKeyword(QuitKind.reasonKeyword))?.enumCodeValue
        let kind = QuitKind.from(reason: reason)
        // voulus ou encore suivis (démarrage, reconnexion : état inconnu dans le panneau)
        let accounts = Store.shared.accounts.filter { Mounter.shared.isWanted($0.id) || SyncStatus.shared.live[$0.id] != nil }
        guard !accounts.isEmpty || Mounter.shared.anyActive else { systemQuit = kind == .system; return .terminateNow }
        if Self.quitting {
            // second ⌘Q pendant l'attente : le premier répondra ; on remontre son panneau
            guard kind == .system else { SyncWait.revealQuit(); return .terminateCancel }
            // extinction pendant une sortie en attente : jamais refusée ; l'attente passe à 30 s sans Annuler,
            // et le reply(true) de la première demande termine le processus (les deux demandes avec lui)
            SyncWait.escalateToSystem()
            return .terminateLater
        }
        Self.quitting = true
        systemQuit = kind == .system
        SyncWait.resetEscalation()
        Task {
            let r = await SyncWait.until(accounts, mode: kind == .system ? .quitSystem : .quitUser)
            if r == .cancelled, !SyncWait.systemEscalated {   // Annuler juste avant l'extinction : on sort quand même
                Updater.shared.cancelPendingSwap()
                Self.quitting = false
                NSApp.reply(toApplicationShouldTerminate: false)
                return
            }
            await Mounter.shared.unmountAll()   // Arrêter quand même : le cache des non envoyés est gardé
            NSApp.reply(toApplicationShouldTerminate: true)
        }
        return .terminateLater
    }

    /// Sortie certaine (avec ou sans montage) : la mise à jour préparée peut remplacer l'appli,
    /// sauf pendant une extinction / fermeture de session (session démontée en plein remplacement) : elle reste proposée au prochain lancement.
    func applicationWillTerminate(_ n: Notification) {
        if systemQuit || SyncWait.systemEscalated { Updater.shared.cancelPendingSwap() } else { Updater.shared.launchPendingSwap() }
    }
}
