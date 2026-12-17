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
                Text("Barre").tag(0)
                Text("Coûts des tokens").tag(1)
                Text("Mises à jour").tag(2)
            }
            .pickerStyle(.segmented)
            .labelsHidden()

            ScrollView {
                if store.tab == 0 { barTab }
                else if store.tab == 1 { costTab }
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

    var sourceHelp: String {
        switch store.settings.source {
        case .demo: return "Valeurs d'exemple pour tester l'affichage."
        case .manual: return "Tu saisis toi-même le % de chaque modèle (onglet Coûts des tokens)."
        case .live: return "Estimation calculée depuis tes logs Claude Code (~/.claude/projects) : tokens × tarifs, comparés au budget que tu fixes par modèle."
        }
    }

    var barTab: some View {
        VStack(alignment: .leading, spacing: 20) {
            group("Afficher sur les anneaux") {
                Picker("", selection: $store.settings.ringMode) {
                    ForEach(RingMode.allCases) { Text($0.label).tag($0) }
                }.pickerStyle(.segmented).labelsHidden()
            }
            group("Données") {
                Picker("", selection: $store.settings.source) {
                    ForEach(DataSource.allCases) { Text($0.label).tag($0) }
                }.pickerStyle(.segmented).labelsHidden()
                Text(sourceHelp).font(.caption).foregroundColor(.secondary)
                if store.settings.source == .live && !store.status.isEmpty {
                    Text(store.status).font(.caption).foregroundColor(.secondary)
                }
            }
            group("Période") {
                Picker("", selection: $store.settings.period) {
                    ForEach(Period.allCases) { Text($0.label).tag($0) }
                }.pickerStyle(.segmented).labelsHidden()
            }
            group("Limite des anneaux") {
                Picker("", selection: $store.settings.limitBasis) {
                    ForEach(LimitBasis.allCases) { Text($0.label).tag($0) }
                }.pickerStyle(.segmented).labelsHidden()
                Text(store.settings.limitBasis == .euro
                     ? "Les anneaux comparent ce que tu as dépensé (€) au budget de chaque modèle."
                     : "Les anneaux comparent les tokens consommés (entrée + sortie + cache) au plafond de chaque modèle. Les plafonds se règlent dans « Coûts des tokens ».")
                    .font(.caption).foregroundColor(.secondary)
            }
            group("Côté de l'écran") {
                Picker("", selection: $store.settings.edge) {
                    ForEach(Edge.allCases) { Text($0.label).tag($0) }
                }.pickerStyle(.segmented).labelsHidden()
            }
            Toggle("Lancer au démarrage du Mac", isOn: $store.launchAtLogin)
                .onChange(of: store.launchAtLogin) { v in Autostart.set(v) }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.vertical, 4)
    }

    func field(_ title: String, _ b: Binding<Double>) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(title).font(.caption).foregroundColor(.secondary)
            TextField("", value: b, format: .number).textFieldStyle(.roundedBorder)
        }
    }

    var costTab: some View {
        let rows = store.rows
        let total = store.globalRow
        return VStack(alignment: .leading, spacing: 18) {
            Grid(alignment: .trailing, horizontalSpacing: 18, verticalSpacing: 8) {
                GridRow {
                    Text("Modèle").gridColumnAlignment(.leading)
                    Text("Utilisé"); Text(store.spentLabel); Text("Restant")
                }
                .font(.caption).foregroundColor(.secondary)
                ForEach(rows) { r in
                    GridRow {
                        HStack(spacing: 6) {
                            Circle().fill(Color(hex: r.cfg.colorHex)).frame(width: 8, height: 8)
                            Text(r.cfg.name)
                        }
                        Text(pctStr(r.pct)); Text(r.spentText); Text(r.leftText)
                    }
                }
                Divider().gridCellColumns(4)
                GridRow {
                    Text("Total").fontWeight(.semibold)
                    Text(pctStr(total.pct))
                    Text(total.spentText); Text(total.leftText)
                }
                .fontWeight(.semibold)
            }

            Text("Budgets, plafonds et tarifs sont modifiables (tarifs en € par million de tokens, à ajuster selon ton abonnement ou l'API). Le plafond en tokens est en millions.")
                .font(.caption).foregroundColor(.secondary)

            ForEach($store.settings.models) { $m in
                VStack(alignment: .leading, spacing: 8) {
                    HStack {
                        TextField("Nom", text: $m.name).textFieldStyle(.roundedBorder)
                        TextField("Filtre modèle", text: $m.match).textFieldStyle(.roundedBorder)
                    }
                    HStack {
                        field("Budget €", $m.budget)
                        field("Plafond (M tok)", $m.budgetTokens)
                        field("€/M entrée", $m.inRate)
                        field("€/M sortie", $m.outRate)
                        field("% manuel", $m.manualPercent)
                    }
                }
                .padding(10)
                .background(RoundedRectangle(cornerRadius: 10).fill(Color.white.opacity(0.05)))
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.vertical, 4)
    }
}
