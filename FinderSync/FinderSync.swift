// mCLOUD — extension Finder : « copier le lien de partage » directement dans le clic droit des disques montés.
// Le travail reste dans l'application, appelée par son service macOS.
import Cocoa
import FinderSync

@objc(MCloudFinderSync)
final class MCloudFinderSync: FIFinderSync {
    override init() {
        super.init()
        refresh()
        for n in [NSWorkspace.didMountNotification, NSWorkspace.didUnmountNotification] {
            NSWorkspace.shared.notificationCenter.addObserver(self, selector: #selector(refresh), name: n, object: nil)
        }
    }

    /// Seuls les disques servis par le serveur WebDAV local de mCLOUD sont concernés.
    @objc private func refresh() {
        let volumes = FileManager.default.mountedVolumeURLs(includingResourceValuesForKeys: [.volumeURLForRemountingKey]) ?? []
        FIFinderSyncController.default().directoryURLs = Set(volumes.filter {
            (try? $0.resourceValues(forKeys: [.volumeURLForRemountingKey]))?.volumeURLForRemounting?.host == "127.0.0.1"
        })
    }

    override func menu(for kind: FIMenuKind) -> NSMenu? {
        guard kind == .contextualMenuForItems else { return nil }
        let titles = ["fr": "mCLOUD : copier le lien de partage", "es": "mCLOUD: copiar enlace para compartir", "it": "mCLOUD: copia link di condivisione"]
        let language = String((Locale.preferredLanguages.first ?? "en").prefix(2))
        let menu = NSMenu()
        let item = menu.addItem(withTitle: titles[language] ?? "mCLOUD: Copy Share Link", action: #selector(copyLink(_:)), keyEquivalent: "")
        item.image = NSImage(systemSymbolName: "link", accessibilityDescription: nil)
        return menu
    }

    @objc func copyLink(_ sender: Any?) {
        guard let url = FIFinderSyncController.default().selectedItemURLs()?.first,
              let service = Bundle.main.object(forInfoDictionaryKey: "MCServiceName") as? String else { return }
        let pasteboard = NSPasteboard.withUniqueName()
        pasteboard.writeObjects([url as NSURL])
        if !NSPerformService(service, pasteboard) { NSLog("mCLOUD : service « %@ » indisponible", service) }
    }
}
