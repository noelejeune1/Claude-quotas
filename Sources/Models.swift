import SwiftUI
import AppKit
import Combine
import ServiceManagement
import CoreServices

// MARK: - Modèles

enum Period: String, Codable, CaseIterable, Identifiable {
    case h5, today, d7, d30
    var id: String { rawValue }
    var label: String {
        switch self {
        case .h5: return "5 h"
        case .today: return L("Aujourd'hui", "Today")
        case .d7: return L("7 jours", "7 days")
        case .d30: return L("30 jours", "30 days")
        }
    }
    var start: Date {
        let now = Date()
        switch self {
        case .h5: return now.addingTimeInterval(-5 * 3600)
        case .today: return Calendar.current.startOfDay(for: now)
        case .d7: return now.addingTimeInterval(-7 * 86400)
        case .d30: return now.addingTimeInterval(-30 * 86400)
        }
    }
}

enum Edge: String, Codable, CaseIterable, Identifiable {
    case right, left
    var id: String { rawValue }
    var label: String { self == .right ? L("Droite", "Right") : L("Gauche", "Left") }
}

/// Modèle suivi dans les logs : son identifiant sert aussi de filtre sur le nom du modèle.
struct ModelCfg: Identifiable, Equatable {
    var id: String
    var name: String
    var colorHex: String

    static var all: [ModelCfg] { [
        ModelCfg(id: "fable", name: "Claude Fable", colorHex: "#F2C14E"),
        ModelCfg(id: "opus", name: "Claude Opus", colorHex: "#B58CFF"),
        ModelCfg(id: "sonnet", name: "Claude Sonnet", colorHex: "#F26B6B"),
        ModelCfg(id: "haiku", name: "Claude Haiku", colorHex: "#6CB6FF"),
        other
    ] }
    /// Tout modèle pas encore connu de l'app : ses tokens sont comptés quand même.
    static var other: ModelCfg { ModelCfg(id: "other", name: L("Autre modèle", "Other model"), colorHex: "#A0A4AD") }
}

/// Préférences enregistrées (clé « settings » de UserDefaults).
struct Settings: Codable, Equatable {
    static let key = "settings"
    static let currentSchema = 3

    var schema = Settings.currentSchema      // version du format des réglages
    var period: Period = .d7
    var edge: Edge = .right
    var language = AppLanguage.system
    var haptics = true               // petite vibration du trackpad au survol
    var hapticLevel = 4              // intensité de la vibration, de 1 (légère) à 5 (très forte)
    var celebrate = true             // la fleur fête la remise à zéro des limites 5 h et 7 j
    var liveUsage = true             // quota de tout le compte, demandé à Claude Code (/usage)
    var autoCheckUpdates = false     // désactivé par défaut : l'app n'accède au réseau que si l'utilisateur le demande

    init() {}

    init(from d: Decoder) throws {
        let c = try d.container(keyedBy: CodingKeys.self)
        schema = try c.decodeIfPresent(Int.self, forKey: .schema) ?? 1
        period = try c.decodeIfPresent(Period.self, forKey: .period) ?? .d7
        edge = try c.decodeIfPresent(Edge.self, forKey: .edge) ?? .right
        language = (try? c.decodeIfPresent(AppLanguage.self, forKey: .language)) ?? AppLanguage.system
        haptics = try c.decodeIfPresent(Bool.self, forKey: .haptics) ?? true
        hapticLevel = min(max(try c.decodeIfPresent(Int.self, forKey: .hapticLevel) ?? 4, 1), 5)
        celebrate = try c.decodeIfPresent(Bool.self, forKey: .celebrate) ?? true
        liveUsage = try c.decodeIfPresent(Bool.self, forKey: .liveUsage) ?? true
        autoCheckUpdates = try c.decodeIfPresent(Bool.self, forKey: .autoCheckUpdates) ?? false
    }

    /// Lit les préférences. Celles d'un ancien format sont réécrites aussitôt : les clés abandonnées
    /// disparaissent du disque, les réglages encore utiles (côté, période, mises à jour) sont conservés.
    static func load(from defaults: UserDefaults, migrate: Bool = true) -> Settings {
        guard let d = defaults.data(forKey: key) else { return Settings() }
        var s = (try? JSONDecoder().decode(Settings.self, from: d)) ?? Settings()
        if s.schema < currentSchema {
            s.schema = currentSchema
            if migrate { s.save(to: defaults) }
        }
        return s
    }

    func save(to defaults: UserDefaults) {
        if let d = try? JSONEncoder().encode(self) { defaults.set(d, forKey: Settings.key) }
    }
}

struct Usage: Codable, Equatable {
    var input = 0, output = 0, cacheW = 0, cacheR = 0
    var total: Int { input + output + cacheW + cacheR }
    mutating func add(_ o: Usage) {
        input += o.input; output += o.output; cacheW += o.cacheW; cacheR += o.cacheR
    }
}

struct Row: Identifiable {
    let cfg: ModelCfg
    var pct = 0.0
    var tokens = 0
    var usedText = ""
    var leftText = ""
    var note = ""            // « ↻ 2 h 10 » : temps avant remise à zéro (ou taille du contexte)
    var unknown = false      // pas de mesure : on affiche « – »
    var id: String { cfg.id }
}

/// État des quotas réels. Aucune autre source ne prend le relais quand ils manquent.
enum QuotaState: Equatable {
    case loading                 // première lecture pas encore terminée
    case failed(String)          // fichier des limites illisible
    case empty                   // connecteur absent, ou compte sans limites
    case ready

    init(_ data: RealData, loaded: Bool) {
        if !loaded { self = .loading }
        else if let e = data.error { self = .failed(e) }
        else if data.fiveHour == nil && data.sevenDay == nil { self = .empty }
        else { self = .ready }
    }

    var title: String {
        switch self {
        case .loading: return L("Chargement des quotas…", "Loading quotas…")
        case .failed: return L("Impossible de lire les quotas", "Can't read quotas")
        case .empty: return L("Aucune donnée de quota", "No quota data")
        case .ready: return ""
        }
    }

    var message: String {
        switch self {
        case .loading, .ready: return ""
        case .failed(let e): return e
        case .empty: return L("Installe le connecteur (Réglages › Quotas), puis envoie un message dans Claude Code. Sans abonnement Claude, il n'y a pas de limites à afficher.", "Install the connector (Settings › Quotas), then send a message in Claude Code. Without a Claude subscription there are no limits to show.")
        }
    }

    /// Version courte pour la petite bulle d'un anneau.
    var short: String {
        switch self {
        case .loading: return L("Chargement…", "Loading…")
        case .failed: return L("Erreur de lecture", "Read error")
        case .empty: return L("Pas de données", "No data")
        case .ready: return ""
        }
    }

    var canRetry: Bool { if case .failed = self { return true }; return false }
}

func tokStr(_ n: Int) -> String {
    if n >= 1_000_000_000 { return String(format: L("%.2f Md", "%.2fB"), Double(n) / 1_000_000_000) }
    if n >= 1_000_000 { return String(format: "%.1fM", Double(n) / 1_000_000) }
    if n >= 1_000 { return String(format: "%.0fk", Double(n) / 1_000) }
    return "\(n)"
}

extension Color {
    init(hex: String) {
        let s = hex.trimmingCharacters(in: CharacterSet(charactersIn: "#"))
        var v: UInt64 = 0
        Scanner(string: s).scanHexInt64(&v)
        self.init(red: Double((v >> 16) & 255) / 255, green: Double((v >> 8) & 255) / 255, blue: Double(v & 255) / 255)
    }
}
