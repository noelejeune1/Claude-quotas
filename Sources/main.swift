// Point d'entrée : modes de contrôle (--scan, --snapshot) ou lancement normal de l'app.
import SwiftUI
import AppKit

if CommandLine.arguments.contains("--selftest") { exit(runSelftest() ? 0 : 1) }
if CommandLine.arguments.contains("--usage") {            // ce que répond le compte, comme dans l'app
    switch AccountUsage.fetch() {
    case .success(let w): for (k, v) in w.sorted(by: { $0.key < $1.key }) { print(k, "\(v.percent) %", v.resetsAt.map { Store.iso2.string(from: $0) } ?? "-") }; exit(0)
    case .failure(let f): print("échec :", f); exit(1)
    }
}
if CommandLine.arguments.contains("--scan") { runScan(); exit(0) }
if CommandLine.arguments.contains("--watch") { runWatch(); exit(0) }
if CommandLine.arguments.contains("--check-update") { runCheckUpdate(); exit(0) }
if let i = CommandLine.arguments.firstIndex(of: "--update-selftest"), i + 1 < CommandLine.arguments.count { runUpdateSelftest(dir: CommandLine.arguments[i + 1]); exit(0) }

if let i = CommandLine.arguments.firstIndex(of: "--snapshot"), i + 1 < CommandLine.arguments.count {
    Store.snapshotMode = true
    if #available(macOS 14, *) { MainActor.assumeIsolated { runSnapshots(dir: CommandLine.arguments[i + 1]) } }
    else { print("--snapshot demande macOS 14 ou plus") }
    exit(0)
}

let app = NSApplication.shared
let delegate = AppDelegate()
app.delegate = delegate
app.run()
