import Foundation

// MARK: - Historique complet, par projet et par session
//
// Claude Code efface ses journaux au bout d'un certain temps (30 jours par défaut). L'app garde donc, pour
// chaque session déjà vue, ses totaux de tokens dans un petit fichier local.

struct HistorySession: Codable, Identifiable, Equatable {
    var id: String
    var path: String                 // dossier du projet
    var start: Date
    var end: Date
    var models: [String: Usage]      // par identifiant de ModelCfg
    var usage: Usage { models.values.reduce(into: Usage()) { $0.add($1) } }
}

struct ProjectTotal: Identifiable, Equatable {
    var id: String                   // dossier du projet
    var name: String
    var sessions: [HistorySession]   // la plus récente d'abord
    var usage: Usage { sessions.reduce(into: Usage()) { $0.add($1.usage) } }
}

enum History {
    static var file: URL {
        FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent("Library/Application Support/Claude Quota/historique.json")
    }

    /// Les copies de travail (`.claude/worktrees/…`) comptent avec leur projet.
    static func projectPath(_ cwd: String) -> String {
        cwd.range(of: "/.claude/worktrees/").map { String(cwd[..<$0.lowerBound]) } ?? cwd
    }

    /// Ajoute ce qu'on vient de lire à ce qui était gardé. Un total ne recule jamais :
    /// si une partie des journaux d'une session a été effacée, on garde l'ancien chiffre.
    static func merge(_ kept: [HistorySession], _ read: [HistorySession]) -> [HistorySession] {
        var all = Dictionary(kept.map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a })
        for var s in read {
            if let old = all[s.id] {
                if old.usage.total > s.usage.total { s.models = old.models; s.path = old.path }
                s.start = min(s.start, old.start)
                s.end = max(s.end, old.end)
            }
            all[s.id] = s
        }
        return all.values.sorted { $0.end != $1.end ? $0.end > $1.end : $0.id < $1.id }
    }

    /// Met le fichier à jour avec les journaux lus et renvoie tout l'historique.
    static func update(file: URL, read: [HistorySession], write: Bool) -> [HistorySession] {
        var kept: [HistorySession] = []
        if let d = try? Data(contentsOf: file) {
            if let k = try? JSONDecoder().decode([HistorySession].self, from: d) {
                kept = k
            } else if write {
                // fichier abîmé : mis de côté plutôt qu'écrasé
                let aside = file.deletingPathExtension().appendingPathExtension("abime-\(Int(Date().timeIntervalSince1970)).json")
                try? FileManager.default.moveItem(at: file, to: aside)
            }
        }
        let all = merge(kept, read)
        if write && all != kept, let d = try? JSONEncoder().encode(all) {
            try? FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
            try? d.write(to: file, options: .atomic)
        }
        return all
    }

    /// Regroupe par projet, du plus gourmand au moins gourmand. Deux dossiers de même nom sont distingués.
    static func projects(_ sessions: [HistorySession]) -> [ProjectTotal] {
        let groups = Dictionary(grouping: sessions, by: { $0.path })
        func name(_ path: String) -> String { (path as NSString).lastPathComponent }
        let counts = Dictionary(groups.keys.map { (name($0), 1) }, uniquingKeysWith: +)
        return groups.map { path, list -> ProjectTotal in
            var n = name(path)
            if (counts[n] ?? 0) > 1 { n = name((path as NSString).deletingLastPathComponent) + "/" + n }
            return ProjectTotal(id: path, name: n, sessions: list.sorted { $0.end > $1.end })
        }.sorted { $0.usage.total != $1.usage.total ? $0.usage.total > $1.usage.total : $0.id < $1.id }
    }
}
