#!/usr/bin/env bash
# PreToolUse (Edit|Write|Read) : protège le verrou d'architecture, les fichiers sensibles
# et les migrations Flyway déjà écrites. exit 2 = blocage, stderr est renvoyé à Claude.
# En lecture (Read), seuls les fichiers sensibles sont refusés ; .env.example (noms sans valeur) reste lisible.
set -uo pipefail
source "$(dirname "$0")/lib.sh"
need_jq block

input=$(cat)
file=$(norm_path "$(printf '%s' "$input" | jq -r '.tool_input.file_path // ""')")
tool=$(printf '%s' "$input" | jq -r '.tool_name // ""')
[ -z "$file" ] && exit 0
if [ "$tool" = "Read" ]; then
  case "$file" in
    *.env|*.env.*|*/secrets/*|*.pem|*.key|*.jks|*.p12)
      [[ "$file" == *.env.example ]] && exit 0
      echo "Fichier sensible : $file ne se lit pas (il peut contenir des secrets). Demande à l'humain ce dont tu as besoin." >&2
      exit 2 ;;
  esac
  exit 0
fi

# Verrou : l'architecture est choisie une fois, par un humain, au démarrage du projet.
if [[ "$file" == */.claude/factory.json || "$file" == .claude/factory.json ]]; then
  echo "Fichier verrouillé : .claude/factory.json fixe l'architecture du projet et ne peut pas être modifié par Claude." >&2
  echo "Changer d'architecture en cours de projet est interdit. Si c'est vraiment nécessaire, c'est une décision humaine." >&2
  exit 2
fi

case "$file" in
  *.env|*.env.*|*/secrets/*|*.pem|*.key|*.jks|*.p12)
    [[ "$file" == *.env.example ]] && exit 0
    echo "Fichier sensible protégé : $file. Utilise des variables d'environnement." >&2
    exit 2 ;;
esac

# Une migration Flyway qui existe déjà ne doit jamais être modifiée.
if [[ "$file" == */db/migration/*.sql && -f "$file" ]]; then
  echo "Migration Flyway existante ($file) : ne la modifie pas, crée V<n+1>__....sql." >&2
  exit 2
fi

# Zone de la session (/jalon --zone) : fichier top-factory-zone dans le répertoire Git de CE dossier de travail
# (chaque worktree a le sien, jamais commité). back : ni le frontend ni docs/design/ ; front : seulement le frontend
# et docs/ (hors docs/design/) ; design : seulement docs/design/.
root="$(project_root)"
gd="$(cd "$root" 2>/dev/null && git rev-parse --git-dir 2>/dev/null)"; gd="${gd%$'\r'}"
if [ -n "$gd" ]; then
  case "$gd" in /*|[A-Za-z]:*) ;; *) gd="$root/$gd" ;; esac
  zf="$gd/top-factory-zone"
  if [ -f "$zf" ]; then
    zone="$(tr -d '\r\n ' < "$zf")"
    rel="$file"
    case "$file" in "$root"/*) rel="${file#"$root"/}" ;; /*|[A-Za-z]:*) rel="" ;; esac
    if [ -n "$rel" ]; then
      fe="$(frontend_rel)"; be="$(backend_rel)"
      under() { [ -n "$1" ] && [ "$1" != "." ] && case "$rel" in "$1"/*) return 0 ;; esac; return 1; }
      out=""
      case "$zone" in
        back)   { under "$fe" || under "docs/design"; } && out="le frontend et docs/design/ appartiennent aux zones front et design" ;;
        front)  if under "docs/design"; then out="docs/design/ appartient à la zone design"
                elif ! under "$fe" && ! under "docs"; then out="la zone front ne modifie que $fe/ et docs/ (hors docs/design/)"; fi ;;
        design) under "docs/design" || out="la zone design ne modifie que docs/design/" ;;
        *)      out="zone « $zone » inconnue dans $zf (back, front ou design attendu)" ;;
      esac
      if [ -n "$out" ]; then
        echo "Zone $zone : $rel est hors de la zone de cette session ($out)." >&2
        echo "Note le besoin dans « Points à revoir » du journal du jalon : il sera traité côté concerné." >&2
        echo "Retirer la zone (décision humaine) : supprimer $zf." >&2
        exit 2
      fi
    fi
  fi
fi

exit 0
