import SwiftUI
import AppKit
import Combine
import CryptoKit

// MARK: - Mise à jour depuis GitHub
//
// À chaque push sur `main`, la CI compile l'app et la publie dans la release « latest » (zip + commit + SHA-256).
// L'app compare le commit de cette release à celui dont elle a été compilée (clé CQCommit de l'Info.plist).
// Rien n'est envoyé : c'est une simple requête GET vers l'API publique de GitHub, déclenchée par le bouton
// (ou au lancement si l'utilisateur a coché la vérification automatique).

enum UpdateState: Equatable {
    case idle
    case checking
    case upToDate
    case available(commit: String)
    case downloading
    case installing
    case failed(String)
}

/// Ce que la CI écrit dans la release « latest ».
struct ReleaseInfo: Equatable {
    var commit: String
    var sha256: String
    var zipURL: URL
    var date: Int = 0          // date du commit (secondes) ; 0 pour les anciennes releases
}

final class Updater: ObservableObject {
    static let repo = "noelejeune1/Claude-quotas"
    static let releaseAPI = URL(string: "https://api.github.com/repos/\(repo)/releases/tags/latest")!

    @Published var state: UpdateState = .idle
    @Published var lastChecked: Date? = nil
    private var release: ReleaseInfo?

    /// Commit dont l'app en cours d'exécution a été compilée (vide si inconnu).
    static var currentCommit: String {
        (Bundle.main.object(forInfoDictionaryKey: "CQCommit") as? String) ?? ""
    }
    static var commitDate: Int { Int((Bundle.main.object(forInfoDictionaryKey: "CQCommitDate") as? String) ?? "") ?? 0 }
    static var shortCommit: String { String(currentCommit.prefix(7)) }
    static var versionNumber: String { (Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String) ?? "?" }

    var busy: Bool {
        switch state {
        case .checking, .downloading, .installing: return true
        default: return false
        }
    }

    // MARK: Analyse de la réponse GitHub (pure, testable)

    /// Corps de la release : lignes « commit: <sha> » et « sha256: <hex> ». Le zip est l'asset ClaudeQuota-macOS.zip.
    static func parse(_ data: Data) -> ReleaseInfo? {
        guard let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let body = obj["body"] as? String,
              let assets = obj["assets"] as? [[String: Any]] else { return nil }
        func value(_ key: String) -> String? {
            for line in body.split(whereSeparator: \.isNewline) {
                let l = line.trimmingCharacters(in: .whitespaces)
                if l.lowercased().hasPrefix(key + ":") {
                    return l.dropFirst(key.count + 1).trimmingCharacters(in: .whitespaces)
                }
            }
            return nil
        }
        guard let commit = value("commit")?.lowercased(), commit.range(of: "^[0-9a-f]{7,40}$", options: .regularExpression) != nil,
              let sha = value("sha256")?.lowercased(), sha.range(of: "^[0-9a-f]{64}$", options: .regularExpression) != nil,
              let asset = assets.first(where: { ($0["name"] as? String) == "ClaudeQuota-macOS.zip" }),
              let s = asset["browser_download_url"] as? String, let url = URL(string: s),
              url.scheme == "https", url.host == "github.com",
              url.path.hasPrefix("/\(repo)/releases/download/") else { return nil }
        return ReleaseInfo(commit: commit, sha256: sha, zipURL: url, date: value("date").flatMap { Int($0) } ?? 0)
    }

    /// Vrai si la release publiée est différente de la version installée.
    static func isNewer(_ r: ReleaseInfo, than current: String, builtFrom currentDate: Int = Updater.commitDate) -> Bool {
        let cur = current.lowercased()
        if currentDate > 0 && r.date <= currentDate { return false }   // release plus ancienne que l'app
        if cur.isEmpty { return true }                       // version inconnue : on propose la mise à jour
        return !(r.commit.hasPrefix(cur) || cur.hasPrefix(r.commit))
    }

    // MARK: Vérification

    func check() {
        guard !busy else { return }
        set(.checking)
        var req = URLRequest(url: Updater.releaseAPI)
        req.setValue("application/vnd.github+json", forHTTPHeaderField: "Accept")
        req.setValue("ClaudeQuota-updater", forHTTPHeaderField: "User-Agent")   // pas d'info personnelle
        req.timeoutInterval = 15
        req.cachePolicy = .reloadIgnoringLocalCacheData
        Task {
            do {
                let (data, resp) = try await URLSession.shared.data(for: req)
                let code = (resp as? HTTPURLResponse)?.statusCode ?? 0
                if code == 404 { return finish(.failed(L("Aucune version publiée pour l'instant.", "No version published yet."))) }
                guard code == 200 else { return finish(.failed(L("GitHub a répondu \(code).", "GitHub answered \(code)."))) }
                guard let r = Updater.parse(data) else { return finish(.failed(L("Réponse de GitHub inattendue.", "Unexpected answer from GitHub."))) }
                DispatchQueue.main.async { self.release = r; self.lastChecked = Date() }
                finish(Updater.isNewer(r, than: Updater.currentCommit) ? .available(commit: r.commit) : .upToDate)
            } catch {
                finish(.failed(L("Pas de connexion à GitHub.", "No connection to GitHub.")))
            }
        }
    }

    // MARK: Installation

    func install() {
        guard case .available = state, let r = release else { return }
        let target = Bundle.main.bundleURL
        let parent = target.deletingLastPathComponent().path
        guard target.pathExtension == "app", FileManager.default.isWritableFile(atPath: parent) else {
            return set(.failed(L("Dossier non modifiable : « \(parent) ». Télécharge la version à la main depuis GitHub.", "Folder not writable: “\(parent)”. Download the version from GitHub yourself.")))
        }
        set(.downloading)
        Task {
            do {
                let work = FileManager.default.temporaryDirectory
                    .appendingPathComponent("ClaudeQuotaUpdate-\(UUID().uuidString)")
                try FileManager.default.createDirectory(at: work, withIntermediateDirectories: true)

                let (tmp, resp) = try await URLSession.shared.download(from: r.zipURL)
                guard (resp as? HTTPURLResponse)?.statusCode == 200 else { throw UpdateError(L("Téléchargement refusé.", "Download refused.")) }
                let zip = work.appendingPathComponent("update.zip")
                try FileManager.default.moveItem(at: tmp, to: zip)

                // 1. intégrité : la somme SHA-256 doit être celle annoncée par la release
                let digest = SHA256.hash(data: try Data(contentsOf: zip)).map { String(format: "%02x", $0) }.joined()
                guard digest == r.sha256 else { throw UpdateError(L("Somme de contrôle incorrecte : téléchargement ignoré.", "Wrong checksum: download discarded.")) }

                // 2. extraction + vérification de ce qu'on va installer
                set(.installing)
                let out = work.appendingPathComponent("extrait")
                try Updater.run("/usr/bin/ditto", ["-x", "-k", zip.path, out.path])
                let newApp = out.appendingPathComponent("Claude Quota.app")
                let plist = NSDictionary(contentsOf: newApp.appendingPathComponent("Contents/Info.plist"))
                guard (plist?["CFBundleIdentifier"] as? String) == Bundle.main.bundleIdentifier,
                      (plist?["CQCommit"] as? String)?.lowercased() == r.commit else {
                    throw UpdateError(L("L'archive ne contient pas la bonne application.", "The archive doesn't contain the right app."))
                }
                try Updater.run("/usr/bin/codesign", ["--verify", "--deep", newApp.path])

                // 3. un petit script attend la fin de l'app, remplace le dossier .app puis relance
                try Updater.swap(newApp: newApp, target: target, relaunch: true)
                DispatchQueue.main.async { NSApp.terminate(nil) }
            } catch let e as UpdateError {
                finish(.failed(e.message))
            } catch {
                finish(.failed(L("La mise à jour a échoué : \(error.localizedDescription)", "Update failed: \(error.localizedDescription)")))
            }
        }
    }

    /// Lance le script de remplacement, détaché de l'app (il continue après qu'elle se soit fermée).
    static func swap(newApp: URL, target: URL, relaunch: Bool, waitFor pid: Int32 = ProcessInfo.processInfo.processIdentifier) throws {
        let script = newApp.deletingLastPathComponent().deletingLastPathComponent().appendingPathComponent("swap.sh")
        try swapScript.write(to: script, atomically: true, encoding: .utf8)
        let p = Process()
        p.executableURL = URL(fileURLWithPath: "/bin/sh")
        p.arguments = [script.path, String(pid), newApp.path, target.path, relaunch ? "1" : "0"]
        p.standardOutput = FileHandle.nullDevice
        p.standardError = FileHandle.nullDevice
        try p.run()
    }

    static let swapScript = """
    #!/bin/sh
    # $1 = pid de l'app à attendre, $2 = nouvelle app, $3 = app à remplacer, $4 = 1 pour relancer
    i=0
    while kill -0 "$1" 2>/dev/null && [ $i -lt 150 ]; do sleep 0.2; i=$((i+1)); done
    BACKUP="$3.ancienne"
    rm -rf "$BACKUP"
    mv "$3" "$BACKUP" || exit 1
    if ditto "$2" "$3"; then
      rm -rf "$BACKUP"
      xattr -dr com.apple.quarantine "$3" 2>/dev/null
    else
      rm -rf "$3"; mv "$BACKUP" "$3"          # échec de la copie : on remet l'ancienne version
    fi
    [ "$4" = "1" ] && open "$3"
    rm -rf "$(dirname "$(dirname "$2")")"
    """

    // MARK: Outils

    struct UpdateError: Error { let message: String; init(_ m: String) { message = m } }

    static func run(_ exe: String, _ args: [String]) throws {
        let p = Process()
        p.executableURL = URL(fileURLWithPath: exe)
        p.arguments = args
        p.standardOutput = FileHandle.nullDevice
        p.standardError = FileHandle.nullDevice
        try p.run(); p.waitUntilExit()
        guard p.terminationStatus == 0 else { throw UpdateError(L("Archive invalide (\(URL(fileURLWithPath: exe).lastPathComponent)).", "Invalid archive (\(URL(fileURLWithPath: exe).lastPathComponent)).")) }
    }

    private func set(_ s: UpdateState) {
        if Thread.isMainThread { state = s } else { DispatchQueue.main.async { self.state = s } }
    }
    private func finish(_ s: UpdateState) { set(s) }
}

// MARK: - Section « Mises à jour » des réglages

struct UpdateSection: View {
    @ObservedObject var updater: Updater
    @Binding var autoCheck: Bool

    var version: String {
        Updater.currentCommit.isEmpty ? "version \(Updater.versionNumber) (\(L("développement", "development")))" : "version \(Updater.versionNumber) (\(Updater.shortCommit))"
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            VStack(alignment: .leading, spacing: 4) {
                Text("Claude Quota").font(.headline)
                Text(L("Installée : \(version)", "Installed: \(version)")).font(.callout).foregroundColor(.secondary)
            }

            HStack(spacing: 12) {
                switch updater.state {
                case .available:
                    Button(L("Mettre à jour et relancer", "Update and relaunch")) { updater.install() }
                        .buttonStyle(.borderedProminent)
                case .downloading, .installing:
                    ProgressView().controlSize(.small)
                default:
                    Button(L("Rechercher une mise à jour", "Check for updates")) { updater.check() }
                        .disabled(updater.busy)
                    if updater.state == .checking { ProgressView().controlSize(.small) }
                }
            }

            Text(message).font(.callout).foregroundColor(color)

            Toggle(L("Vérifier au lancement de l'app", "Check when the app starts"), isOn: $autoCheck)
            Text(L("Par défaut, la recherche de mise à jour ne se lance que si tu la demandes. Elle n'envoie rien : c'est une simple lecture de la dernière version publiée sur GitHub (\(Updater.repo)).",
                   "Updates are only checked when you ask. Nothing is sent: it just reads the latest version published on GitHub (\(Updater.repo))."))
                .font(.caption).foregroundColor(.secondary)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.vertical, 4)
    }

    var message: String {
        switch updater.state {
        case .idle: return L("Les mises à jour suivent ce que le développeur publie sur GitHub.", "Updates follow what the developer publishes on GitHub.")
        case .checking: return L("Recherche en cours…", "Checking…")
        case .upToDate: return L("Tu as la dernière version.", "You have the latest version.")
        case .available(let c): return L("Une nouvelle version est disponible (\(c.prefix(7))).", "A new version is available (\(c.prefix(7))).")
        case .downloading: return L("Téléchargement…", "Downloading…")
        case .installing: return L("Installation… l'app va se relancer.", "Installing… the app will relaunch.")
        case .failed(let m): return m
        }
    }
    var color: Color {
        switch updater.state {
        case .failed: return .orange
        case .available: return Color(hex: "#4FE3C1")
        default: return .secondary
        }
    }
}
