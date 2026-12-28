#!/bin/bash
# Installe (ou met à jour) Claude Quota en une commande :
#   curl -fsSL https://raw.githubusercontent.com/noelejeune1/Claude-quotas/main/install.sh | bash
# Télécharge la dernière version publiée, vérifie sa somme SHA-256, l'installe dans ~/Applications,
# installe le connecteur dans Claude Code s'il est là, puis lance l'app. Sans mot de passe administrateur.

REPO="noelejeune1/Claude-quotas"

stop() { echo; echo "✗ $1"; exit 1; }

# Tout est dans une fonction : un téléchargement coupé n'exécute rien à moitié.
main() {
  [ "$(uname)" = "Darwin" ] || stop "Claude Quota ne fonctionne que sur Mac."
  [ "$(sw_vers -productVersion | cut -d. -f1)" -ge 13 ] || stop "Il faut macOS 13 (Ventura) ou plus."

  local dest="${CQ_DIR:-$HOME/Applications}"
  local app="$dest/Claude Quota.app"
  local tmp; tmp="$(mktemp -d)" || stop "Impossible de créer un dossier temporaire."
  trap "rm -rf '$tmp'" EXIT

  echo "→ Téléchargement de Claude Quota…"
  local sha
  sha="$(curl -fsSL "https://api.github.com/repos/$REPO/releases/tags/latest" | grep -oE 'sha256: [0-9a-f]{64}' | head -1 | cut -d' ' -f2)"
  [ -n "$sha" ] || stop "GitHub ne répond pas. Réessaie dans quelques minutes."
  curl -fsSL -o "$tmp/app.zip" "https://github.com/$REPO/releases/download/latest/ClaudeQuota-macOS.zip" \
    || stop "Téléchargement impossible. Vérifie ta connexion."
  [ "$(shasum -a 256 "$tmp/app.zip" | cut -d' ' -f1)" = "$sha" ] \
    || stop "Le fichier téléchargé ne correspond pas à la version publiée. Réessaie dans quelques minutes."
  ditto -x -k "$tmp/app.zip" "$tmp/x" && codesign --verify --deep "$tmp/x/Claude Quota.app" \
    || stop "Archive abîmée."

  echo "→ Installation dans $dest…"
  mkdir -p "$dest" || stop "Impossible d'écrire dans $dest."
  [ -z "$CQ_NO_START" ] && pkill -x ClaudeQuota 2>/dev/null
  rm -rf "$app"
  ditto "$tmp/x/Claude Quota.app" "$app" || stop "Copie impossible dans $dest."
  xattr -dr com.apple.quarantine "$app" 2>/dev/null

  connector
  [ -z "$CQ_NO_START" ] && open "$app"
  echo
  echo "✓ Claude Quota est installée. Cherche le petit point au bord droit de l'écran."
}

# Le connecteur donne les vraies limites à l'app. Il s'installe dans Claude Code.
connector() {
  local claude; claude="$(command -v claude || true)"
  [ -z "$claude" ] && [ -x "$HOME/.local/bin/claude" ] && claude="$HOME/.local/bin/claude"
  # Sinon, celui fourni par l'app Claude : la version la plus récente.
  [ -z "$claude" ] && claude="$(find "$HOME/Library/Application Support/Claude/claude-code" -maxdepth 6 \
    -path '*/claude.app/Contents/MacOS/claude' -perm +111 2>/dev/null | sort -V | tail -1)"
  if [ -n "$claude" ]; then
    echo "→ Installation du connecteur dans Claude Code…"
    # « déjà ajouté » n'est pas une erreur : seul le résultat de l'installation compte
    "$claude" plugin marketplace add "https://github.com/$REPO.git" </dev/null >/dev/null 2>&1
    "$claude" plugin marketplace update quota-tools </dev/null >/dev/null 2>&1
    if "$claude" plugin install quota-bridge@quota-tools </dev/null >"$tmp/connecteur.log" 2>&1; then
      "$claude" plugin update quota-bridge@quota-tools </dev/null >/dev/null 2>&1
      echo "  Connecteur installé : envoie un message dans Claude Code pour voir tes quotas."
      return
    fi
    echo "  Le connecteur ne s'est pas installé : $(tail -2 "$tmp/connecteur.log")"
  fi
  echo
  echo "⚠ Dernière étape à faire toi-même : ouvre Claude Code et tape"
  echo "  /plugin install quota-bridge --marketplace $REPO"
}

main "$@"
