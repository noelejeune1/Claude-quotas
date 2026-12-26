import SwiftUI
import AppKit
import Combine
import ServiceManagement
import CoreServices

// MARK: - Réglages

struct SettingsView: View {
    @ObservedObject var store: Store
    var close: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            Picker("", selection: $store.tab) {
                Text("Quotas").tag(0)
                Text(L("Barre", "Bar")).tag(1)
                Text(L("Mises à jour", "Updates")).tag(2)
            }
            .pickerStyle(.segmented)
            .labelsHidden()

            ScrollView {
                if store.tab == 0 { quotasTab }
                else if store.tab == 1 { barTab }
                else { UpdateSection(updater: store.updater, autoCheck: $store.settings.autoCheckUpdates) }
            }

            HStack {
                Text("Langue · Language").font(.callout).foregroundColor(.secondary)
                Spacer()
                Picker("", selection: $store.settings.language) {
                    ForEach(AppLanguage.allCases) { Text($0.label).tag($0) }
                }
                .pickerStyle(.segmented).labelsHidden().frame(width: 200)
            }

            Button(action: close) {
                Text(L("Enregistrer", "Save")).frame(maxWidth: .infinity)
            }
            .buttonStyle(.borderedProminent)
            .controlSize(.large)
        }
        .padding(20)
        .frame(width: 520, height: 660)
        .preferredColorScheme(.dark)
        .id(store.settings.language)          // tout redessiner quand la langue change
    }

    func group<C: View>(_ title: String, @ViewBuilder _ content: () -> C) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(title).font(.subheadline).foregroundColor(.secondary)
            content()
        }
    }

    /// Le seul endroit des réglages qui concerne les quotas : limites réelles, accès au détail, connecteur.
    var quotasTab: some View {
        VStack(alignment: .leading, spacing: 20) {
            group(L("Limites de ton compte", "Your account limits")) {
                if store.quotaState == .ready { summary }
                else { QuotaStateView(state: store.quotaState, retry: store.retry) }
                Button(L("Voir le détail", "Show details")) { store.openDetail() }
            }
            group(L("Tous tes appareils", "All your devices")) { account }
            group(L("Connecteur", "Connector")) { connector }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.vertical, 4)
    }

    /// Suivi de ce qui est consommé sur les autres appareils.
    @ViewBuilder var account: some View {
        Toggle(L("Actualiser le quota depuis ton compte Claude", "Refresh quota from your Claude account"), isOn: $store.settings.liveUsage)
            .onChange(of: store.settings.liveUsage) { on in
                if on { store.refreshAccount(minAge: 0) }
                store.refresh()
            }
        Text(L("Compte aussi ce que tu consommes sur un autre ordinateur (Mac ou Windows), sur claude.ai ou sur téléphone. Claude Code, installé sur ce Mac, interroge Anthropic toutes les 2 minutes, sans consommer de quota.",
               "Also counts what you use on another computer (Mac or Windows), on claude.ai or on your phone. Claude Code, installed on this Mac, asks Anthropic every 2 minutes, without using any quota."))
            .font(.caption).foregroundColor(.secondary).fixedSize(horizontal: false, vertical: true)
        if store.settings.liveUsage, let f = store.accountFailure {
            Label(f == .notFound ? L("Claude Code est introuvable sur ce Mac.", "Claude Code was not found on this Mac.")
                  : f == .unsupported ? L("Cette version de Claude Code ne donne pas le quota : mets-la à jour, puis relance l'app.", "This Claude Code version doesn't report the quota: update it, then relaunch the app.")
                  : L("Impossible de joindre le compte pour l'instant, nouvel essai dans 2 minutes.", "Can't reach the account right now, trying again in 2 minutes."),
                  systemImage: "exclamationmark.triangle.fill")
                .font(.caption).foregroundColor(.orange)
        }
        HStack {
            Text(store.accountBusy ? L("Actualisation…", "Refreshing…") : store.updatedText)
                .font(.caption).foregroundColor(.secondary)
            Spacer()
            Button(L("Actualiser maintenant", "Refresh now")) { store.forceRefresh() }
        }
        if let why = store.staleReason(), store.accountFailure == nil || !store.settings.liveUsage {
            Label(why, systemImage: "exclamationmark.triangle.fill").font(.caption).foregroundColor(.orange)
        }
    }

    static let updateCommand = "claude plugin marketplace update quota-tools && claude plugin update quota-bridge@quota-tools"

    func command(_ text: String) -> some View {
        HStack {
            Text(text).font(.system(size: 11, design: .monospaced)).textSelection(.enabled)
                .fixedSize(horizontal: false, vertical: true)
            Spacer()
            Button(L("Copier", "Copy")) {
                NSPasteboard.general.clearContents()
                NSPasteboard.general.setString(text, forType: .string)
            }
        }
    }

    /// Résumé des limites ; un clic ouvre le détail.
    var summary: some View {
        VStack(spacing: 8) {
            ForEach(store.ringRows) { r in
                HStack(spacing: 8) {
                    Circle().fill(Color(hex: r.cfg.colorHex)).frame(width: 8, height: 8)
                    Text(r.cfg.name)
                    Spacer()
                    Text(r.id == "rctx" || r.note.isEmpty ? "" : r.note).font(.caption).foregroundColor(.secondary)
                    Text(r.usedText).fontWeight(.semibold).frame(width: 46, alignment: .trailing)
                }
            }
        }
        .padding(10)
        .background(RoundedRectangle(cornerRadius: 10).fill(Color.white.opacity(0.05)))
        .contentShape(Rectangle())
        .onTapGesture { store.openDetail() }
    }

    var barTab: some View {
        VStack(alignment: .leading, spacing: 20) {
            group(L("Côté de l'écran", "Screen side")) {
                Picker("", selection: $store.settings.edge) {
                    ForEach(Edge.allCases) { Text($0.label).tag($0) }
                }.pickerStyle(.segmented).labelsHidden()
            }
            VStack(alignment: .leading, spacing: 6) {
                Toggle(L("Retour haptique au survol (trackpad)", "Haptic feedback on hover (trackpad)"), isOn: $store.settings.haptics)
                if store.settings.haptics {
                    HStack(spacing: 8) {
                        Text(L("Léger", "Light")).font(.caption).foregroundColor(.secondary)
                        Slider(value: Binding(get: { Double(store.settings.hapticLevel) },
                                              set: { v in
                                                  let n = Int(v.rounded())
                                                  guard n != store.settings.hapticLevel else { return }
                                                  store.settings.hapticLevel = n
                                                  Store.pulse(level: n)       // on sent tout de suite le nouveau niveau
                                              }), in: 1...5, step: 1)
                        Text(L("Fort", "Strong")).font(.caption).foregroundColor(.secondary)
                    }
                    .padding(.leading, 20)
                }
            }
            HStack {
                Toggle(L("Fêter la remise à zéro des limites (5 h et 7 j)", "Celebrate limit resets (5 h and 7 d)"), isOn: $store.settings.celebrate)
                Spacer()
                Button(L("Voir l'animation", "Preview")) { store.celebrate(.fiveHour, previous: 87, force: true) }
            }
            Toggle(L("Lancer au démarrage du Mac", "Launch at login"), isOn: $store.launchAtLogin)
                .onChange(of: store.launchAtLogin) { v in Autostart.set(v) }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.vertical, 4)
    }

    static let installCommand = "/plugin install quota-bridge --marketplace \(Updater.repo)"

    /// État du connecteur et commande pour l'installer.
    @ViewBuilder var connector: some View {
        let installed = FileManager.default.fileExists(atPath: LimitsReader.dir.appendingPathComponent("limits.json").path)
        if installed, let m = store.real.measuredAt {
            Label(L("Connecteur actif. Dernière mesure il y a \(untilStr(Date(), now: m)).", "Connector active. Last reading \(untilStr(Date(), now: m)) ago."), systemImage: "checkmark.circle.fill")
                .font(.caption).foregroundColor(Color(hex: "#4FE3C1"))
        } else if store.quotaState.canRetry {
            Label(L("Le connecteur est installé, mais son fichier est illisible.", "The connector is installed, but its file is unreadable."), systemImage: "exclamationmark.triangle.fill")
                .font(.caption).foregroundColor(.orange)
        } else {
            Label(L("Connecteur absent : il sert au contexte, au temps des réponses et au détail jour par jour.", "No connector: it provides context, response times and the day-by-day detail."), systemImage: "exclamationmark.triangle.fill")
                .font(.caption).foregroundColor(.orange)
        }
        if store.real.connectorOutdated {
            Label(L("Connecteur à mettre à jour : il peut rester bloqué après une réinitialisation. Dans un terminal, lance :",
                    "Connector needs an update: it can stay stuck after a limit reset. In a terminal, run:"),
                  systemImage: "exclamationmark.triangle.fill")
                .font(.caption).foregroundColor(.orange).fixedSize(horizontal: false, vertical: true)
            command(SettingsView.updateCommand)
        } else {
            Text(L("Dans un terminal, lance Claude Code puis tape cette commande (une seule fois) :", "In a terminal, start Claude Code and type this command (only once):"))
                .font(.caption).foregroundColor(.secondary)
            command(SettingsView.installCommand)
        }
        Text(L("Les chiffres se mettent à jour quand Claude Code répond. L'usage fait sur claude.ai compte dans les mêmes limites, mais n'apparaît qu'à la réponse suivante de Claude Code.", "Figures update when Claude Code replies. Usage on claude.ai counts toward the same limits."))
            .font(.caption).foregroundColor(.secondary)
    }
}
