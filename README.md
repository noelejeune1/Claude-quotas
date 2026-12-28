# Claude Quota

Une petite barre macOS, collée au bord de l'écran, qui montre **combien de tokens tu as consommés avec Claude Code** : par modèle (Opus, Sonnet…), au global, et session par session pour la journée.

> 🇬🇧 *English summary at the bottom.*

| Au repos | Survol du point | Survol d'un modèle |
|---|---|---|
| ![point](docs/point.png) | ![anneaux](docs/anneaux.png) | ![bulle](docs/bulle.png) |

| Clic sur un anneau : quotas détaillés | Sessions du jour | Quotas indisponibles |
|---|---|---|
| ![quotas](docs/quotas.png) | ![sessions](docs/sessions.png) | ![erreur](docs/erreur.png) |

*(Captures avec des données de démonstration.)*

## Ce que ça fait

- **Un simple point** au bord de l'écran. Il passe à l'orange à 80 % et au rouge à 100 % de ta limite la plus avancée.
- **Survol du point** : la barre se déploie avec trois anneaux. **Session 5 h**, **Semaine 7 j** et **Contexte**, avec les pourcentages donnés par Claude Code.
- **Survol d'un anneau** : une bulle affiche l'utilisé, le restant et le temps avant remise à zéro. L'épingle la garde ouverte.
- **Clic sur un anneau ou sa bulle** : le panneau détaillé, avec **Quotas** (limites réelles, puis tokens consommés par modèle sur 5 h, aujourd'hui, 7 ou 30 jours) et **Sessions du jour** (projet, horaires, durée, modèles, tokens, contexte, compactages).
- **Historique** : total des tokens depuis le début, par projet puis par session, avec le détail entrée / sortie / cache. Claude Code efface ses journaux après 30 jours par défaut ; l'app garde les totaux déjà vus dans `~/Library/Application Support/Claude Quota/historique.json` (sur ton Mac uniquement). Ce qui a été effacé avant la première lecture ne peut pas être retrouvé.
- **Aujourd'hui et cette semaine** : part de la limite hebdomadaire consommée aujourd'hui (mesurée depuis la première lecture du jour) et total des tokens. Anthropic ne fixe pas de quota journalier.
- **Temps des sessions** : temps écoulé sur la demande en cours, puis durée finale. Le « reste » affiché est une **estimation** d'après la durée habituelle de tes dernières demandes.
- **Fête de la remise à zéro** : quand ta limite de 5 h ou de la semaine repart à zéro, une petite fleur sort du point, regarde la jauge se remplir, saute de joie dans une pluie de pétales puis rentre. Désactivable dans Réglages → Barre (bouton « Voir l'animation » pour l'essayer).

  <img src="docs/remise-a-zero.gif" width="188" alt="Animation de remise à zéro">

- **Mise à jour en direct** dès que Claude Code écrit (et au plus tard toutes les 30 s).
- **Uniquement des données réelles** : quand une limite n'est pas disponible, l'app l'indique (chargement, erreur avec « Réessayer », ou aucune donnée) et n'affiche aucune estimation à la place.
- **Toujours là** : en arrière-plan, sans icône dans le Dock, lancée à l'ouverture de session (désactivable).

## Activer les vraies limites (une seule fois)

Claude Code connaît les vraies limites de ton compte (fenêtres 5 h et 7 jours) et le remplissage du contexte. Un petit module, le **connecteur** `quota-bridge` (dossier [`mod/`](mod/)), les enregistre sur ton Mac dans `~/.claude/claude-quota/`, et l'app les lit. Installe-le en tapant ceci dans Claude Code (dans un terminal) :

```
/plugin install quota-bridge --marketplace noelejeune1/Claude-quotas
```

Les chiffres apparaissent dès la réponse suivante de Claude Code. Pour le mettre à jour : `claude plugin marketplace update quota-tools` puis `claude plugin update quota-bridge@quota-tools`. Le connecteur ne fait aucun appel réseau et ne lit aucun identifiant ([son code](mod/hooks/register.ts) tient en une centaine de lignes). Il faut un abonnement Claude : avec une clé d'API, il n'y a pas de fenêtres 5 h / 7 jours à afficher.

## Comment ça se « connecte » à ton Claude

Il n'y a **aucun compte à relier, aucune clé d'API**, et l'app n'envoie rien elle-même sur le réseau, sauf pour chercher une mise à jour si tu le demandes (voir plus bas). Pour le quota, elle lance toutes les 2 minutes la commande `/usage` de Claude Code, qui interroge ton compte : l'usage d'un autre ordinateur (Mac ou Windows), de claude.ai ou du téléphone est donc compté. L'app ne lit aucun identifiant, la commande ne consomme pas de quota, et tu peux la couper dans Réglages → Quotas. Claude Code écrit un journal de ses échanges sur ton Mac (`~/.claude/projects/**/*.jsonl`) ; Claude Quota lit ces fichiers, **en local**, et en tire seulement : l'horodatage, le modèle, le nombre de tokens, l'identifiant de session et le nom du dossier du projet. Rien ne quitte ta machine. Le seul code qui touche au réseau est `Sources/Updater.swift` (tu peux le vérifier : `grep -rln "URLSession" Sources/`) : il lit la dernière version publiée sur GitHub et n'envoie aucune donnée.

Chaque personne qui installe l'app voit donc **ses propres** chiffres, à partir de **son** Claude Code.

### Ce qui est mesuré, ce qui est estimé

| Donnée | Origine |
|---|---|
| % utilisé sur 5 h et 7 jours, heure de remise à zéro | **réel**, donné par Claude Code (connecteur) |
| Remplissage du contexte | **réel**, donné par Claude Code (connecteur) |
| Tokens par modèle et par session, compactages | **réel**, lu dans les logs de Claude Code |

Limites à connaître :

- Anthropic ne donne que des **pourcentages** pour les fenêtres 5 h et 7 jours, pas un nombre de tokens, et **pas de détail par modèle**.
- Les chiffres datent de la dernière réponse de Claude Code. Ce que tu consommes sur claude.ai compte dans les mêmes limites mais n'apparaît qu'à la réponse suivante.
- Les tokens et les sessions ne couvrent que **Claude Code** sur ce Mac. Ils incluent l'entrée, la sortie et le cache.

## Installation

Il te faut un **Mac** (macOS 13 ou plus) et **Claude Code** avec un abonnement Claude, installé dans le Terminal ou fourni par l'app Claude.

1. Ouvre l'application **Terminal** (⌘ + Espace, tape « Terminal », Entrée).
2. Colle cette ligne, puis appuie sur Entrée :

```bash
curl -fsSL https://raw.githubusercontent.com/noelejeune1/Claude-quotas/main/install.sh | bash
```

3. Envoie un message dans Claude Code : tes quotas apparaissent au bord droit de l'écran.

C'est tout. Le [script](install.sh) télécharge la dernière version, vérifie sa somme SHA-256, installe l'app dans `~/Applications`, ajoute le connecteur à Claude Code et lance l'app. Si le connecteur ne peut pas être installé, il affiche la commande à taper. Relancer la même ligne met à jour ou répare l'installation.

### Autres façons d'installer

**Compiler soi-même** (il faut `xcode-select --install`) :

```bash
git clone https://github.com/noelejeune1/Claude-quotas.git
cd Claude-quotas
./build.sh
```

**À la main** : prends `ClaudeQuota-macOS.zip` dans la release [« Dernière version »](../../releases/tag/latest), décompresse-le et glisse l'app dans `Applications`. L'app n'est pas signée par un compte développeur Apple : si macOS la bloque, va dans **Réglages Système › Confidentialité et sécurité › Ouvrir quand même**. Installe ensuite le connecteur (ci-dessus, « Activer les vraies limites »).

## Réglages

Clique sur l'engrenage (dans la barre ou le panneau), ou sur l'icône de la barre des menus :

- **Quotas** : les limites de ton compte (un clic ouvre le détail), l'état du connecteur et la commande pour l'installer.
- **Barre** : côté de l'écran (droite ou gauche), retour haptique au survol (petite vibration du trackpad Force Touch, désactivable), animation de remise à zéro, lancement au démarrage du Mac.

## Mises à jour

Dans les réglages, l'onglet **Mises à jour** (ou le menu de la barre des menus → « Rechercher une mise à jour… ») compare ta version à la dernière publiée sur GitHub. S'il y en a une nouvelle, **Mettre à jour et relancer** la télécharge, vérifie sa somme de contrôle SHA-256, remplace l'app et la relance.

- Chaque modification poussée sur `main` donne une nouvelle version, disponible une à deux minutes plus tard, le temps que la CI compile.
- Par défaut, rien n'est vérifié tout seul. Tu peux cocher **Vérifier au lancement de l'app** (une vérification au lancement, puis toutes les 6 h).
- L'app doit se trouver dans un dossier où tu as le droit d'écrire (`~/Applications` ou `/Applications` en général). Sinon, télécharge le zip à la main.
- Si tu as compilé l'app toi-même, la mise à jour la remplace par la version compilée par la CI du dépôt d'origine. Si tu utilises un fork, change `Updater.repo` dans `Sources/Updater.swift`.

## Désinstaller

```bash
pkill -x ClaudeQuota
rm -rf "$HOME/Applications/Claude Quota.app" "$HOME/Library/LaunchAgents/io.github.claudequota.plist" "$HOME/Library/Application Support/Claude Quota"
defaults delete io.github.claudequota
```

## Développement

Le code est du SwiftUI/AppKit sans dépendance, dans `Sources/` :

| Fichier | Rôle |
|---|---|
| `Models.swift` | réglages (et leur migration), modèles, état des quotas |
| `Store.swift` | état de la barre, calcul des anneaux |
| `LogScanner.swift` | lecture des logs (cache), sessions, surveillance FSEvents |
| `History.swift` | historique par projet et par session, conservé sur le Mac |
| `Limits.swift` | lecture des vraies limites écrites par le connecteur |
| `Updater.swift` | vérification et installation des mises à jour (GitHub) |
| `Views.swift` | barre, anneaux, bulle liquide, panneau détaillé |
| `Mascot.swift` | la fleur (vectorielle, mêmes valeurs que `docs/fleur.svg`) et l'animation de remise à zéro |
| `SettingsView.swift` | fenêtre de réglages |
| `App.swift` | fenêtre flottante, menu, lancement automatique |
| `Debug.swift` | modes de contrôle |
| `SelfTest.swift` | tests (`--selftest`) |

Modes de contrôle, sans interface :

```bash
"$HOME/Applications/Claude Quota.app/Contents/MacOS/ClaudeQuota" --scan              # ce que l'app lit dans tes logs
"$HOME/Applications/Claude Quota.app/Contents/MacOS/ClaudeQuota" --selftest          # migration des préférences, données réelles, états d'affichage
"$HOME/Applications/Claude Quota.app/Contents/MacOS/ClaudeQuota" --snapshot ./out    # rend la barre et les réglages en PNG, avec des données d'exemple (macOS 14+)
"$HOME/Applications/Claude Quota.app/Contents/MacOS/ClaudeQuota" --watch             # vérifie la surveillance en direct des logs
"$HOME/Applications/Claude Quota.app/Contents/MacOS/ClaudeQuota" --check-update      # interroge GitHub comme le bouton de mise à jour
"$HOME/Applications/Claude Quota.app/Contents/MacOS/ClaudeQuota" --update-selftest ./out   # teste la lecture de la release et le remplacement de l'app
```

La CI (`.github/workflows/build.yml`) compile l'app à chaque push sur `main` et publie le `.zip` dans la release `latest`, avec le commit et la somme SHA-256 (c'est ce que lit le bouton de mise à jour). Le commit est écrit dans l'`Info.plist` de l'app par `build.sh` (clé `CQCommit`).

## Contribuer

Tout le monde peut proposer une modification : fork, branche, Pull Request. La CI compile et lance les tests sur chaque PR, et rien n'est fusionné (donc diffusé) sans la validation du mainteneur. Détails dans [CONTRIBUTING.md](CONTRIBUTING.md).

## Avertissement

Projet communautaire, **non officiel**, sans lien avec Anthropic. « Claude » et son logo sont des marques d'Anthropic. Le logo n'est utilisé que pour reconnaître les modèles dans l'interface ; l'icône de l'app (logo orange sur fond noir) est volontairement différente de celle de l'application officielle. Si tu publies un fork, vérifie que cet usage te convient.

Licence : [MIT](LICENSE).

---

## English summary

**Claude Quota** is a tiny macOS edge bar showing how many tokens you've used with **Claude Code**: per model (Opus, Sonnet…), globally, and per session for today. Hover the dot to unfold the rings, hover a ring for the details card (pin it to keep it open), click for the full panel (Quotas / Today's sessions).

- **No login, no API key.** It reads Claude Code's local logs (`~/.claude/projects`) and updates live (FSEvents). Everyone sees their own numbers. Every 2 minutes it asks your installed Claude Code for `/usage`, so usage from other devices (Mac, Windows, web, phone) is counted; no credentials are read and no quota is spent (can be turned off). The app's own network access is the optional update check (a plain read of the latest GitHub release, nothing sent).
- **Real plan limits:** install the small connector inside Claude Code (`/plugin install quota-bridge --marketplace noelejeune1/Claude-quotas`). It saves the 5-hour and 7-day usage percentages and the context fill that Claude Code itself receives. Token counts come from the logs. Nothing is estimated: when a limit is unavailable, the app says so.
- Build: `./build.sh` (needs Xcode command line tools; macOS 13+, Apple Silicon & Intel). Prebuilt zips are unsigned: right-click → Open. **Settings → Updates** installs whatever was last pushed to `main` (SHA-256 verified).
- Unofficial; "Claude" and its logo are Anthropic trademarks. MIT licensed.
