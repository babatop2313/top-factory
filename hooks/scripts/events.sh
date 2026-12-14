#!/usr/bin/env bash
# Journal d'activité et notifications de la factory (tableau de bord).
# Appelé par les hooks : events.sh <session_start|session_end|prompt|agent_start|agent_end|stop|notification|permission_request|bash|file>
#
#  - écrit un événement dans ${TOP_FACTORY_HOME:-~/.top-factory}/events/<projet>.jsonl et inscrit le projet
#    dans projects.json ;
#  - envoie une notification (bureau et/ou ntfy) SEULEMENT quand c'est utile (réglable dans config.json) :
#      validation  — une commande s'est arrêtée (⏸) : ta décision est nécessaire pour continuer ;
#      permission  — Claude attend ton autorisation (hook PermissionRequest : ce qui est demandé, sans contenu) ;
#      task_done   — Claude a complètement terminé (aucun agent encore au travail, tâche d'au moins minTaskSeconds) ;
#      handoff     — un agent passe la main à un autre ;
#  - régénère le tableau de bord (dashboard.html) en arrière-plan.
# Ne bloque JAMAIS Claude (exit 0 dans tous les cas) et n'écrit RIEN sur la sortie standard
# (pour SessionStart, la sortie serait injectée dans le contexte de Claude).
# Les notifications ne contiennent que le projet, l'étape et la branche : jamais de code ni de texte de Claude.
# Historique « quel agent a fait quoi » : fichiers modifiés par chaque agent (chemins seulement) et sa ligne
# « Bilan : … » (une phrase écrite pour le journal) ; rien d'autre de ses messages n'est gardé.
set -uo pipefail
exec 3>&1 1>/dev/null            # toute sortie accidentelle part dans le vide
source "$(dirname "$0")/lib.sh"
command -v jq >/dev/null 2>&1 || exit 0

kind="${1:-}"
input=$(cat); input=${input//$'\r'/}
root=$(project_root)
[ -f "$root/.claude/factory.json" ] || exit 0       # projet sans factory : rien à suivre

home="${TOP_FACTORY_HOME:-$HOME/.top-factory}"
mkdir -p "$home/events" 2>/dev/null || exit 0
# Worktree secondaire (features en parallèle) : rangé dans le projet principal, avec le nom du worktree.
proj=$(main_root); wt=""; [ "$proj" = "$root" ] || wt="${root##*/}"
name=${proj##*/}
ck=$(printf '%s' "$proj" | cksum); pid="${name//[^A-Za-z0-9._-]/-}-${ck%% *}"
branch=$(git -C "$root" symbolic-ref --short -q HEAD 2>/dev/null || git -C "$root" rev-parse --abbrev-ref HEAD 2>/dev/null || true)
# Un seul programme par champ lu (sous Windows, chaque programme lancé coûte 30 à 50 ms) : chaîne <<<, troncature dans jq.
j() { jq -r "($1 // empty) | if type == \"string\" then .[0:2000] else . end" <<< "$input" 2>/dev/null; }

title=""; detail=""; ev=""; a=""; aid=""
run="$home/run"; sid="$(j .session_id)"; sid="${sid//[^A-Za-z0-9._-]/-}"
rel_path() {
  local f r; f="$(printf '%s' "$1" | tr '\\' '/')"; r="$(printf '%s' "$root" | tr '\\' '/')"
  command -v cygpath >/dev/null 2>&1 && [ -n "$f" ] && f="$(cygpath -u "$f" 2>/dev/null || printf '%s' "$f")"
  case "$f" in "$r"/*) f="${f#"$r"/}" ;; *) f="$(basename "$f")" ;; esac
  printf '%s' "$f" | tr -d '\000-\037' | cut -c1-200
}
# Type d'agent : champ agent_type ; à défaut (agent repris, par exemple), retrouvé par son identifiant agent_id.
agent_of() {
  local t; t="$(j '.agent_type // .subagent_type')"; t="${t##*:}"
  if [ -z "$t" ] && [ -n "$aid" ] && [ -f "$home/events/$pid.jsonl" ]; then
    t=$(tail -n 300 "$home/events/$pid.jsonl" | jq -rs --arg id "$aid" \
          '[.[] | objects | select(.agentId == $id and .agent != null)] | last | .agent // empty' 2>/dev/null)
  fi
  printf '%s' "$t"
}
case "$kind" in
  file)
    # PostToolUse (Edit|Write) : chemin du fichier modifié, rattaché à l'agent qui travaille (identifiant fourni par
    # Claude Code, sinon dernier agent ouvert de la session, sinon la session principale). Aucun événement écrit ici.
    mkdir -p "$run" 2>/dev/null || exit 0
    f="$(rel_path "$(j '.tool_input.file_path // .tool_input.notebook_path')")"; [ -n "$f" ] || exit 0
    who_id="$(j .agent_id | tr -d '\n' | tr -c 'A-Za-z0-9._-' '-')"
    [ -n "$who_id" ] || who_id="$(tail -n 1 "$run/$sid.open" 2>/dev/null)"
    printf '%s\n' "$f" >> "$run/$sid.${who_id:-main}.files" 2>/dev/null
    exit 0 ;;
  session_start)
    ev="session_start"; title="Session ouverte"; detail="$(j .source)"
    find "$run" -type f -mtime +2 -delete 2>/dev/null ;;
  session_end)
    ev="session_end"; title="Session fermée"; detail="$(j .reason)" ;;
  prompt)
    # Le texte de la demande n'est jamais enregistré : seulement le nom d'une commande de la factory, s'il y en a une.
    ev="prompt"; title="Nouvelle demande"
    c=$(j .prompt | head -n 1 | sed -nE 's#^[[:space:]]*/(top-factory:)?(feature|fix-bug|integrate|design-system|design-screen|design-improve|design-link|design-project|review-mr|add-frontend|add-integration|add-ci|architecture|backlog|init|init-architecture)([[:space:]].*)?$#\2#p')
    if [ -n "$c" ]; then
      a="cmd:$c"; title="Commande /$c lancée"
      case "$(j .prompt | head -n 1)" in *--front*) detail="périmètre : frontend" ;; *--back*) detail="périmètre : backend" ;; esac
      case "$(j .prompt | head -n 1)" in *--resume*) detail="reprise${detail:+ — $detail}" ;; esac
      # Identifiant de la story seulement (lettres, chiffres, . _ -), jamais le reste du texte.
      st=$(j .prompt | head -n 1 | sed -nE 's#.*--story[[:space:]]+([A-Za-z0-9._-]{1,40}).*#\1#p')
      [ -n "$st" ] && detail="story $st${detail:+ — $detail}"
    fi ;;
  agent_start)
    aid="$(j .agent_id)"; a="$(agent_of)"; ev="agent_start"; if [ -n "$a" ]; then title="Agent $a au travail"; else title="Un agent se met au travail"; fi
    if [ -n "$aid" ] && mkdir -p "$run" 2>/dev/null; then printf '%s\n' "$(printf '%s' "$aid" | tr -c 'A-Za-z0-9._-' '-')" >> "$run/$sid.open"; fi ;;
  agent_end)
    aid="$(j .agent_id)"; a="$(agent_of)"; ev="agent_end"; if [ -n "$a" ]; then title="Agent $a a terminé"; else title="Un agent a terminé"; fi
    # Seule la ligne « Bilan : … » de l'agent est gardée (une phrase, sans code), jamais le reste de son message.
    detail="$(printf '%s' "$input" | jq -r '.last_assistant_message // empty' 2>/dev/null | tr -d '\r' \
      | grep -iE '^[[:space:]>*_-]*(\*\*)?bilan[[:space:]]*(\*\*)?[[:space:]]*:' | tail -n 1 \
      | sed -E 's/^[[:space:]>*_-]*(\*\*)?[Bb][Ii][Ll][Aa][Nn][[:space:]]*(\*\*)?[[:space:]]*:[[:space:]]*(\*\*)?[[:space:]]*//; s/`//g; s/\*\*//g' | cut -c1-220)"
    akey="$(printf '%s' "$aid" | tr -c 'A-Za-z0-9._-' '-')"
    if [ -n "$akey" ] && [ -f "$run/$sid.$akey.files" ]; then
      files_json="$(awk '!seen[$0]++' "$run/$sid.$akey.files" | head -n 40 | jq -Rcs 'split("\n") | map(select(length > 0))')"
      nfiles="$(awk '!seen[$0]++' "$run/$sid.$akey.files" | wc -l | tr -d ' ')"
      rm -f "$run/$sid.$akey.files"
    fi
    if [ -n "$akey" ] && [ -f "$run/$sid.open" ]; then
      grep -vxF "$akey" "$run/$sid.open" > "$run/$sid.open.tmp" 2>/dev/null; mv "$run/$sid.open.tmp" "$run/$sid.open" 2>/dev/null
    fi ;;
  stop)
    msg="$(j .last_assistant_message)"
    # Attente de l'humain : symbole « ⏸ » (règle de la factory) ou, à défaut, une demande explicite à la fin du message.
    tail_msg=$(printf '%s' "$msg" | tail -c 600)
    if printf '%s' "$msg" | grep -q '⏸' || printf '%s' "$tail_msg" | grep -Eiq \
         "(j'attends|en attendant|attends?|attente de) (ta|votre|tes|vos) (validation|décision|decision|réponse|reponse|accord|choix|retour)|(tu valides|valides-tu|validez-vous|vous validez|je commite \?|je pousse \?)"; then
      ev="validation"; title="Validation requise"
      detail="$(printf '%s\n' "$msg" | grep '⏸' | tail -n 1 | sed -E 's/^[[:space:]#>*]+//')"
      [ -n "$detail" ] || detail="$(printf '%s\n' "$msg" | grep -v '^[[:space:]]*$' | tail -n 1 | sed -E 's/^[[:space:]#>*]+//')"
      detail="${detail#⏸}"; detail="${detail#️}"; detail="$(printf '%s' "$detail" | sed -E 's/^[[:space:]]+//' | cut -c1-200)"
    else
      ev="turn_end"; title="Claude a terminé — à toi de jouer"
    fi ;;
  permission_request)
    # Ce que Claude demande, sans le contenu : chemin du fichier (dans le projet), nom de la commande (au plus trois mots
    # simples, jamais ses arguments), domaine consulté, outil MCP. Ne renvoie rien : la demande s'affiche comme d'habitude.
    tn="$(j .tool_name)"; pact=""; pshort=""
    case "$tn" in
      Edit|Write|MultiEdit|NotebookEdit|Read)
        f="$(j '.tool_input.file_path // .tool_input.notebook_path' | tr '\\' '/')"; r="$(printf '%s' "$root" | tr '\\' '/')"
        command -v cygpath >/dev/null 2>&1 && [ -n "$f" ] && f="$(cygpath -u "$f" 2>/dev/null || printf '%s' "$f")"
        case "$f" in "$r"/*) f="${f#"$r"/}" ;; *) f="$(basename "$f")" ;; esac
        f="$(printf '%s' "$f" | tr -d '\000-\037' | cut -c1-160)"
        if [ "$tn" = Read ]; then pact="lire le fichier $f"; pshort="lire un fichier ($(basename "$f"))"
        else pact="modifier le fichier $f"; pshort="modifier un fichier ($(basename "$f"))"; fi ;;
      Bash|PowerShell)
        c="$(j .tool_input.command | head -n 1 | sed -E 's/^[[:space:]]*(cd[[:space:]]+[^;&|]*(&&|;)[[:space:]]*)+//; s/(&&|\|\||;|\|).*$//')"
        prog="$(printf '%s' "$c" | awk '{ o=""; for (i = 1; i <= NF && i <= 3; i++) { if ($i !~ /^[a-z.\/][a-z0-9:._\/-]*$/ || length($i) > 30) break; o = o (o ? " " : "") $i } print o }')"
        [ -n "$prog" ] || prog="une commande"
        pact="lancer la commande « $prog »"; pshort="lancer une commande (${prog%% *})" ;;
      WebFetch)
        d="$(j .tool_input.url | sed -nE 's#^[a-z]+://([A-Za-z0-9.-]+).*#\1#p')"
        pact="consulter ${d:-une page web}"; pshort="$pact" ;;
      mcp__*)
        pact="utiliser l'outil ${tn#mcp__}"; pshort="utiliser un outil MCP (${tn#mcp__})" ;;
      "") pact="continuer"; pshort="continuer" ;;
      *) pact="utiliser l'outil $tn"; pshort="$pact" ;;
    esac
    ev="permission"; title="Autorisation demandée"; detail="Claude demande l'autorisation de $pact." ;;
  notification)
    nt="$(j '.notification_type // .type')"; m="$(j .message)"
    case "$nt$m" in
      *permission*)
        # Déjà enregistrée par le hook PermissionRequest (avec ce qui est demandé) : pas de doublon.
        if tail -n 1 "$home/events/$pid.jsonl" 2>/dev/null | jq -e --arg s "$(j .session_id)" \
             'select(.kind == "permission" and .session == $s and (now - (.ts | fromdateiso8601)) < 30)' >/dev/null 2>&1; then
          exit 0
        fi
        ev="permission"; title="Autorisation demandée"
        tool=$(printf '%s' "$m" | sed -nE 's/.*permission to use ([A-Za-z0-9_:.-]+).*/\1/p')
        detail="Claude demande ton autorisation${tool:+ pour utiliser $tool}." ;;
      *) ev="attention"; title="Claude attend ta réponse"; detail="$m" ;;
    esac ;;
  bash)
    cmd="$(j .tool_input.command)"
    if printf '%s' "$cmd" | grep -Eq '(^|[;&|[:space:]])git[[:space:]]+commit([[:space:]]|$)'; then
      ev="commit"; title="Commit"; detail="$(git -C "$root" log -1 --format=%s 2>/dev/null | cut -c1-200)"
    elif printf '%s' "$cmd" | grep -Eq '(^|[;&|[:space:]])git[[:space:]]+push([[:space:]]|$)'; then
      ev="push"; title="Branche poussée"; detail="$branch"
    else
      exit 0
    fi ;;
  *) exit 0 ;;
esac

TZ=UTC0 printf -v ts '%(%Y-%m-%dT%H:%M:%SZ)T' -1 2>/dev/null || ts=$(date -u +%Y-%m-%dT%H:%M:%SZ)
case "$ts" in 20*Z) ;; *) ts=$(date -u +%Y-%m-%dT%H:%M:%SZ) ;; esac
file="$home/events/$pid.jsonl"
jq -cn --arg ts "$ts" --arg k "$ev" --arg t "$title" --arg d "$detail" --arg b "$branch" --arg s "$(j .session_id)" \
  --arg ag "$a" --arg aid "$aid" --argjson files "${files_json:-null}" --arg nf "${nfiles:-}" --arg wt "$wt" \
  '{ts: $ts, kind: $k, title: $t, detail: $d, branch: $b, session: $s}
    + (if $wt != "" then {worktree: $wt} else {} end)
    + (if $aid != "" then {agentId: $aid} else {} end)
    + (if $files != null then {files: $files, nfiles: ($nf | tonumber? // ($files | length))} else {} end)
    + (if ($ag | startswith("cmd:")) then {command: ($ag | ltrimstr("cmd:"))} elif $ag != "" then {agent: $ag} else {} end)' \
  >> "$file" 2>/dev/null
# Rétention : 1000 derniers événements par projet.
# Taille du journal vérifiée une fois sur vingt environ : inutile de compter ses lignes à chaque événement.
if [ $((RANDOM % 20)) -eq 0 ] && [ "$(wc -l < "$file" 2>/dev/null | tr -d ' ')" -gt 6000 ]; then
  tail -n 5000 "$file" > "$file.tmp" 2>/dev/null && mv "$file.tmp" "$file"
fi

# --- Registre des projets ---
reg="$home/projects.json"
[ -s "$reg" ] || printf '{}' > "$reg"
cfg="$root/.claude/factory.json"
tmp="$reg.$$.tmp"
if jq --arg id "$pid" --arg n "$name" --arg p "$proj" --arg ts "$ts" --arg v "$(kit_version)" \
      --slurpfile f "$cfg" \
      '.[$id] = {name: $n, path: $p, lastSeen: $ts, kit: $v,
                 architecture: ($f[0].architecture // ""), backend: ($f[0].backend // "backend"),
                 baseBranch: ($f[0].baseBranch // "develop"),
                 frontend: (if ($f[0] | has("frontend")) then $f[0].frontend else "frontend" end)}' \
      "$reg" > "$tmp" 2>/dev/null; then
  mv "$tmp" "$reg"
else
  rm -f "$tmp"
fi

# --- Notification : seulement quand l'humain doit intervenir, quand tout est fini, ou à un passage de relais ---
conf="$home/config.json"
[ -f "$conf" ] || jq -n '{notifications: {desktop: true, events: ["validation", "permission", "task_done", "handoff"],
                          minTaskSeconds: 30, ntfy: {server: "https://ntfy.sh", topic: ""}}}' > "$conf" 2>/dev/null
recent=$(tail -n 120 "$file" 2>/dev/null)
# Agents encore au travail (depuis le début de la session).
open=$(printf '%s\n' "$recent" | jq -s '[.[] | objects | select(.kind == "agent_start" or .kind == "agent_end" or .kind == "session_start")]
         | reduce .[] as $e (0; if $e.kind == "session_start" then 0 elif $e.kind == "agent_start" then . + 1
                                 elif . > 0 then . - 1 else 0 end)' 2>/dev/null || echo 0)
feature="${branch#*/}"
F=""; base=$(jq -r '.baseBranch // "develop"' "$cfg" 2>/dev/null)
case "$branch" in ""|HEAD|main|master|"$base") ;; *) F="« $feature »" ;; esac
who() { case "$1" in
  spec-writer) echo "la rédactrice de specs" ;; architect) echo "l'architecte" ;; backend-dev) echo "le développeur backend" ;;
  frontend-dev) echo "le développeur frontend" ;; test-writer) echo "l'auteur des tests" ;; reviewer) echo "le relecteur" ;;
  designer) echo "le designer" ;;
  *) echo "l'agent ${1:-inconnu}" ;; esac; }
what() { case "$1" in
  spec-writer) echo "la spec" ;; architect) echo "le plan technique" ;; reviewer) echo "le verdict de la revue" ;;
  designer) echo "les maquettes" ;;
  test-writer) echo "les tests" ;; backend-dev|frontend-dev) echo "le code" ;; *) echo "la proposition de Claude" ;; esac; }
to_who() { local w; w=$(who "$1"); case "$w" in "le "*) echo "au ${w#le }" ;; *) echo "à $w" ;; esac; }
cap() { printf '%s%s' "$(printf '%s' "${1:0:1}" | tr '[:lower:]' '[:upper:]')" "${1:1}"; }
last_agent() { printf '%s\n' "$recent" | jq -rs --arg k "$1" '[.[] | objects | select(.kind == $k and .agent != null)] | .[-2:] | map(.agent) | .[]' 2>/dev/null; }
notif=""; nbody=""
case "$ev" in
  validation)
    prev=$(last_agent agent_end | tail -n 1)
    notif="validation"; nbody="Ta décision est nécessaire : relis $(what "$prev")${F:+ de $F}, puis réponds pour que Claude continue." ;;
  permission)
    notif="permission"
    if [ -n "${pshort:-}" ]; then nbody="Claude attend ton autorisation pour $pshort${F:+ — feature $F}. Réponds dans ta session."
    else nbody="Claude attend ton autorisation${tool:+ pour utiliser $tool}${F:+ (feature $F)}. Réponds dans ta session."; fi ;;
  turn_end)
    if [ "${open:-0}" -eq 0 ]; then
      secs=$(printf '%s\n' "$recent" | jq -rs '[.[] | objects | select(.kind == "prompt")] | last | if . then (now - (.ts | fromdateiso8601) | floor) else 999999 end' 2>/dev/null || echo 999999)
      min=$(jq -r '.notifications.minTaskSeconds // 30' "$conf" 2>/dev/null || echo 30)
      if [ "${secs:-0}" -ge "${min:-30}" ]; then
        dur=""; [ "$secs" -lt 999999 ] && [ "$secs" -ge 5 ] && { [ "$secs" -ge 120 ] && dur=" en $((secs / 60)) min" || dur=" en ${secs} s"; }
        notif="task_done"; nbody="${F:+$F : }Claude a terminé$dur. À toi de jouer."
      fi
    fi ;;
  agent_start)
    prev=$(last_agent agent_end | tail -n 1)
    again=$(printf '%s\n' "$recent" | jq -rs --arg a "$a" '[.[] | objects | select(.kind == "agent_start" and .agent == $a)] | .[-2:]
              | if length == 2 then ((.[1].ts | fromdateiso8601) - (.[0].ts | fromdateiso8601)) < 120 else false end' 2>/dev/null)
    if [ "$again" != "true" ]; then
      notif="handoff"
      if [ -n "$prev" ] && [ "$prev" != "$a" ]; then nbody="$(cap "$(who "$prev")") passe la main $(to_who "$a")${F:+ ($F)}."
      else nbody="$(cap "$(who "$a")") se met au travail${F:+ sur $F}."; fi
    fi ;;
esac
# Ancien réglage : « turn_end » vaut « task_done ».
wanted=$(jq -r --arg k "$notif" '(.notifications.events // ["validation","permission","task_done","handoff"])
           | map(if . == "turn_end" then "task_done" else . end) | index($k) != null' "$conf" 2>/dev/null)
mode="${TOP_FACTORY_NOTIFY:-on}"                     # on | off | dry (tests : écrit dans notify.log)
if [ -n "$notif" ] && [ "$wanted" = "true" ] && [ "$mode" != "off" ]; then
  case "$notif" in
    validation) ntitle="$name · ta validation est requise" ;;
    permission) ntitle="$name · autorisation demandée" ;;
    task_done)  ntitle="$name · travail terminé" ;;
    handoff)    ntitle="$name · relais entre agents" ;;
  esac
  topic=$(jq -r '.notifications.ntfy.topic // ""' "$conf" 2>/dev/null)
  server=$(jq -r '.notifications.ntfy.server // "https://ntfy.sh"' "$conf" 2>/dev/null)
  desktop=$(jq -r 'if .notifications.desktop == false then "false" else "true" end' "$conf" 2>/dev/null)
  prio=3; tag="robot"
  case "$notif" in validation|permission) prio=4; tag="raised_hand" ;; task_done) tag="white_check_mark" ;; handoff) prio=2; tag="arrows_counterclockwise" ;; esac
  payload=$(jq -cn --arg tp "$topic" --arg t "$ntitle" --arg m "$nbody" --argjson p "$prio" --arg tag "$tag" \
    '{topic: $tp, title: $t, message: $m, priority: $p, tags: [$tag]}')
  if [ "$mode" = "dry" ]; then
    { [ "$desktop" = "true" ] && echo "desktop|$ntitle|$nbody"; [ -n "$topic" ] && echo "ntfy|${server%/}|$payload"; } >> "$home/notify.log"
  else
    if [ "$desktop" = "true" ]; then
      export TF_TITLE="$ntitle" TF_BODY="$nbody"
      case "$(uname -s)" in
        MINGW*|MSYS*|CYGWIN*)
          ( powershell.exe -NoProfile -NonInteractive -Command '
              [Windows.UI.Notifications.ToastNotificationManager, Windows.UI.Notifications, ContentType = WindowsRuntime] > $null
              $t = [Windows.UI.Notifications.ToastNotificationManager]::GetTemplateContent([Windows.UI.Notifications.ToastTemplateType]::ToastText02)
              $x = $t.GetElementsByTagName("text")
              $x.Item(0).AppendChild($t.CreateTextNode($env:TF_TITLE)) > $null
              $x.Item(1).AppendChild($t.CreateTextNode($env:TF_BODY)) > $null
              $id = "{1AC14E77-02E7-4E5D-B744-2EB1AE5198B7}\WindowsPowerShell\v1.0\powershell.exe"
              [Windows.UI.Notifications.ToastNotificationManager]::CreateToastNotifier($id).Show([Windows.UI.Notifications.ToastNotification]::new($t))
            ' >/dev/null 2>&1 & ) ;;
        Darwin)
          ( osascript -e 'display notification (system attribute "TF_BODY") with title (system attribute "TF_TITLE")' >/dev/null 2>&1 & ) ;;
        *)
          command -v notify-send >/dev/null 2>&1 && ( notify-send "$TF_TITLE" "$TF_BODY" >/dev/null 2>&1 & ) ;;
      esac
    fi
    if [ -n "$topic" ] && command -v curl >/dev/null 2>&1; then
      auth=(); [ -n "${TOP_FACTORY_NTFY_TOKEN:-}" ] && auth=(-H "Authorization: Bearer $TOP_FACTORY_NTFY_TOKEN")
      ( curl -s -m 8 ${auth[@]+"${auth[@]}"} -H "Content-Type: application/json" -d "$payload" "${server%/}" >/dev/null 2>&1 & )
    fi
  fi
fi

# --- Tableau de bord, régénéré en arrière-plan ---
if [ "${TOP_FACTORY_DASHBOARD_SYNC:-0}" = "1" ]; then
  bash "$(dirname "$0")/dashboard.sh" >/dev/null 2>&1
else
  # Génération déjà en cours : elle recommencera une fois à la fin (dashboard.sh), rien à lancer ici.
  # Verrou de plus de 5 minutes = génération morte (fenêtre fermée, poste mis en veille) : on relance quand même,
  # dashboard.sh reprend le verrou. Sans ça, plus aucune génération ne partirait.
  if [ -d "$home/dashboard.lock" ] && [ -z "$(find "$home/dashboard.lock" -maxdepth 0 -mmin +5 2>/dev/null)" ]; then
    : > "$home/dashboard.pending" 2>/dev/null
  else run_detached "$(dirname "$0")/dashboard.sh"; fi
fi
exit 0
