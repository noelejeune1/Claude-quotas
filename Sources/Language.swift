import Foundation

// MARK: - Langue de l'interface (français ou anglais), choisie dans les réglages
//
// Les deux textes sont écrits côte à côte dans le code : L("Réglages", "Settings").

enum AppLanguage: String, Codable, CaseIterable, Identifiable {
    case fr, en
    var id: String { rawValue }
    var label: String { self == .fr ? "Français" : "English" }      // chacune dans sa propre langue

    /// Sans choix enregistré : le français si le Mac est en français, sinon l'anglais.
    static var system: AppLanguage { Locale.preferredLanguages.first?.hasPrefix("fr") == false ? .en : .fr }
    static var current = AppLanguage.system
}

func L(_ fr: String, _ en: String) -> String { AppLanguage.current == .en ? en : fr }

/// « s » si le compte dépasse un.
func plural(_ n: Int) -> String { n > 1 ? "s" : "" }
