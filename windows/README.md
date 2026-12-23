# Claude Quota pour Windows

Portage de l'application Mac pour Windows 10 et 11 (WPF, C#). Il n'y a rien à installer au préalable :
la compilation utilise le compilateur C# fourni avec Windows. Il faut Claude Code (app de bureau ou `claude.exe`)
avec un abonnement Claude.

```powershell
powershell -ExecutionPolicy Bypass -File windows\install.ps1
```

L'app est installée dans `%LOCALAPPDATA%\Programs\ClaudeQuota`, avec un raccourci dans le menu Démarrer.
Le lancement au démarrage de Windows s'active dans les réglages. Pour mettre à jour : `git pull`, puis la même commande.

Tests : `ClaudeQuota.exe --selftest | Out-String`.

## Différences avec la version Mac

- Les quotas viennent uniquement de `/usage` : le connecteur `mod/` n'est pas utilisé.
- Contexte : les tokens viennent des journaux ; le pourcentage suppose une fenêtre de 200k (Haiku) ou 1M (autres).
- « Aujourd'hui, % de la semaine » ne compte que les hausses observées pendant que l'app tourne.
- Pas de temps restant des demandes en cours, de mise à jour intégrée, ni de vibration.
- Le panneau détaillé se replie quand la souris le quitte.

## Désinstaller

Quitter l'app (icône près de l'horloge), décocher le lancement au démarrage, puis supprimer
`%LOCALAPPDATA%\Programs\ClaudeQuota`, `%LOCALAPPDATA%\ClaudeQuota` et le raccourci du menu Démarrer.
