import SwiftUI
import AppKit
import Combine
import ServiceManagement
import CoreServices

// MARK: - Modèles

enum RingMode: String, Codable, CaseIterable, Identifiable {
    case percent, euroPercent, tokens
    var id: String { rawValue }
    var label: String {
        switch self {
        case .percent: return "Pourcentage"
        case .euroPercent: return "€ et %"
        case .tokens: return "Tokens"
        }
    }
}

enum DataSource: String, Codable, CaseIterable, Identifiable {
    case real, live, manual, demo
    var id: String { rawValue }
    var label: String {
        switch self {
        case .real: return "Réel"
        case .demo: return "Démo"
        case .manual: return "Manuel"
        case .live: return "Estimation"
        }
    }
}

enum Period: String, Codable, CaseIterable, Identifiable {
    case h5, today, d7, d30
    var id: String { rawValue }
    var label: String {
        switch self {
        case .h5: return "5 h"
        case .today: return "Aujourd'hui"
        case .d7: return "7 jours"
        case .d30: return "30 jours"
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
    var label: String { self == .right ? "Droite" : "Gauche" }
}

enum LimitBasis: String, Codable, CaseIterable, Identifiable {
    case euro, tokens
    var id: String { rawValue }
    var label: String { self == .euro ? "Euros" : "Tokens" }
}

struct ModelCfg: Codable, Identifiable, Hashable {
    var id: String
    var name: String
    var match: String        // morceau du nom de modèle trouvé dans les logs ("sonnet", "opus"...)
    var budget: Double       // budget en € sur la période
    var inRate: Double       // € par million de tokens en entrée
    var outRate: Double      // € par million de tokens en sortie
    var manualPercent: Double
    var colorHex: String
    var budgetTokens: Double = 0   // plafond en millions de tokens sur la période (0 = aucun)

    init(id: String, name: String, match: String, budget: Double, inRate: Double, outRate: Double,
         manualPercent: Double, colorHex: String, budgetTokens: Double = 0) {
        self.id = id; self.name = name; self.match = match; self.budget = budget
        self.inRate = inRate; self.outRate = outRate; self.manualPercent = manualPercent
        self.colorHex = colorHex; self.budgetTokens = budgetTokens
    }

    // Les réglages enregistrés par une ancienne version n'ont pas `budgetTokens` : on ne les perd pas.
    init(from d: Decoder) throws {
        let c = try d.container(keyedBy: CodingKeys.self)
        id = try c.decode(String.self, forKey: .id)
        name = try c.decode(String.self, forKey: .name)
        match = try c.decode(String.self, forKey: .match)
        budget = try c.decode(Double.self, forKey: .budget)
        inRate = try c.decode(Double.self, forKey: .inRate)
        outRate = try c.decode(Double.self, forKey: .outRate)
        manualPercent = try c.decode(Double.self, forKey: .manualPercent)
        colorHex = try c.decode(String.self, forKey: .colorHex)
        budgetTokens = try c.decodeIfPresent(Double.self, forKey: .budgetTokens)
            ?? ["opus": 50, "sonnet": 200, "haiku": 100][id] ?? 0
    }
}

struct Settings: Codable {
    var ringMode: RingMode = .percent
    var source: DataSource = .real
    var schema = 2                   // version du format des réglages
    var period: Period = .d7
    var edge: Edge = .right
    var limitBasis: LimitBasis = .euro
    var autoCheckUpdates = false     // désactivé par défaut : l'app n'accède au réseau que si l'utilisateur le demande
    var models: [ModelCfg] = Settings.defaultModels

    init() {}

    init(from d: Decoder) throws {
        let c = try d.container(keyedBy: CodingKeys.self)
        ringMode = try c.decodeIfPresent(RingMode.self, forKey: .ringMode) ?? .percent
        source = try c.decodeIfPresent(DataSource.self, forKey: .source) ?? .real
        // Avant la version 2, « live » désignait l'estimation, faute de mieux : on passe aux vraies limites.
        if (try c.decodeIfPresent(Int.self, forKey: .schema) ?? 1) < 2 && source == .live { source = .real }
        period = try c.decodeIfPresent(Period.self, forKey: .period) ?? .d7
        edge = try c.decodeIfPresent(Edge.self, forKey: .edge) ?? .right
        limitBasis = try c.decodeIfPresent(LimitBasis.self, forKey: .limitBasis) ?? .euro
        autoCheckUpdates = try c.decodeIfPresent(Bool.self, forKey: .autoCheckUpdates) ?? false
        models = try c.decodeIfPresent([ModelCfg].self, forKey: .models) ?? Settings.defaultModels
    }

    static let defaultModels: [ModelCfg] = [
        ModelCfg(id: "opus", name: "Claude Opus", match: "opus", budget: 10, inRate: 5, outRate: 25, manualPercent: 20, colorHex: "#B58CFF", budgetTokens: 50),
        ModelCfg(id: "sonnet", name: "Claude Sonnet", match: "sonnet", budget: 10, inRate: 3, outRate: 15, manualPercent: 50, colorHex: "#F26B6B", budgetTokens: 200),
        ModelCfg(id: "haiku", name: "Claude Haiku", match: "haiku", budget: 5, inRate: 1, outRate: 5, manualPercent: 10, colorHex: "#6CB6FF", budgetTokens: 100)
    ]
}

struct Usage {
    var input = 0, output = 0, cacheW = 0, cacheR = 0
    var total: Int { input + output + cacheW + cacheR }
    mutating func add(_ o: Usage) {
        input += o.input; output += o.output; cacheW += o.cacheW; cacheR += o.cacheR
    }
}

struct Row: Identifiable {
    let cfg: ModelCfg
    let pct: Double
    let spent: Double
    let left: Double
    let tokens: Int
    let spentText: String     // « €2.44 » ou « 1.2M » selon la limite choisie
    let leftText: String
    var note = ""            // « remise à zéro dans… » (mode Réel)
    var unknown = false      // pas encore de mesure : on affiche « – »
    var id: String { cfg.id }
}

func eur(_ v: Double) -> String { String(format: "€%.2f", v) }
func pctStr(_ v: Double) -> String { String(format: "%.0f%%", v * 100) }
func tokStr(_ n: Int) -> String {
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
