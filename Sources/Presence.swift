// mCLOUD — icône de la barre de menus (silhouette monochrome « modèle », s'adapte au thème) et son menu.
// Pas de statusItem.menu : le menu est ouvert sous l'icône à la main (sinon il s'ouvre loin de l'icône avec plusieurs écrans).
import AppKit
import Combine

/// Où l'appli apparaît : Dock, barre de menus, ou les deux (préférence). Avec la barre de menus seule, fermer la fenêtre ne
/// quitte pas l'appli : les disques restent montés et la veille continue.
enum IconMode: String, CaseIterable, Identifiable {
    case dock, menubar, both
    var id: String { rawValue }
    var label: String { L("set.icon.\(rawValue)") }
    var showsDock: Bool { self != .menubar }
    var showsMenuBar: Bool { self != .dock }
    static let key = "iconMode"
    static var current: IconMode {
        get { IconMode(rawValue: UserDefaults.standard.string(forKey: key) ?? "") ?? .both }
        set { UserDefaults.standard.set(newValue.rawValue, forKey: key) }
    }
}

@MainActor
final class Presence: NSObject {
    static let shared = Presence()
    var openMain: (() -> Void)?
    private var item: NSStatusItem?
    private var bag = Set<AnyCancellable>()

    /// Applique la préférence : politique d'activation (Dock) et icône de la barre de menus.
    func apply() {
        let m = IconMode.current
        let wanted: NSApplication.ActivationPolicy = m.showsDock ? .regular : .accessory
        if NSApp.activationPolicy() != wanted { NSApp.setActivationPolicy(wanted) }
        if m.showsMenuBar { install() } else if let it = item { NSStatusBar.system.removeStatusItem(it); item = nil; bag.removeAll() }
    }

    private func install() {
        guard item == nil else { return }
        let it = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        item = it
        it.menu = nil
        it.button?.imagePosition = .imageOnly
        it.button?.target = self
        it.button?.action = #selector(clicked)
        it.button?.sendAction(on: [.leftMouseUp, .rightMouseUp])
        refreshIcon()
        Veille.shared.objectWillChange.sink { [weak self] in DispatchQueue.main.async { self?.refreshIcon() } }.store(in: &bag)
        Mounter.shared.objectWillChange.sink { [weak self] in DispatchQueue.main.async { self?.refreshIcon() } }.store(in: &bag)
        SyncStatus.shared.objectWillChange.sink { [weak self] in DispatchQueue.main.async { self?.refreshIcon() } }.store(in: &bag)
    }

    private func refreshIcon() {
        let s = syncSummary()
        item?.button?.image = Self.icon(alert: Veille.shared.unread > 0, active: Mounter.shared.anyActive, uploading: s.uploading)
        item?.button?.toolTip = s.line ?? "mCLOUD"
    }

    /// Verdict de synchronisation (même logique que la barre de la fenêtre) : ligne de menu / infobulle (nil = aucun état connu)
    /// et `uploading` = un compte envoie ou est en échec / disque plein (pastille sur l'icône).
    private func syncSummary() -> (line: String?, uploading: Bool) {
        let sync = SyncStatus.shared
        let all = Store.shared.accounts.compactMap { a in sync.state(a).map { (a, $0) } }
        if all.isEmpty { return (nil, false) }
        var n = 0, names: [String] = [], failed = 0, space = false, bad: [String] = []
        for (a, s) in all {
            switch s {
            case .uploading(let p, _): n += p; names.append(a.name)
            case .attention(let f, let o): failed += f; space = space || o; bad.append(a.name)
            default: break
            }
        }
        if sync.globalSafe { return (L("sync.menu.safe"), false) }
        if !names.isEmpty { return (L("sync.menu.uploading", n, names.joined(separator: ", ") as NSString), true) }
        // aucun envoi normal : échecs ou disque plein, avec les comptes concernés (la flèche reste affichée)
        if !bad.isEmpty { return ((space ? L("sync.nospace") : L("sync.failed", failed)) + " (" + bad.joined(separator: ", ") + ")", true) }
        let unknown = all.contains { if case .unknown = $0.1 { return true } else { return false } }
        return (L(unknown ? "sync.unknown" : "sync.notfull"), false)
    }

    /// Nuage blanc (modèle) ; plein quand un disque est monté, contour sinon ; point en haut à droite quand la veille a un signalement ;
    /// petite flèche vers le haut en bas à droite pendant un envoi (évidée dans le nuage plein pour rester lisible).
    static func icon(alert: Bool, active: Bool, uploading: Bool) -> NSImage {
        let img = NSImage(size: NSSize(width: 20, height: 18), flipped: false) { _ in
            let cloud = NSBezierPath()
            cloud.appendOval(in: NSRect(x: 2.5, y: 3.5, width: 7, height: 7))
            cloud.appendOval(in: NSRect(x: 6, y: 5.5, width: 8.5, height: 8.5))
            cloud.appendOval(in: NSRect(x: 11, y: 4, width: 6.5, height: 6.5))
            cloud.appendRoundedRect(NSRect(x: 4.5, y: 3.5, width: 11, height: 4), xRadius: 2, yRadius: 2)
            NSColor.black.setFill(); NSColor.black.setStroke()
            if active { cloud.fill() } else { cloud.lineWidth = 1.3; cloud.stroke() }
            if alert { NSBezierPath(ovalIn: NSRect(x: 14.5, y: 11.5, width: 5, height: 5)).fill() }
            if uploading {
                let arrow = NSBezierPath()
                arrow.move(to: NSPoint(x: 15, y: 9)); arrow.line(to: NSPoint(x: 19.5, y: 4.5)); arrow.line(to: NSPoint(x: 16.9, y: 4.5))
                arrow.line(to: NSPoint(x: 16.9, y: 0.5)); arrow.line(to: NSPoint(x: 13.1, y: 0.5)); arrow.line(to: NSPoint(x: 13.1, y: 4.5))
                arrow.line(to: NSPoint(x: 10.5, y: 4.5)); arrow.close()
                // détourage : retire le nuage autour de la flèche, puis la dessine pleine
                NSGraphicsContext.current?.compositingOperation = .clear
                arrow.lineWidth = 2.4; arrow.lineJoinStyle = .round; arrow.stroke()
                NSGraphicsContext.current?.compositingOperation = .sourceOver
                NSColor.black.setFill(); arrow.fill()
            }
            return true
        }
        img.isTemplate = true
        return img
    }

    /// Menu sous l'icône, placé selon l'écran de l'icône (Socle : `NSStatusItem.socleShow`).
    @objc private func clicked() { item?.socleShow(makeMenu()) }

    private func makeMenu() -> NSMenu {
        let m = NSMenu()
        func add(_ title: String, _ sel: Selector, _ obj: Any? = nil, symbol: String? = nil) {
            let i = NSMenuItem(title: title, action: sel, keyEquivalent: ""); i.target = self; i.representedObject = obj
            Self.decorate(i, symbol: symbol)
            m.addItem(i)
        }
        if let line = syncSummary().line {
            let i = NSMenuItem(title: line, action: nil, keyEquivalent: ""); i.isEnabled = false; m.addItem(i)
            m.addItem(.separator())
        }
        let accounts = Store.shared.accounts
        if accounts.isEmpty { let i = NSMenuItem(title: L("menu.none"), action: nil, keyEquivalent: ""); i.isEnabled = false; m.addItem(i) }
        for a in accounts {
            switch Mounter.shared.state(a) {
            case .on: add("\(L("acc.unmount")) \(a.name)", #selector(toggle(_:)), a.id, symbol: Providers.find(a.provider)?.symbol)
            case .starting, .healing: let i = NSMenuItem(title: "\(a.name) — \(L("acc.status.starting"))", action: nil, keyEquivalent: ""); i.isEnabled = false; Self.decorate(i, symbol: Providers.find(a.provider)?.symbol); m.addItem(i)
            default: add("\(L("acc.mount")) \(a.name)", #selector(toggle(_:)), a.id, symbol: Providers.find(a.provider)?.symbol)
            }
        }
        m.addItem(.separator())
        if Veille.shared.unread > 0 { add(L("menu.watch", Veille.shared.unread), #selector(openMainAction)) }
        add(L("menu.open"), #selector(openMainAction))
        let iconItem = NSMenuItem(title: L("set.icon"), action: nil, keyEquivalent: ""), sub = NSMenu()
        for mode in IconMode.allCases {
            let i = NSMenuItem(title: mode.label, action: #selector(chooseMode(_:)), keyEquivalent: ""); i.target = self
            i.representedObject = mode.rawValue; i.state = mode == IconMode.current ? .on : .off; sub.addItem(i)
        }
        iconItem.submenu = sub; m.addItem(iconItem)
        add(L("about.menu"), #selector(about))
        add(L("menu.quit"), #selector(quit))
        return m
    }

    /// Pictogramme du service à gauche du titre. `NSMenuItem.image` n'est pas affiché dans ce menu (macOS 27) : l'image est donc
    /// insérée dans le titre lui-même (pièce jointe de texte), en couleur de texte de menu.
    private static func decorate(_ item: NSMenuItem, symbol: String?) {
        guard let symbol, let base = NSImage(systemSymbolName: symbol, accessibilityDescription: nil) else { return }
        let cfg = NSImage.SymbolConfiguration(pointSize: 15, weight: .regular).applying(.init(paletteColors: [.labelColor]))
        guard let img = base.withSymbolConfiguration(cfg) else { return }
        let att = NSTextAttachment()
        att.image = img
        let h: CGFloat = 16, w = img.size.width / max(img.size.height, 1) * h
        att.bounds = NSRect(x: 0, y: -4, width: w, height: h)
        let out = NSMutableAttributedString(attachment: att)
        out.append(NSAttributedString(string: "  " + item.title, attributes: [.font: NSFont.menuFont(ofSize: 0)]))
        item.attributedTitle = out
    }

    @objc private func toggle(_ s: NSMenuItem) {
        guard let id = s.representedObject as? UUID, let a = Store.shared.accounts.first(where: { $0.id == id }) else { return }
        Task { if case .on = Mounter.shared.state(a) { await Mounter.shared.safeUnmount(a) } else { await Mounter.shared.mount(a) } }
    }
    @objc private func chooseMode(_ s: NSMenuItem) {
        guard let raw = s.representedObject as? String, let mode = IconMode(rawValue: raw) else { return }
        IconMode.current = mode
        apply()
        if mode == .dock { openMain?() }   // plus d'icône ici : la fenêtre reste accessible par le Dock
    }
    @objc private func openMainAction() { openMain?() }
    @objc private func about() { About.show() }
    @objc private func quit() { NSApp.terminate(nil) }
}
