# Contribuer à Claude Quota

Merci de vouloir aider ! Tout le monde peut proposer une modification : rien n'est publié sans la validation du mainteneur.

## Comment ça marche

1. **Fork** le dépôt (bouton « Fork » sur GitHub), puis clone ton fork.
2. Crée une branche : `git checkout -b ma-modification`.
3. Fais ta modification dans `Sources/` (voir le tableau du [README](README.md)).
4. Compile et teste (macOS 13+, Xcode Command Line Tools) :
   ```bash
   ./build.sh --build-only                       # compile dans ./build/
   "build/Claude Quota.app/Contents/MacOS/ClaudeQuota" --selftest
   ```
   `./build.sh` (sans option) installe aussi l'app dans `~/Applications` et la lance, pratique pour l'essayer.
5. Pousse ta branche sur ton fork et ouvre une **Pull Request** vers `main`.
6. La CI compile l'app et lance les tests sur ta PR. Le mainteneur relit, discute si besoin, puis fusionne (ou refuse).

## Règles du projet

- **Pas de numéro de version** à modifier : le mainteneur s'en charge au moment de publier.
- **Les quotas viennent du connecteur** (`mod/`) et des journaux locaux de Claude Code : pas d'estimation, pas de valeur inventée.
- **L'app ne contacte elle-même le réseau que pour la mise à jour**, et seulement si l'utilisateur le demande. Le quota du compte passe par la commande `/usage` de Claude Code (`Sources/Account.swift`). Ne pas ajouter d'autre appel réseau, ni de télémétrie, ni de lecture d'identifiants.
- L'interface existe en français et en anglais : chaque texte s'écrit `L("français", "English")` (`Sources/Language.swift`).
- Si tu ajoutes un comportement, ajoute le test correspondant dans `Sources/SelfTest.swift`.
- Garde les PR petites et centrées sur un seul sujet.

## Idées de contributions

Voir les [issues](../../issues) : bugs, petites améliorations, nouveaux modèles Claude à compter, traductions, etc.

## Sécurité

L'app se met à jour depuis la branche `main`. Toute modification fusionnée est donc diffusée aux utilisateurs : c'est pour ça que chaque PR est relue avant d'être fusionnée. Pour signaler une faille, ouvre une issue **sans détail exploitable** ou contacte directement le mainteneur.
