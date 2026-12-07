// mCLOUD — « Copier le lien de partage » dans le clic droit du Finder (service macOS), pour les fichiers des disques montés.
import AppKit

@MainActor
final class ShareLink: NSObject {
    static let shared = ShareLink()

    @objc func copyLink(_ pboard: NSPasteboard, userData: String, error: AutoreleasingUnsafeMutablePointer<NSString>) {
        guard let url = (pboard.readObjects(forClasses: [NSURL.self], options: nil) as? [URL])?.first else { return }
        let path = url.path
        Task { await copy(path) }
    }

    private func copy(_ path: String) async {
        for a in Store.shared.accounts {
            guard case .on(let root) = Mounter.shared.state(a), path.hasPrefix(root + "/") else { continue }
            if a.encrypted { show(L("link.fail"), L("link.encrypted")); return }
            let rel = String(path.dropFirst(root.count + 1)).precomposedStringWithCanonicalMapping
            let r = await Rclone.run(["link", "\(a.remote):\(rel)"], timeout: 60)
            if r.code == 0, let link = r.out.split(whereSeparator: \.isNewline).last(where: { $0.hasPrefix("http") }) {
                NSPasteboard.general.clearContents()
                NSPasteboard.general.setString(String(link), forType: .string)
                show(L("link.done"), L("link.public") + "\n\n" + link)
            } else {
                show(L("link.fail"), Rclone.lastLine(r.out))
            }
            return
        }
        show(L("link.fail"), L("link.outside"))
    }

    private func show(_ title: String, _ text: String) {
        NSApp.activate(ignoringOtherApps: true)
        let alert = NSAlert()
        alert.messageText = title
        alert.informativeText = text
        alert.runModal()
    }
}
