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
        Updater.shared.start(busy: { Mounter.shared.states.values.contains { $0 == .starting || $0 == .healing } })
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

    /// Démonte proprement les disques avant de quitter.
    func applicationShouldTerminate(_ s: NSApplication) -> NSApplication.TerminateReply {
        guard Mounter.shared.anyActive else { return .terminateNow }
        Task { await Mounter.shared.unmountAll(); NSApp.reply(toApplicationShouldTerminate: true) }
        return .terminateLater
    }
}
