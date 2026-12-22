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
                Text("Barre").tag(1)
                Text("Mises à jour").tag(2)
            }
            .pickerStyle(.segmented)
            .labelsHidden()

            ScrollView {
                if store.tab == 0 { quotasTab }
                else if store.tab == 1 { barTab }
                else { UpdateSection(updater: store.updater, autoCheck: $store.settings.autoCheckUpdates) }
            }

            Button(action: close) {
                Text("Enregistrer").frame(maxWidth: .infinity)
            }
            .buttonStyle(.borderedProminent)
            .controlSize(.large)
        }
        .padding(20)
        .frame(width: 520, height: 600)
        .preferredColorScheme(.dark)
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
            group("Limites de ton compte") {
                if store.quotaState == .ready { summary }
                else { QuotaStateView(state: store.quotaState, retry: store.retry) }
                Button("Voir le détail") { store.openDetail() }
            }
            group("Tous tes appareils") { account }
            group("Connecteur") { connector }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.vertical, 4)
    }

    /// Suivi de ce qui est consommé sur les autres appareils.
    @ViewBuilder var account: some View {
        Toggle("Actualiser le quota depuis ton compte Claude", isOn: $store.settings.liveUsage)
            .onChange(of: store.settings.liveUsage) { on in
                if on { store.refreshAccount(minAge: 0) }
                store.refresh()
            }
        Text("Compte aussi ce que tu consommes sur un autre ordinateur (Mac ou Windows), sur claude.ai ou sur téléphone. "
             + "Claude Code, installé sur ce Mac, interroge Anthropic toutes les 2 minutes, sans consommer de quota.")
            .font(.caption).foregroundColor(.secondary).fixedSize(horizontal: false, vertical: true)
        if store.settings.liveUsage, let f = store.accountFailure {
            Label(f == .notFound ? "Claude Code est introuvable sur ce Mac."
                  : f == .unsupported ? "Cette version de Claude Code ne donne pas le quota : mets-la à jour, puis relance l'app."
                  : "Impossible de joindre le compte pour l'instant, nouvel essai dans 2 minutes.",
                  systemImage: "exclamationmark.triangle.fill")
                .font(.caption).foregroundColor(.orange)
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
            group("Côté de l'écran") {
                Picker("", selection: $store.settings.edge) {
                    ForEach(Edge.allCases) { Text($0.label).tag($0) }
                }.pickerStyle(.segmented).labelsHidden()
            }
            VStack(alignment: .leading, spacing: 6) {
                Toggle("Retour haptique au survol (trackpad)", isOn: $store.settings.haptics)
                if store.settings.haptics {
                    HStack(spacing: 8) {
                        Text("Léger").font(.caption).foregroundColor(.secondary)
                        Slider(value: Binding(get: { Double(store.settings.hapticLevel) },
                                              set: { v in
                                                  let n = Int(v.rounded())
                                                  guard n != store.settings.hapticLevel else { return }
                                                  store.settings.hapticLevel = n
                                                  Store.pulse(level: n)       // on sent tout de suite le nouveau niveau
                                              }), in: 1...5, step: 1)
                        Text("Fort").font(.caption).foregroundColor(.secondary)
                    }
                    .padding(.leading, 20)
                }
            }
            HStack {
                Toggle("Fêter la remise à zéro des limites (5 h et 7 j)", isOn: $store.settings.celebrate)
                Spacer()
                Button("Voir l'animation") { store.celebrate(.fiveHour, previous: 87, force: true) }
            }
            Toggle("Lancer au démarrage du Mac", isOn: $store.launchAtLogin)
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
            Label("Connecteur actif. Dernière mesure il y a \(untilStr(Date(), now: m)).", systemImage: "checkmark.circle.fill")
                .font(.caption).foregroundColor(Color(hex: "#4FE3C1"))
        } else if store.quotaState.canRetry {
            Label("Le connecteur est installé, mais son fichier est illisible.", systemImage: "exclamationmark.triangle.fill")
                .font(.caption).foregroundColor(.orange)
        } else {
            Label("Connecteur absent : il sert au contexte, au temps des réponses et au détail jour par jour.", systemImage: "exclamationmark.triangle.fill")
                .font(.caption).foregroundColor(.orange)
        }
        Text("Dans un terminal, lance Claude Code puis tape cette commande (une seule fois) :")
            .font(.caption).foregroundColor(.secondary)
        HStack {
            Text(SettingsView.installCommand).font(.system(size: 11, design: .monospaced)).textSelection(.enabled)
            Spacer()
            Button("Copier") {
                NSPasteboard.general.clearContents()
                NSPasteboard.general.setString(SettingsView.installCommand, forType: .string)
            }
        }
        Text("Les chiffres se mettent à jour quand Claude Code répond. L'usage fait sur claude.ai compte dans les mêmes limites, mais n'apparaît qu'à la réponse suivante de Claude Code.")
            .font(.caption).foregroundColor(.secondary)
    }
}
