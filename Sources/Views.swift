// mCLOUD — interface (design Socle) : comptes, veille, réglages.
import AppKit
import ServiceManagement
import SwiftUI
import FinderSync

extension View { func btnWidth(_ w: CGFloat) -> some View { frame(width: w) } }

enum Tab: CaseIterable { case accounts, watch, settings
    var key: String { switch self { case .accounts: "tab.accounts"; case .watch: "tab.watch"; case .settings: "tab.settings" } }
}

struct RootView: View {
    @ObservedObject private var veille = Veille.shared
    @State private var tab: Tab = .accounts
    @AppStorage("showStatusBar") private var showStatusBar = true

    var body: some View {
        VStack(spacing: 0) {
            TitleBand(name: "mCLOUD") {
                ForEach(Tab.allCases, id: \.self) { t in
                    Button { tab = t } label: {
                        HStack(spacing: 6) {
                            Text(L(t.key))
                            if t == .watch, veille.unread > 0 { Text("\(veille.unread)").socle(Socle.T.caption).padding(.horizontal, 5).background(Socle.C.warning, in: Capsule()).foregroundStyle(Socle.C.bg) }
                        }
                    }.buttonStyle(SocleButtonStyle(tab == t ? .primary : .secondary, height: WindowChrome.buttonHeight)).btnWidth(104)
                }
            }
            Group {
                switch tab {
                case .accounts: AccountsView()
                case .watch: VeilleView()
                case .settings: SettingsView()
                }
            }.frame(maxWidth: .infinity, maxHeight: .infinity)
            if showStatusBar { StatusBar() }
        }
        .background(Socle.C.bg)
        .ignoresSafeArea(.container, edges: .top)
    }
}

// MARK: Comptes

struct AccountsView: View {
    @ObservedObject private var store = Store.shared
    @ObservedObject private var mounter = Mounter.shared
    @ObservedObject private var sync = SyncStatus.shared
    @State private var adding = false
    @State private var editing: Account?
    @State private var authorizing: Account?
    @State private var imported: Int?

    var body: some View {
        VStack(alignment: .leading, spacing: Socle.M.space3) {
            HStack {
                if Importer.available { Button(L("acc.import")) { imported = Importer.run() }.buttonStyle(SocleButtonStyle(.secondary)).btnWidth(230) }
                if let n = imported { Text(L("acc.import.done", n)).socle(Socle.T.meta).foregroundStyle(Socle.C.textMuted) }
                Spacer()
            }
            .frame(height: Importer.available ? Socle.M.sizeControlLg : 0)
            ScrollView {
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 320), spacing: Socle.M.space3)], spacing: Socle.M.space3) {
                    ForEach(store.accounts) { a in card(a) }
                    addCard
                }
            }
        }
        .padding(Socle.M.space4)
        .sheet(isPresented: $adding) { AddAccountView() }
        .sheet(item: $editing) { EditAccountView(account: $0) }
        .sheet(item: $authorizing) { AddAccountView(existing: $0) }
    }

    /// Dernière carte de la grille : ajoute un compte (la liste n'a jamais de coin vide).
    private var addCard: some View {
        Button { adding = true } label: {
            VStack(spacing: Socle.M.space2) {
                Image(systemName: "plus.circle").font(.system(size: 26)).foregroundStyle(Socle.C.accentText)
                Text(L("acc.add")).socle(Socle.T.title).foregroundStyle(Socle.C.textStrong)
                if store.accounts.isEmpty { Text(L("acc.empty.body")).socle(Socle.T.meta).foregroundStyle(Socle.C.textMuted).multilineTextAlignment(.center).padding(.horizontal, Socle.M.space3) }
            }
            .frame(maxWidth: .infinity, minHeight: 112)
            .background(Socle.C.bgInset)
            .overlay(Rectangle().strokeBorder(Socle.C.borderStrong, style: StrokeStyle(lineWidth: 1, dash: [5, 4])))
            .contentShape(Rectangle())
        }.buttonStyle(.plain)
    }

    /// Carte d'un compte : identité (une seule ligne), menu « … », état et action principale.
    private func card(_ a: Account) -> some View {
        let p = Providers.find(a.provider)
        let st = mounter.state(a)
        let sub = [p?.name ?? a.provider, a.encrypted ? L("acc.encrypted") : nil].compactMap { $0 }.joined(separator: " · ")
        return VStack(alignment: .leading, spacing: Socle.M.space3) {
            HStack(spacing: Socle.M.space3) {
                Image(systemName: p?.symbol ?? "cloud").font(.system(size: 24)).frame(width: 32).foregroundStyle(Socle.C.accentText)
                VStack(alignment: .leading, spacing: 2) {
                    Text(a.name).socle(Socle.T.title).foregroundStyle(Socle.C.textStrong).socleRowName(a.name)
                    Text(sub).socle(Socle.T.meta).foregroundStyle(Socle.C.textSubtle).socleRowName(sub)
                }
                Spacer(minLength: 0)
                Menu {
                    if case .on = st { Button(L("acc.unmount")) { Task { await mounter.safeUnmount(a) } } }
                    Button(L("acc.edit")) { editing = a }
                } label: { Image(systemName: "ellipsis").frame(width: 28, height: 28) }
                    .menuStyle(.borderlessButton).menuIndicator(.hidden).frame(width: 36)
            }
            Spacer(minLength: 0)
            if !a.pending, let s = sync.state(a) {
                // état de synchronisation propre à ce compte (même libellé que la barre d'état)
                Text(SyncLabel.text(s, sync.live[a.id]))
                    .socle(Socle.T.meta).foregroundStyle(SyncLabel.color(s)).lineLimit(1)
                    .help(SyncLabel.tip(s, sync.live[a.id]))
            }
            HStack(spacing: Socle.M.space2) {
                Group {
                    if a.pending { Text(a.hint.isEmpty ? L("acc.pending") : a.hint).socle(Socle.T.meta).foregroundStyle(Socle.C.warning).socleRowName(a.hint) }
                    else { status(st) }
                }
                Spacer(minLength: 0)
                Group {
                    if a.pending { Button(L("acc.authorize")) { authorizing = a }.buttonStyle(SocleButtonStyle(.primary)) }
                    else {
                        switch st {
                        case .on(let path): Button(L("acc.open")) { NSWorkspace.shared.open(URL(fileURLWithPath: path)) }.buttonStyle(SocleButtonStyle(.secondary))
                        case .starting, .healing: ProgressView().controlSize(.small)
                        default: Button(L("acc.mount")) { Task { await mounter.mount(a) } }.buttonStyle(SocleButtonStyle(.primary))
                        }
                    }
                }.frame(width: 110)
            }
        }
        .padding(Socle.M.space3).frame(maxWidth: .infinity, minHeight: 112, alignment: .leading)
        .background(Socle.C.surface)
        .overlay(Rectangle().stroke(Socle.C.border, lineWidth: 1))
    }

    @ViewBuilder private func status(_ s: MountState) -> some View {
        switch s {
        case .off: Text(L("acc.status.off")).socle(Socle.T.meta).foregroundStyle(Socle.C.textSubtle)
        case .starting: Text(L("acc.status.starting")).socle(Socle.T.meta).foregroundStyle(Socle.C.textMuted)
        case .healing: Text(L("acc.status.heal")).socle(Socle.T.meta).foregroundStyle(Socle.C.warning)
        case .on: Label(L("acc.status.on"), systemImage: "circle.fill").socle(Socle.T.meta).foregroundStyle(Socle.C.success)
        case .error(let e): Text(L("acc.status.error", e)).socle(Socle.T.meta).foregroundStyle(Socle.C.danger).socleRowName(e)
        }
    }
}

struct LabeledField: View {
    let label: String
    @Binding var text: String
    var secret = false
    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(label).socle(Socle.T.label).foregroundStyle(Socle.C.textMuted)
            if secret { SecureField("", text: $text).socleField() } else { TextField("", text: $text).socleField() }
        }
    }
}

struct AddAccountView: View {
    @Environment(\.dismiss) private var dismiss
    var existing: Account? = nil
    @State private var provider: Provider?
    @State private var name = ""
    @State private var values: [String: String] = [:]
    @State private var encrypt = false
    @State private var cryptPw = ""
    @State private var atLogin = false
    @State private var busy = false
    @State private var error = ""
    @State private var codeHelp: String?
    @State private var code = ""
    @State private var codeCont: CheckedContinuation<String?, Never>?

    var body: some View {
        VStack(alignment: .leading, spacing: Socle.M.space3) {
            Text(L("add.title")).socle(Socle.T.heading).foregroundStyle(Socle.C.textStrong)
            if provider == nil {
                Text(L("add.provider")).socle(Socle.T.label).foregroundStyle(Socle.C.textMuted)
                ScrollView {
                    LazyVGrid(columns: [GridItem(.adaptive(minimum: 150), spacing: Socle.M.space2)], spacing: Socle.M.space2) {
                        ForEach(Providers.all) { p in
                            Button { pick(p) } label: {
                                HStack { Image(systemName: p.symbol); Text(p.name); Spacer() }.frame(maxWidth: .infinity)
                            }.buttonStyle(SocleButtonStyle(.secondary))
                        }
                    }
                }
            } else if let p = provider {
                ScrollView { VStack(alignment: .leading, spacing: Socle.M.space3) {
                    HStack { Image(systemName: p.symbol).foregroundStyle(Socle.C.accentText); Text(p.name).socle(Socle.T.title).foregroundStyle(Socle.C.textStrong)
                        Spacer(); if !busy, existing == nil { Button(L("add.provider")) { provider = nil }.buttonStyle(SocleButtonStyle(.tertiary)).btnWidth(120) } }
                    LabeledField(label: L("add.name"), text: $name)
                    ForEach(p.fields) { f in LabeledField(label: L(f.label), text: binding(f.key), secret: f.secret) }
                    if p.oauth { Text(L("add.oauth.hint")).socle(Socle.T.meta).foregroundStyle(Socle.C.textSubtle) }
                    Toggle(L("add.encrypt"), isOn: $encrypt).toggleStyle(.checkbox).socle(Socle.T.body)
                    if encrypt {
                        LabeledField(label: L("add.encrypt.pw"), text: $cryptPw, secret: true)
                        Text(L("add.encrypt.hint")).socle(Socle.T.meta).foregroundStyle(Socle.C.warning)
                    }
                    Toggle(L("add.login"), isOn: $atLogin).toggleStyle(.checkbox).socle(Socle.T.body)
                    if let h = codeHelp {
                        VStack(alignment: .leading, spacing: 4) {
                            Text(h.isEmpty ? L("add.2fa") : h).socle(Socle.T.body).foregroundStyle(Socle.C.textStrong)
                            HStack { TextField("", text: $code).socleField(); Button(L("add.2fa.ok")) { codeHelp = nil; codeCont?.resume(returning: code); codeCont = nil; code = "" }.buttonStyle(SocleButtonStyle(.primary)).btnWidth(110) }
                        }
                    }
                    if !error.isEmpty { Text(error).socle(Socle.T.body).foregroundStyle(Socle.C.danger) }
                } }
            }
            HStack {
                if busy { ProgressView().controlSize(.small); Text(L("add.connecting")).socle(Socle.T.meta).foregroundStyle(Socle.C.textMuted) }
                Spacer()
                Button(L("add.cancel")) { codeCont?.resume(returning: nil); dismiss() }.buttonStyle(SocleButtonStyle(.secondary)).btnWidth(110)
                if provider != nil { Button(L("add.connect")) { connect() }.buttonStyle(SocleButtonStyle(.primary)).btnWidth(150).disabled(busy) }
            }
        }
        .padding(Socle.M.space5).frame(width: 560, height: 560).background(Socle.C.surface)
        .onAppear {
            guard let e = existing, provider == nil, let p = Providers.find(e.provider) else { return }
            pick(p); name = e.name; atLogin = e.atLogin
            if !e.hint.isEmpty, let f = p.fields.first(where: { $0.key == "user" || $0.key == "apple_id" }) { values[f.key] = e.hint }
        }
    }

    private func pick(_ p: Provider) { provider = p; name = p.name; values = [:]; error = "" }
    private func binding(_ k: String) -> Binding<String> { Binding(get: { values[k] ?? "" }, set: { values[k] = $0 }) }

    private func connect() {
        guard let p = provider else { return }
        let missing = p.fields.contains { !$0.optional && (values[$0.key] ?? "").isEmpty } || name.trimmingCharacters(in: .whitespaces).isEmpty || (encrypt && cryptPw.isEmpty)
        if missing { error = L("add.required"); return }
        error = ""; busy = true
        var acc = existing ?? Account(name: name, remote: "", provider: p.id)
        acc.name = name.trimmingCharacters(in: .whitespaces); acc.remote = Store.shared.uniqueRemote(p.id); acc.provider = p.id
        acc.encrypted = encrypt; acc.atLogin = atLogin; acc.pending = false
        Task {
            do {
                try await Rclone.createRemote(name: acc.remote, provider: p, values: values) { help in
                    await withCheckedContinuation { c in codeCont = c; codeHelp = help }
                }
                if encrypt { Keychain.set(acc.id.uuidString, cryptPw) }
                if existing != nil { Store.shared.update(acc) } else { Store.shared.add(acc) }
                dismiss()
            } catch {
                busy = false
                let m = error.localizedDescription
                self.error = m == "—" ? "" : L("add.error", m)
            }
        }
    }
}

struct EditAccountView: View {
    @Environment(\.dismiss) private var dismiss
    @State var account: Account
    @State private var confirm = false
    @State private var clientID = ""
    @State private var clientSecret = ""
    @State private var busy = false
    @State private var error = ""
    @State private var waitText = ""          // réautorisation en attente des envois
    @State private var waitCancel = CancelFlag()
    init(account: Account) { _account = State(initialValue: account) }

    var body: some View {
        VStack(alignment: .leading, spacing: Socle.M.space3) {
            Text(L("edit.title")).socle(Socle.T.heading).foregroundStyle(Socle.C.textStrong)
            HStack(alignment: .top, spacing: Socle.M.space5) {
            VStack(alignment: .leading, spacing: Socle.M.space3) {
            LabeledField(label: L("add.name"), text: $account.name)
            Toggle(L("add.login"), isOn: $account.atLogin).toggleStyle(.checkbox).socle(Socle.T.body)
            Text(L("edit.cache")).socle(Socle.T.title).foregroundStyle(Socle.C.textStrong).padding(.top, Socle.M.space2)
            Picker("", selection: $account.cacheMode) {
                Text(L("edit.mode.minimal")).tag("minimal"); Text(L("edit.mode.balanced")).tag("balanced"); Text(L("edit.mode.offline")).tag("offline")
            }.pickerStyle(.segmented).labelsHidden()
            Text(L("edit.mode.hint." + account.cacheMode)).socle(Socle.T.meta).foregroundStyle(Socle.C.textSubtle)
            if account.cacheMode == "offline" {
                Stepper("\(L("edit.cache.gb")) : \(account.cacheGB)", value: $account.cacheGB, in: 1...500).socle(Socle.T.body)
                Stepper("\(L("edit.cache.days")) : \(account.cacheDays)", value: $account.cacheDays, in: 1...365).socle(Socle.T.body)
            }
            }.frame(maxWidth: .infinity, alignment: .topLeading)
            if oauthProvider != nil {
              VStack(alignment: .leading, spacing: Socle.M.space3) {
                Text(L("edit.oauth")).socle(Socle.T.title).foregroundStyle(Socle.C.textStrong)
                LabeledField(label: L("f.client_id"), text: $clientID)
                LabeledField(label: L("f.client_secret"), text: $clientSecret, secret: true)
                Text(L("edit.oauth.hint")).socle(Socle.T.meta).foregroundStyle(Socle.C.textSubtle)
                HStack {
                    Button(L("edit.oauth.apply")) { reauthorize() }.buttonStyle(SocleButtonStyle(.secondary)).btnWidth(140)
                        .disabled(busy || clientID.trimmingCharacters(in: .whitespaces).isEmpty || clientSecret.trimmingCharacters(in: .whitespaces).isEmpty)
                    if busy { ProgressView().controlSize(.small); Text(waitText.isEmpty ? L("add.connecting") : waitText).socle(Socle.T.meta).foregroundStyle(Socle.C.textMuted).lineLimit(3) }
                    if busy && !waitText.isEmpty { Button(L("wait.cancel")) { waitCancel.on = true }.buttonStyle(SocleButtonStyle(.secondary)).btnWidth(110) }
                    if account.provider == "gdrive" { Spacer(); Link(L("edit.oauth.guide"), destination: URL(string: "https://rclone.org/drive/#making-your-own-client-id")!).socle(Socle.T.meta) }
                }
                if !error.isEmpty { Text(error).socle(Socle.T.meta).foregroundStyle(Socle.C.danger).lineLimit(3) }
              }.frame(maxWidth: .infinity, alignment: .topLeading)
            }
            }
            Spacer(minLength: 0)
            HStack {
                Button(L("edit.delete")) { confirm = true }.buttonStyle(SocleButtonStyle(.tertiary)).foregroundStyle(Socle.C.danger).btnWidth(200).disabled(busy)
                Spacer()
                Button(L("add.cancel")) { dismiss() }.buttonStyle(SocleButtonStyle(.secondary)).btnWidth(110).disabled(busy)
                Button(L("edit.save")) { if oauthProvider != nil && !clientID.trimmingCharacters(in: .whitespaces).isEmpty && !clientSecret.trimmingCharacters(in: .whitespaces).isEmpty { Store.shared.update(account); reauthorize() } else { Store.shared.update(account); dismiss() } }.buttonStyle(SocleButtonStyle(.primary)).btnWidth(130).disabled(busy)
            }
        }
        .padding(Socle.M.space5).frame(width: oauthProvider == nil ? 520 : 700, height: oauthProvider == nil ? 400 : 430).background(Socle.C.surface)
        .confirmationDialog(L("edit.delete.confirm"), isPresented: $confirm) {
            Button(L("edit.delete"), role: .destructive) {
                Task { await Mounter.shared.discard(account); await Rclone.deleteRemote(account.remote); Store.shared.remove(account); dismiss() }
            }
        } message: {
            let n = unsentCount
            if n > 0 { Text(L("edit.delete.unsent", n)) }
        }
        .interactiveDismissDisabled(busy)
    }

    /// Fichiers qui seraient perdus à la suppression.
    private var unsentCount: Int {
        SyncRules.unsentCount(state: SyncStatus.shared.state(account), vfs: SyncStatus.shared.live[account.id]?.vfs)
    }

    /// Comptes autorisés par le navigateur qui acceptent un identifiant d'application personnel (sans autre champ obligatoire).
    private var oauthProvider: Provider? {
        guard !account.pending, let p = Providers.find(account.provider), p.oauth,
              p.fields.contains(where: { $0.key == "client_id" }), p.fields.allSatisfy(\.optional) else { return nil }
        return p
    }

    /// Nouvelle autorisation sous un nouveau nom rclone ; l'ancienne définition n'est supprimée qu'en cas de succès.
    /// Le cache (non envoyés compris) est déplacé sous le nouveau nom ; s'il ne peut l'être, la réautorisation est annulée.
    private func reauthorize() {
        guard let p = oauthProvider else { return }
        let values = ["client_id": clientID.trimmingCharacters(in: .whitespaces), "client_secret": clientSecret.trimmingCharacters(in: .whitespaces)]
        let remote = Store.shared.uniqueRemote(p.id)
        error = ""; busy = true
        Task {
            do {
                try await Rclone.createRemote(name: remote, provider: p, values: values) { _ in nil }
                let wanted = Mounter.shared.isWanted(account.id)   // monté, en reconnexion ou en erreur (jeton expiré) : remonté après
                if case .on = Mounter.shared.states[account.id] {
                    // on laisse partir ce qui peut partir ; un échec (jeton expiré) ne bloque pas : le cache suit le compte
                    waitCancel.on = false
                    waitText = L("reauth.waiting", 0)
                    let flag = waitCancel
                    let r = await SyncWait.loop([account], limit: nil, blockedStops: true, update: { o, n in
                        waitText = o == .blocked ? L("wait.failed") : L("reauth.waiting", n)
                    }, cancelled: { flag.on })
                    waitText = ""
                    if r == .cancelled {
                        await Rclone.deleteRemote(remote)
                        busy = false
                        return
                    }
                }
                await Mounter.shared.unmount(account)
                let old = account.remote
                // le cache rclone porte le nom du remote : on le déplace pour que les non envoyés partent sous le nouveau nom
                // (chiffré : rclone sert « mccrypt: », chemin inchangé)
                if !account.encrypted {
                    let cache = Rclone.cacheDir.appendingPathComponent(account.id.uuidString)
                    do { try CacheMigration.migrate(cache: cache, from: old, to: remote) } catch let e {
                        try? CacheMigration.migrate(cache: cache, from: remote, to: old)   // retour à l'état d'avant, autant que possible
                        await Rclone.deleteRemote(remote)
                        if wanted { await Mounter.shared.mount(account) }
                        busy = false
                        self.error = L("reauth.cachefail", e.localizedDescription)
                        return
                    }
                }
                account.remote = remote
                Store.shared.update(account)
                await Rclone.deleteRemote(old)
                if wanted { await Mounter.shared.mount(account) }
                dismiss()
            } catch {
                busy = false
                self.error = L("add.error", error.localizedDescription)
            }
        }
    }
}

/// Drapeau d'annulation partagé avec la boucle d'attente.
final class CancelFlag { var on = false }

// MARK: Veille

struct VeilleView: View {
    @ObservedObject private var veille = Veille.shared
    private static let df: DateFormatter = { let f = DateFormatter(); f.dateStyle = .medium; f.timeStyle = .short; return f }()

    var body: some View {
        VStack(alignment: .leading, spacing: Socle.M.space3) {
            Text(L("watch.title")).socle(Socle.T.heading).foregroundStyle(Socle.C.textStrong)
            Text(L("watch.intro")).socle(Socle.T.body).foregroundStyle(Socle.C.textMuted)
            HStack(spacing: Socle.M.space2) {
                Button(veille.running ? L("watch.running") : L("watch.run")) { Task { await veille.run() } }.buttonStyle(SocleButtonStyle(.primary)).btnWidth(170).disabled(veille.running)
                Button(L("watch.markread")) { veille.markAllRead() }.buttonStyle(SocleButtonStyle(.secondary)).btnWidth(190).disabled(veille.unread == 0)
                Button(L("watch.report")) { NSWorkspace.shared.open(veille.reportURL) }.buttonStyle(SocleButtonStyle(.secondary)).btnWidth(170)
            }.frame(maxWidth: .infinity)
            Text(veille.last.map { L("watch.last", Self.df.string(from: $0)) } ?? L("watch.never")).socle(Socle.T.meta).foregroundStyle(Socle.C.textSubtle).lineLimit(1)
            if veille.findings.isEmpty {
                VStack(spacing: Socle.M.space2) {
                    Image(systemName: "checkmark.circle").font(.system(size: 28)).foregroundStyle(Socle.C.success)
                    Text(L("watch.empty")).socle(Socle.T.body).foregroundStyle(Socle.C.text)
                }.frame(maxWidth: .infinity, maxHeight: .infinity).background(Socle.C.surface, in: RoundedRectangle(cornerRadius: Socle.M.radiusMd))
            } else {
                ScrollView { VStack(spacing: Socle.M.space2) { ForEach(veille.findings) { f in item(f) } } }
            }
        }.padding(Socle.M.space4).frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    }

    private func item(_ f: Veille.Finding) -> some View {
        let color: Color = f.kind == .code ? Socle.C.danger : f.kind == .user ? Socle.C.warning : Socle.C.accentText
        let label = f.kind == .code ? L("watch.kind.code") : f.kind == .user ? L("watch.kind.user") : L("watch.kind.info")
        return VStack(alignment: .leading, spacing: 4) {
            HStack {
                Text(label).socle(Socle.T.labelStrong).foregroundStyle(color)
                Text(f.service).socle(Socle.T.label).foregroundStyle(Socle.C.textStrong)
                if !f.read && f.kind != .info { Circle().fill(color).frame(width: 6, height: 6) }
                Spacer()
                Text(Self.df.string(from: f.date)).socle(Socle.T.meta).foregroundStyle(Socle.C.textSubtle)
            }
            Text(f.title).socle(Socle.T.body).foregroundStyle(Socle.C.text)
            if !f.detail.isEmpty { Text(f.detail).socle(Socle.T.meta).foregroundStyle(Socle.C.textMuted).textSelection(.enabled) }
            if let u = f.url, let url = URL(string: u) { Link(u, destination: url).socle(Socle.T.meta) }
        }
        .padding(Socle.M.space3).frame(maxWidth: .infinity, alignment: .leading).background(Socle.C.surface, in: RoundedRectangle(cornerRadius: Socle.M.radiusMd))
    }
}

// MARK: Réglages

struct SettingsView: View {
    @State private var login = SMAppService.mainApp.status == .enabled
    @State private var engine = ""
    @State private var iconMode = IconMode.current
    @State private var finderOn = FIFinderSyncController.isExtensionEnabled
    @ObservedObject private var upd = Updater.shared
    @AppStorage("autoUpdate") private var auto = true
    @AppStorage("showStatusBar") private var showStatusBar = true

    var body: some View {
        VStack(spacing: Socle.M.space3) {
                HStack(alignment: .top, spacing: Socle.M.space3) {
                    card(L("set.general")) {
                        Toggle(L("set.login"), isOn: $login).toggleStyle(.checkbox).socle(Socle.T.body)
                            .onChange(of: login) { on in do { if on { try SMAppService.mainApp.register() } else { try SMAppService.mainApp.unregister() } } catch { login = SMAppService.mainApp.status == .enabled } }
                        Toggle(L("set.statusbar"), isOn: $showStatusBar).toggleStyle(.checkbox).socle(Socle.T.body)
                        Text(L("set.icon")).socle(Socle.T.label).foregroundStyle(Socle.C.textMuted).padding(.top, Socle.M.space1)
                        VStack(spacing: Socle.M.space1) {
                            ForEach(IconMode.allCases) { m in
                                Button { iconMode = m; IconMode.current = m; Presence.shared.apply() } label: { Text(m.label).frame(maxWidth: .infinity) }
                                    .buttonStyle(SocleButtonStyle(iconMode == m ? .primary : .secondary, height: Socle.M.sizeControl))
                            }
                        }
                    }
                    card(L("upd.title")) {
                        Toggle(L("upd.auto"), isOn: $auto).toggleStyle(.checkbox).socle(Socle.T.body)
                        Button { Task { await upd.check() } } label: { Text(L("upd.check")).frame(maxWidth: .infinity) }.buttonStyle(SocleButtonStyle(.secondary))
                        switch upd.state {
                        case .checking: Text(L("upd.checking")).socle(Socle.T.meta)
                        case .upToDate: Text(L("upd.uptodate")).socle(Socle.T.meta).foregroundStyle(Socle.C.success)
                        case .available(let v):
                            Text(L("upd.available", v)).socle(Socle.T.meta)
                            Button { Task { await upd.install(manual: true) } } label: { Text(L("upd.install")).frame(maxWidth: .infinity) }.buttonStyle(SocleButtonStyle(.primary))
                        case .downloading: Text(L("upd.downloading")).socle(Socle.T.meta)
                        case .failed(let e): Text(e).socle(Socle.T.meta).foregroundStyle(Socle.C.danger)
                        case .idle: EmptyView()
                        }
                        Text(L(finderOn ? "set.finder.on" : "set.finder.off")).socle(Socle.T.label).foregroundStyle(finderOn ? Socle.C.textMuted : Socle.C.warning).padding(.top, Socle.M.space4)
                        Button { FIFinderSyncController.showExtensionManagementInterface() } label: { Text(L("set.finder.manage")).frame(maxWidth: .infinity) }
                            .buttonStyle(SocleButtonStyle(.secondary, height: Socle.M.sizeControl))
                            .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in finderOn = FIFinderSyncController.isExtensionEnabled }
                    }
                }.fixedSize(horizontal: false, vertical: true)
                VStack(spacing: Socle.M.space2) {
                    Image(nsImage: NSApp.applicationIconImage).resizable().frame(width: 64, height: 64)
                    Text(branded: "mCLOUD \(Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "")").socle(Socle.T.title).foregroundStyle(Socle.C.textStrong)
                    Text(L("set.engine", engine)).socle(Socle.T.meta).foregroundStyle(Socle.C.textMuted).lineLimit(1)
                    Button(L("set.about")) { About.show() }.buttonStyle(SocleButtonStyle(.secondary)).btnWidth(160)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity).background(Socle.C.surface, in: RoundedRectangle(cornerRadius: Socle.M.radiusMd))
        }
        .padding(Socle.M.space4).frame(maxWidth: .infinity, maxHeight: .infinity)
        .task { engine = await Rclone.version() }
    }

    private func card<C: View>(_ title: String, @ViewBuilder content: () -> C) -> some View {
        VStack(alignment: .leading, spacing: Socle.M.space2) {
            Text(title).socle(Socle.T.title).foregroundStyle(Socle.C.textStrong)
            content()
        }
        .padding(Socle.M.space4).frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .background(Socle.C.surface, in: RoundedRectangle(cornerRadius: Socle.M.radiusMd))
    }
}
