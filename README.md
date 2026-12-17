# Claude Quota

Une petite barre macOS, collée au bord de l'écran, qui montre **combien de tokens tu as consommés avec Claude Code** : par modèle (Opus, Sonnet…), au global, et session par session pour la journée.

> 🇬🇧 *English summary at the bottom.*

| Au repos | Survol du point | Survol d'un modèle |
|---|---|---|
| ![point](docs/point.png) | ![anneaux](docs/anneaux.png) | ![bulle](docs/bulle.png) |

| Clic : quotas détaillés | Clic : sessions du jour | Limites en tokens |
|---|---|---|
| ![quotas](docs/quotas.png) | ![sessions](docs/sessions.png) | ![tokens](docs/tokens.png) |

*(Captures avec des données de démonstration.)*

## Ce que ça fait

- **Un simple point** au bord de l'écran. Il passe à l'orange à 80 % du quota global et au rouge à 100 %.
- **Survol du point** : la barre se déploie avec trois anneaux — Opus, Sonnet, et le **quota global** (en vert) — avec le logo Claude dans chacun.
- **Survol d'un anneau** : une bulle affiche le modèle, ce qui est dépensé et ce qui reste. L'épingle la garde ouverte.
- **Clic** : le panneau détaillé, avec deux onglets : **Quotas** (utilisé / dépensé / restant par modèle, période au choix : 5 h, aujourd'hui, 7 jours, 30 jours) et **Sessions du jour** (projet, horaires, durée, modèles, tokens, coût ; la session en cours est repérée).
- **Mise à jour en direct** : l'app surveille les logs de Claude Code et se met à jour dès qu'ils changent (un filet de sécurité relit aussi toutes les 30 s).
- **Limite en euros ou en tokens**, au choix : un budget en € par modèle, ou un plafond en millions de tokens par modèle.
- **Toujours là** : l'app tourne en arrière-plan (pas d'icône dans le Dock, une icône dans la barre des menus) et se lance à l'ouverture de session. Ça se désactive dans les réglages.

## Comment ça se « connecte » à ton Claude

Il n'y a **aucun compte à relier, aucune clé d'API, aucune connexion réseau**. Claude Code écrit un journal de ses échanges sur ton Mac (`~/.claude/projects/**/*.jsonl`) ; Claude Quota lit ces fichiers, **en local**, et en tire seulement : l'horodatage, le modèle, le nombre de tokens, l'identifiant de session et le nom du dossier du projet. Rien ne quitte ta machine (le code ne contient aucun appel réseau, tu peux le vérifier : `grep -rn "URLSession\|http" Sources/`).

Chaque personne qui installe l'app voit donc **ses propres** chiffres, à partir de **son** Claude Code.

### Ce que l'app ne sait pas faire

- **Ce ne sont pas tes limites d'abonnement réelles.** Les limites des offres Claude (fenêtre de 5 h, plafond hebdomadaire…) ne sont pas écrites dans les logs locaux. L'app compare ta consommation à un **budget que tu fixes toi-même** (en € ou en tokens), pour avoir un repère.
- **Seulement Claude Code.** Ce qui passe par claude.ai ou l'application Claude n'apparaît pas dans ces logs.
- Les coûts sont des **estimations** : tokens × les tarifs saisis dans les réglages (par défaut des valeurs d'exemple, à ajuster).
- Les tokens comptés incluent l'entrée, la sortie et le cache (le cache de lecture pèse beaucoup dans les gros projets).
- Seuls les modèles dont le nom contient un « filtre » des réglages (`opus`, `sonnet`, `haiku` par défaut) sont comptés.

## Installation

**macOS 13 (Ventura) ou plus.** Apple Silicon et Intel.

### Option 1 — compiler soi-même (recommandé)

Il faut les outils en ligne de commande d'Apple (`xcode-select --install`), rien d'autre.

```bash
git clone https://github.com/noelejeune1/Claude-quotas.git
cd Claude-quotas
./build.sh
```

Le script compile l'app, l'installe dans `~/Applications/Claude Quota.app` et la lance. Une app compilée chez toi n'est pas bloquée par macOS.

### Option 2 — télécharger la version compilée

Prends `ClaudeQuota-macOS.zip` dans les [Releases](../../releases), décompresse-le et glisse l'app dans `Applications`.
L'app n'est pas signée par un compte développeur Apple : au premier lancement, **clic droit → Ouvrir**, ou dans un terminal :

```bash
xattr -dr com.apple.quarantine "/Applications/Claude Quota.app"
```

## Réglages

Clique sur l'engrenage (dans la barre ou le panneau), ou sur l'icône de la barre des menus :

- **Afficher sur les anneaux** : pourcentage, € et %, ou tokens.
- **Données** : *Live* (tes logs), *Manuel* (tu saisis les pourcentages), *Démo*.
- **Limite des anneaux** : euros ou tokens.
- **Coûts des tokens** : pour chaque modèle, nom, filtre, budget en €, plafond en millions de tokens, tarifs en € par million de tokens.
- **Côté de l'écran** : droite ou gauche. **Lancer au démarrage du Mac**.

## Désinstaller

```bash
pkill -x ClaudeQuota
rm -rf "$HOME/Applications/Claude Quota.app" "$HOME/Library/LaunchAgents/io.github.claudequota.plist"
defaults delete io.github.claudequota
```

## Développement

Le code est du SwiftUI/AppKit sans dépendance, dans `Sources/` :

| Fichier | Rôle |
|---|---|
| `Models.swift` | réglages, modèles, formats |
| `Store.swift` | état de la barre, calcul des anneaux |
| `LogScanner.swift` | lecture des logs (cache), sessions, surveillance FSEvents |
| `Views.swift` | barre, anneaux, bulle liquide, panneau détaillé |
| `SettingsView.swift` | fenêtre de réglages |
| `App.swift` | fenêtre flottante, menu, lancement automatique |
| `Debug.swift` | modes de contrôle |

Trois modes de contrôle, sans interface :

```bash
"$HOME/Applications/Claude Quota.app/Contents/MacOS/ClaudeQuota" --scan              # ce que l'app lit dans tes logs
"$HOME/Applications/Claude Quota.app/Contents/MacOS/ClaudeQuota" --snapshot ./out    # rend chaque état de la barre en PNG (macOS 14+)
"$HOME/Applications/Claude Quota.app/Contents/MacOS/ClaudeQuota" --watch             # vérifie la surveillance en direct des logs
```

La CI (`.github/workflows/build.yml`) compile l'app à chaque push ; pousser un tag `vX.Y.Z` publie une release avec le `.zip`.

## Avertissement

Projet communautaire, **non officiel**, sans lien avec Anthropic. « Claude » et son logo sont des marques d'Anthropic. Le logo n'est utilisé que pour reconnaître les modèles dans l'interface ; l'icône de l'app (logo orange sur fond noir) est volontairement différente de celle de l'application officielle. Si tu publies un fork, vérifie que cet usage te convient.

Licence : [MIT](LICENSE).

---

## English summary

**Claude Quota** is a tiny macOS edge bar showing how many tokens you've used with **Claude Code**: per model (Opus, Sonnet…), globally, and per session for today. Hover the dot to unfold the rings, hover a ring for the details card (pin it to keep it open), click for the full panel (Quotas / Today's sessions).

- **No login, no API key, no network.** It reads Claude Code's local logs (`~/.claude/projects`) and updates live (FSEvents). Everyone sees their own numbers.
- **Not your real plan limits** (those aren't in local logs): it compares your usage with a budget you set (in € or in tokens). Claude Code only; costs are estimates from editable rates.
- Build: `./build.sh` (needs Xcode command line tools; macOS 13+, Apple Silicon & Intel). Prebuilt zips are unsigned: right-click → Open.
- Unofficial; "Claude" and its logo are Anthropic trademarks. MIT licensed.
