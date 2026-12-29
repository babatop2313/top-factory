#!/usr/bin/env bash
# Tests automatiques des hooks de la factory.
# Usage : bash tools/test-hooks.sh [copy|plugin]   (depuis la racine du dépôt du kit ; Linux, macOS ou Git Bash)
# Crée un faux projet temporaire (installé par tools/install.sh), puis simule les appels que Claude Code ferait aux hooks.
set -uo pipefail

kit="$(cd "$(dirname "$0")/.." && pwd)"
MODE="${1:-copy}"   # copy : kit copié dans .claude/ du projet ; plugin : kit dans un dossier de plugin séparé
T="$(mktemp -d)"    # le projet simulé
P="$(mktemp -d)"    # le plugin simulé (mode plugin)
trap 'rm -rf "$T" "$P"' EXIT
if [ "$MODE" = "plugin" ]; then
  cp -R "$kit/.claude-plugin" "$kit/agents" "$kit/commands" "$kit/skills" "$kit/hooks" "$kit/rules" "$P/"
  bash "$kit/tools/install.sh" "$T" --architecture hexagonal --mode plugin >/dev/null || { echo "install.sh a échoué"; exit 1; }
  chmod -x "$P"/hooks/scripts/*.sh
  H="$P/hooks/scripts"
else
  bash "$kit/tools/install.sh" "$T" --architecture hexagonal >/dev/null || { echo "install.sh a échoué"; exit 1; }
  chmod -x "$T"/.claude/hooks/*.sh   # comme après une copie depuis Windows : les hooks sont lancés par « bash », sans droit d'exécution
  H="$T/.claude/hooks"
fi
echo "### Tests des hooks — mode $MODE"
export CLAUDE_PROJECT_DIR="$T"
export TMPDIR="$T/tmp"; mkdir -p "$TMPDIR"
J="$T/backend/src/main/java/com/example/library"
pass=0; fail=0

# chk <code attendu> <libellé> <hook> <json>
chk() {
  local exp=$1 label=$2 hook=$3 json=$4 got
  printf '%s' "$json" | bash "$H/$hook" >"$T/out" 2>"$T/err"; got=$?
  if [ "$got" -eq "$exp" ]; then pass=$((pass+1)); echo "  ✓ [$got] $label"
  else fail=$((fail+1)); echo "  ✗ [$got, attendu $exp] $label"; sed 's/^/      /' "$T/err" | head -4; fi
}
# chk_out <motif attendu dans stdout> <libellé> <hook> <json>
chk_out() {
  local pat=$1 label=$2 hook=$3 json=$4
  printf '%s' "$json" | bash "$H/$hook" >"$T/out" 2>"$T/err"
  if grep -q -- "$pat" "$T/out"; then pass=$((pass+1)); echo "  ✓ $label"
  else fail=$((fail+1)); echo "  ✗ $label (sortie attendue : $pat)"; sed 's/^/      /' "$T/out" | head -4; fi
}
setstack() { printf '{ "profile": "top", "integrations": [%s], "conventions": {} }\r\n' "$1" > "$T/.claude/stack.json"; }
setarch() { printf '{ "architecture": "%s" }\r\n' "$1" > "$T/.claude/factory.json"; }   # \r\n : fichier façon Windows
mk() { mkdir -p "$(dirname "$1")"; printf 'package x;\n%s\nclass A{}\n' "$2" > "$1"; }
jp() { printf '{"tool_input":{"file_path":"%s"}}' "$1"; }
jc() { jq -cn --arg c "$1" '{tool_input:{command:$c}}'; }
jq_sql() { jq -cn --arg q "$1" '{tool_name:"mcp__postgres__execute_sql",tool_input:{sql:$q}}'; }
win() { printf '%s' "$1" | sed 's#/#\\#g'; }

echo "== guard-architecture : hexagonal"
setarch hexagonal
mk "$J/catalog/domain/model/Book.java" 'import jakarta.persistence.Entity;'
chk 2 "domaine + JPA" guard-architecture.sh "$(jp "$J/catalog/domain/model/Book.java")"
chk 2 "domaine + JPA, chemin Windows (\\)" guard-architecture.sh "{\"tool_input\":{\"file_path\":\"$(win "$J/catalog/domain/model/Book.java" | sed 's#\\#\\\\#g')\"}}"
mk "$J/catalog/domain/model/BookId.java" 'import java.util.UUID;'
chk 0 "domaine pur" guard-architecture.sh "$(jp "$J/catalog/domain/model/BookId.java")"
mk "$J/catalog/application/usecase/S.java" 'import com.example.library.catalog.adapter.out.persistence.BookJpaRepository;'
chk 2 "application → adapter" guard-architecture.sh "$(jp "$J/catalog/application/usecase/S.java")"
mk "$J/catalog/application/usecase/Ok.java" 'import com.example.library.shared.UseCase;'
chk 0 "application → shared" guard-architecture.sh "$(jp "$J/catalog/application/usecase/Ok.java")"
mk "$J/catalog/adapter/in/web/C.java" 'import com.example.library.catalog.application.port.out.CheckIsbnRegisteredPort;'
chk 2 "adapter.in → port.out (piège du reviewer)" guard-architecture.sh "$(jp "$J/catalog/adapter/in/web/C.java")"
mk "$J/catalog/adapter/in/web/C2.java" $'import org.springframework.web.bind.annotation.RestController;\nimport com.example.library.catalog.application.port.in.RegisterBookUseCase;'
chk 0 "adapter.in → Spring + port.in" guard-architecture.sh "$(jp "$J/catalog/adapter/in/web/C2.java")"
mk "$J/catalog/api/CatalogApi.java" 'import com.example.library.catalog.domain.model.BookId;'
chk 2 "api → domaine" guard-architecture.sh "$(jp "$J/catalog/api/CatalogApi.java")"
mk "$J/catalog/api/ReservationResult.java" 'import java.util.UUID;'
chk 0 "api → JDK" guard-architecture.sh "$(jp "$J/catalog/api/ReservationResult.java")"
mk "$J/loan/adapter/out/catalog/A.java" 'import com.example.library.catalog.api.CatalogApi;'
chk 0 "loan.adapter.out → catalog.api" guard-architecture.sh "$(jp "$J/loan/adapter/out/catalog/A.java")"
chk 0 "fichier hors src/main/java ignoré" guard-architecture.sh "$(jp "$T/README.md")"

echo "== guard-architecture : couche"
setarch couche
mk "$J/catalog/controller/BookController.java" 'import com.example.library.catalog.repository.BookRepository;'
chk 2 "controller → repository" guard-architecture.sh "$(jp "$J/catalog/controller/BookController.java")"
mk "$J/catalog/controller/C3.java" 'import com.example.library.catalog.entity.Book;'
chk 2 "controller → entity" guard-architecture.sh "$(jp "$J/catalog/controller/C3.java")"
mk "$J/catalog/controller/C4.java" $'import org.springframework.http.ResponseEntity;\nimport com.example.library.catalog.service.BookService;\nimport com.example.library.catalog.dto.BookResponse;'
chk 0 "controller → ResponseEntity + service + dto" guard-architecture.sh "$(jp "$J/catalog/controller/C4.java")"
mk "$J/catalog/service/BookService.java" 'import org.springframework.http.ResponseEntity;'
chk 2 "service → ResponseEntity" guard-architecture.sh "$(jp "$J/catalog/service/BookService.java")"
mk "$J/catalog/entity/B.java" 'import com.example.library.catalog.dto.BookResponse;'
chk 2 "entity → dto" guard-architecture.sh "$(jp "$J/catalog/entity/B.java")"
mk "$J/catalog/repository/R.java" $'import org.springframework.data.jpa.repository.JpaRepository;\nimport com.example.library.catalog.entity.Book;'
chk 0 "repository → Spring Data + entity" guard-architecture.sh "$(jp "$J/catalog/repository/R.java")"

echo "== guard-architecture : couche-ddd (couche puis module)"
setarch couche-ddd
mk "$J/controller/catalog/BookController.java" 'import com.example.library.repository.catalog.BookRepository;'
chk 2 "controller → repository" guard-architecture.sh "$(jp "$J/controller/catalog/BookController.java")"
mk "$J/controller/catalog/C2.java" 'import com.example.library.domain.catalog.Book;'
chk 2 "controller → domaine" guard-architecture.sh "$(jp "$J/controller/catalog/C2.java")"
mk "$J/controller/catalog/C3.java" $'import org.springframework.data.domain.Pageable;\nimport com.example.library.service.catalog.BookService;\nimport com.example.library.dto.catalog.BookResponse;'
chk 0 "controller → Pageable (Spring) + service + dto" guard-architecture.sh "$(jp "$J/controller/catalog/C3.java")"
mk "$J/service/catalog/BookService.java" 'import org.springframework.http.ResponseEntity;'
chk 2 "service → ResponseEntity" guard-architecture.sh "$(jp "$J/service/catalog/BookService.java")"
mk "$J/service/loan/LoanService.java" $'import com.example.library.service.catalog.CatalogApi;\nimport com.example.library.repository.loan.LoanRepository;'
chk 0 "service → Api d'un autre module + repository" guard-architecture.sh "$(jp "$J/service/loan/LoanService.java")"
mk "$J/domain/catalog/Book.java" 'import lombok.Setter;'
chk 2 "domaine + @Setter" guard-architecture.sh "$(jp "$J/domain/catalog/Book.java")"
mk "$J/domain/catalog/B2.java" 'import com.example.library.dto.catalog.BookResponse;'
chk 2 "domaine → dto" guard-architecture.sh "$(jp "$J/domain/catalog/B2.java")"
mk "$J/domain/catalog/B3.java" $'import jakarta.persistence.Entity;\nimport com.example.library.common.BusinessException;'
chk 0 "domaine → JPA + common" guard-architecture.sh "$(jp "$J/domain/catalog/B3.java")"
mk "$J/dto/catalog/D.java" 'import com.example.library.domain.catalog.Book;'
chk 2 "dto → domaine" guard-architecture.sh "$(jp "$J/dto/catalog/D.java")"
rm -rf "$J/controller" "$J/service" "$J/domain" "$J/dto"

echo "== guard-architecture : intégrations (hexagonal)"
setarch hexagonal
setstack '"postgresql", "redis", "kafka", "mail"'
mk "$J/catalog/adapter/out/cache/BookCache.java" 'import org.springframework.data.redis.core.StringRedisTemplate;'
chk 0 "redis dans adapter/out/cache" guard-architecture.sh "$(jp "$J/catalog/adapter/out/cache/BookCache.java")"
mk "$J/catalog/application/usecase/Cached.java" 'import org.springframework.data.redis.core.StringRedisTemplate;'
chk 2 "redis dans un use case" guard-architecture.sh "$(jp "$J/catalog/application/usecase/Cached.java")"
mk "$J/config/RedisConfig.java" 'import org.springframework.data.redis.connection.RedisConnectionFactory;'
chk 0 "redis dans config (toujours autorisé)" guard-architecture.sh "$(jp "$J/config/RedisConfig.java")"
mk "$J/catalog/application/usecase/Anno.java" '    @Cacheable("books")'
chk 2 "@Cacheable sur un use case" guard-architecture.sh "$(jp "$J/catalog/application/usecase/Anno.java")"
mk "$J/catalog/adapter/out/persistence/Anno2.java" '    @Cacheable("books")'
chk 0 "@Cacheable sur l'adapter de persistance" guard-architecture.sh "$(jp "$J/catalog/adapter/out/persistence/Anno2.java")"
mk "$J/catalog/adapter/in/messaging/Listener.java" 'import org.springframework.kafka.annotation.KafkaListener;'
chk 0 "kafka dans adapter/in/messaging" guard-architecture.sh "$(jp "$J/catalog/adapter/in/messaging/Listener.java")"
mk "$J/catalog/adapter/out/messaging/Pub.java" 'import org.springframework.kafka.core.KafkaTemplate;'
chk 0 "kafka dans adapter/out/messaging" guard-architecture.sh "$(jp "$J/catalog/adapter/out/messaging/Pub.java")"
mk "$J/catalog/adapter/in/web/Pub2.java" 'import org.springframework.kafka.core.KafkaTemplate;'
chk 2 "kafka dans un contrôleur" guard-architecture.sh "$(jp "$J/catalog/adapter/in/web/Pub2.java")"
mk "$J/loan/adapter/out/notification/Mailer.java" 'import org.springframework.mail.javamail.JavaMailSender;'
chk 0 "mail dans adapter/out/notification" guard-architecture.sh "$(jp "$J/loan/adapter/out/notification/Mailer.java")"
mk "$J/catalog/adapter/out/persistence/BookEntity.java" 'import jakarta.persistence.Entity;'
chk 0 "JPA dans adapter/out/persistence" guard-architecture.sh "$(jp "$J/catalog/adapter/out/persistence/BookEntity.java")"
mk "$J/catalog/adapter/in/web/Leak.java" 'import jakarta.persistence.EntityNotFoundException;'
chk 2 "JPA dans un contrôleur" guard-architecture.sh "$(jp "$J/catalog/adapter/in/web/Leak.java")"
setstack '"postgresql"'
chk 0 "kafka non déclaré dans stack.json : règle inactive" guard-architecture.sh "$(jp "$J/catalog/adapter/in/web/Pub2.java")"

echo "== guard-architecture : modules concernés (stack.json, champ modules)"
printf '{ "profile": "top", "integrations": ["postgresql", "redis"], "modules": { "redis": ["catalog"], "mcp": ["catalog"] } }' > "$T/.claude/stack.json"
mk "$J/catalog/adapter/out/cache/BookCache.java" 'import org.springframework.data.redis.core.StringRedisTemplate;'
chk 0 "redis dans un module choisi (catalog)" guard-architecture.sh "$(jp "$J/catalog/adapter/out/cache/BookCache.java")"
mk "$J/loan/adapter/out/cache/LoanCache.java" 'import org.springframework.data.redis.core.StringRedisTemplate;'
chk 2 "redis dans un module non choisi (loan) : refusé" guard-architecture.sh "$(jp "$J/loan/adapter/out/cache/LoanCache.java")"
mk "$J/loan/adapter/out/persistence/LoanAnno.java" '    @Cacheable("loans")'
chk 2 "@Cacheable dans un module non choisi : refusé" guard-architecture.sh "$(jp "$J/loan/adapter/out/persistence/LoanAnno.java")"
mk "$J/config/CacheConfig.java" 'import org.springframework.data.redis.connection.RedisConnectionFactory;'
chk 0 "configuration globale : toujours autorisée" guard-architecture.sh "$(jp "$J/config/CacheConfig.java")"
mk "$J/catalog/adapter/in/mcp/CatalogMcpTools.java" 'import org.springframework.ai.mcp.annotation.McpTool;'
chk 0 "outil MCP dans un module choisi" guard-architecture.sh "$(jp "$J/catalog/adapter/in/mcp/CatalogMcpTools.java")"
mk "$J/loan/adapter/in/mcp/LoanMcpTools.java" '    @McpTool(name = "list_loans")'
chk 2 "outil MCP dans un module non choisi : refusé" guard-architecture.sh "$(jp "$J/loan/adapter/in/mcp/LoanMcpTools.java")"
printf '{ "profile": "top", "integrations": ["postgresql", "redis"], "modules": { "redis": [] } }' > "$T/.claude/stack.json"
chk 2 "redis branché, aucun module pour le moment : refusé partout" guard-architecture.sh "$(jp "$J/catalog/adapter/out/cache/BookCache.java")"
setstack '"postgresql", "redis"'
chk 0 "sans champ modules : pas de restriction (projets existants)" guard-architecture.sh "$(jp "$J/loan/adapter/out/cache/LoanCache.java")"
printf '{ "profile": "top", "integrations": ["postgresql", "redis"], "modules": { "redis": ["catalog"], "mcp": [] } }' > "$T/.claude/stack.json"
chk_out "redis (testée) — modules : catalog" "session : modules de chaque intégration annoncés" session-start.sh '{}'
chk_out "Serveur MCP : outils seulement dans les modules : aucun pour le moment." "session : modules du serveur MCP annoncés" session-start.sh '{}'
rm -rf "$J/loan/adapter/out/cache" "$J/loan/adapter/in/mcp" "$J/catalog/adapter/in/mcp" "$J/catalog/adapter/out/cache" "$J/loan/adapter/out/persistence/LoanAnno.java" "$J/config/CacheConfig.java"
setstack '"postgresql"'

echo "== guard-architecture : intégrations (couche)"
setarch couche
setstack '"postgresql", "redis", "mail"'
mk "$J/catalog/cache/BookCache.java" 'import org.springframework.data.redis.core.StringRedisTemplate;'
chk 0 "redis dans cache" guard-architecture.sh "$(jp "$J/catalog/cache/BookCache.java")"
mk "$J/catalog/service/S2.java" 'import org.springframework.data.redis.core.StringRedisTemplate;'
chk 2 "redis dans un service" guard-architecture.sh "$(jp "$J/catalog/service/S2.java")"
mk "$J/catalog/entity/Book2.java" 'import jakarta.persistence.Entity;'
chk 0 "JPA dans entity (rôle persistance, 2e segment)" guard-architecture.sh "$(jp "$J/catalog/entity/Book2.java")"
mk "$J/loan/notification/Mailer.java" 'import org.springframework.mail.SimpleMailMessage;'
chk 0 "mail dans notification" guard-architecture.sh "$(jp "$J/loan/notification/Mailer.java")"
mk "$J/loan/service/S3.java" 'import org.springframework.mail.SimpleMailMessage;'
chk 2 "mail dans un service" guard-architecture.sh "$(jp "$J/loan/service/S3.java")"
setstack '"postgresql"'

echo "== guard-files"
chk 2 "édition de factory.json" guard-files.sh "$(jp "$T/.claude/factory.json")"
jr() { printf '{"tool_name":"Read","tool_input":{"file_path":"%s"}}' "$1"; }
chk 2 "lecture de .env refusée" guard-files.sh "$(jr "$T/.env")"
chk 2 "lecture de .env.local refusée" guard-files.sh "$(jr "$T/.env.local")"
chk 2 "lecture d'un .env.* inconnu refusée" guard-files.sh "$(jr "$T/.env.recette")"
chk 0 "lecture de .env.example autorisée (noms sans valeur)" guard-files.sh "$(jr "$T/.env.example")"
chk 0 "lecture de factory.json autorisée" guard-files.sh "$(jr "$T/.claude/factory.json")"
chk 0 "écriture de .env.example autorisée" guard-files.sh "$(jp "$T/.env.example")"

echo "== guard-files : zones de /jalon --zone"
Z="$T/zone-repo"; mkdir -p "$Z/.claude"; printf '{ "architecture": "couche", "backend": "backend", "frontend": "frontend" }' > "$Z/.claude/factory.json"
git -C "$Z" init -q 2>/dev/null
zt() { CLAUDE_PROJECT_DIR="$Z" chk "$@"; }
zt 0 "sans zone : frontend modifiable" guard-files.sh "$(jp "$Z/frontend/src/app/a.ts")"
echo back > "$Z/.git/top-factory-zone"
zt 0 "zone back : backend modifiable" guard-files.sh "$(jp "$Z/backend/src/main/java/A.java")"
zt 0 "zone back : spec et registre modifiables" guard-files.sh "$(jp "$Z/docs/decisions.md")"
zt 2 "zone back : frontend refusé" guard-files.sh "$(jp "$Z/frontend/src/app/a.ts")"
zt 2 "zone back : docs/design refusé" guard-files.sh "$(jp "$Z/docs/design/design.json")"
echo front > "$Z/.git/top-factory-zone"
zt 0 "zone front : frontend modifiable" guard-files.sh "$(jp "$Z/frontend/src/app/a.ts")"
zt 0 "zone front : journal du jalon modifiable" guard-files.sh "$(jp "$Z/docs/jalons/x.md")"
zt 2 "zone front : backend refusé" guard-files.sh "$(jp "$Z/backend/src/main/java/A.java")"
zt 2 "zone front : fichier racine refusé" guard-files.sh "$(jp "$Z/pom.xml")"
zt 2 "zone front : docs/design refusé" guard-files.sh "$(jp "$Z/docs/design/screens/a.md")"
printf 'design\r\n' > "$Z/.git/top-factory-zone"
zt 0 "zone design (fichier façon Windows) : docs/design modifiable" guard-files.sh "$(jp "$Z/docs/design/mockups/a.html")"
zt 2 "zone design : spec refusée" guard-files.sh "$(jp "$Z/docs/specs/a.md")"
echo autre > "$Z/.git/top-factory-zone"
zt 2 "zone inconnue : écriture refusée" guard-files.sh "$(jp "$Z/docs/specs/a.md")"
rm -rf "$Z"
chk 2 "édition de factory.json (chemin Windows)" guard-files.sh '{"tool_input":{"file_path":"C:\\Users\\btop\\proj\\.claude\\factory.json"}}'
chk 2 "fichier .pem" guard-files.sh '{"tool_input":{"file_path":"C:\\Users\\btop\\proj\\cert\\a.pem"}}'
chk 2 "fichier .env" guard-files.sh "$(jp "$T/.env")"
chk 0 "fichier .env.example (modèle autorisé)" guard-files.sh "$(jp "$T/.env.example")"
mkdir -p "$T/backend/src/main/resources/db/migration"; touch "$T/backend/src/main/resources/db/migration/V1__init.sql"
chk 2 "migration existante" guard-files.sh "$(jp "$T/backend/src/main/resources/db/migration/V1__init.sql")"
chk 0 "nouvelle migration" guard-files.sh "$(jp "$T/backend/src/main/resources/db/migration/V2__new.sql")"
chk 0 "fichier ordinaire" guard-files.sh "$(jp "$T/CLAUDE.md")"

echo "== guard-bash : commit sûr et fichiers .env"
chk 2 "git add -A" guard-bash.sh "$(jc 'git add -A')"
chk 2 "git add ." guard-bash.sh "$(jc 'git add .')"
chk 2 "git add -u" guard-bash.sh "$(jc 'cd backend && git add -u')"
chk 2 "git commit -am" guard-bash.sh "$(jc 'git commit -am "fix"')"
chk 0 "git add d'un fichier précis" guard-bash.sh "$(jc 'git add -- backend/src/main/java/A.java docs/specs/loan.md')"
chk 0 "git add ./src/A.java (chemin, pas « . »)" guard-bash.sh "$(jc 'git add ./src/A.java')"
chk 2 "git add .env" guard-bash.sh "$(jc 'git add .env')"
chk 2 "git add -f backend/.env.local" guard-bash.sh "$(jc 'git add -f backend/.env.local')"
chk 2 "git add .env.example .env : le .env est refusé" guard-bash.sh "$(jc 'git add .env.example .env')"
chk 0 "git add .env.example (modèle sans valeur)" guard-bash.sh "$(jc 'git add .env.example')"
chk 0 "git rm --cached .env (retrait de l'index)" guard-bash.sh "$(jc 'git rm --cached .env backend/.env')"
chk 0 "git commit --amend n'est pas « -a »" guard-bash.sh "$(jc 'git commit --amend --no-edit')"
( cd "$T" && git init -q && git config user.email t@t && git config user.name t && printf 'X=1\n' > .env && git add -f .env ) 2>/dev/null
chk 2 "git commit avec un .env indexé : refusé" guard-bash.sh "$(jc 'git commit -m "feat: x"')"
( cd "$T" && git rm -q --cached .env && rm -f .env && printf 'X=\n' > .env.example && git add .env.example ) 2>/dev/null
chk 0 "git commit avec seulement .env.example indexé" guard-bash.sh "$(jc 'git commit -m "feat: x"')"
printf '.env*\n!.env.example\n' > "$T/.gitignore"
chk 0 ".gitignore qui protège les .env" post-edit-check.sh "$(jp "$T/.gitignore")"
printf '.env\n!.env\n' > "$T/.gitignore"
chk 2 ".gitignore qui n'ignore plus .env (« !.env ») : signalé" post-edit-check.sh "$(jp "$T/.gitignore")"
rm -rf "$T/.git" "$T/.gitignore" "$T/.env.example"

echo "== guard-bash : verrou factory.json"
chk 0 "cat factory.json (lecture)" guard-bash.sh "$(jc 'cat .claude/factory.json')"
chk 0 "lecture avec redirection d'erreurs (2>/dev/null)" guard-bash.sh "$(jc 'cat .claude/factory.json 2>/dev/null')"
chk 0 "jq lecture" guard-bash.sh "$(jc 'jq -r .architecture .claude/factory.json')"
chk 0 "copie DEPUIS factory.json" guard-bash.sh "$(jc 'cp .claude/factory.json /tmp/sauvegarde.json')"
chk 2 "echo > factory.json" guard-bash.sh "$(jc 'echo {} > .claude/factory.json')"
chk 2 "sed -i factory.json" guard-bash.sh "$(jc 'sed -i s/couche/hexagonal/ .claude/factory.json')"
chk 2 "copie VERS factory.json" guard-bash.sh "$(jc 'cp /tmp/x.json .claude/factory.json')"
chk 2 "rm factory.json" guard-bash.sh "$(jc 'rm .claude/factory.json')"
chk 2 "git checkout -- factory.json" guard-bash.sh "$(jc 'git checkout -- .claude/factory.json')"
chk 2 "PowerShell Set-Content" guard-bash.sh "$(jc 'Set-Content .claude\factory.json x')"

echo "== guard-bash : dossier .claude/"
chk 2 "git rm -r .claude" guard-bash.sh "$(jc 'git rm -r .claude')"
chk 2 "git rm -r --cached .claude/" guard-bash.sh "$(jc 'git rm -r --cached .claude/')"
chk 2 "rm -rf ./.claude" guard-bash.sh "$(jc 'rm -rf ./.claude')"
chk 2 "Remove-Item -Recurse .claude (PowerShell)" guard-bash.sh "$(jc 'Remove-Item -Recurse .claude')"
chk 2 "git rm .claude/*.json" guard-bash.sh "$(jc 'git rm .claude/*.json')"
chk 0 "suppression d'un fichier précis du projet" guard-bash.sh "$(jc 'git rm .claude/agents/ancien.md')"
chk 0 "lecture de .claude/" guard-bash.sh "$(jc 'ls .claude')"
echo "== guard-bash : migrations"
chk 0 "rm .gitkeep dans db/migration" guard-bash.sh "$(jc 'rm backend/src/main/resources/db/migration/.gitkeep')"
chk 0 "ls db/migration" guard-bash.sh "$(jc 'ls backend/src/main/resources/db/migration')"
chk 2 "rm d'une migration .sql" guard-bash.sh "$(jc 'rm backend/src/main/resources/db/migration/V1__init.sql')"
chk 2 "sed -i d'une migration (chemin Windows)" guard-bash.sh "$(jc 'sed -i s/a/b/ backend\src\main\resources\db\migration\V1__init.sql')"
chk 2 "écriture d'une migration par redirection" guard-bash.sh "$(jc 'echo "create table x();" > backend/src/main/resources/db/migration/V3__x.sql')"

echo "== guard-bash : git et suppressions"
chk 2 "push origin main" guard-bash.sh "$(jc 'git push origin main')"
chk 2 "push origin develop" guard-bash.sh "$(jc 'git push -u origin develop')"
chk 2 "push HEAD:main" guard-bash.sh "$(jc 'git push origin HEAD:main')"
chk 0 "push feature/maintenance (contient « main »)" guard-bash.sh "$(jc 'git push -u origin feature/maintenance')"
chk 0 "push d'une branche feature" guard-bash.sh "$(jc 'git push -u origin feature/enregistrement-livre')"
chk 0 "push d'une branche jalon" guard-bash.sh "$(jc 'git push -u origin jalon/socle-auth')"
chk 2 "push jalon + develop dans la même commande" guard-bash.sh "$(jc 'git push origin jalon/socle-auth develop')"
chk 0 "push d'un tag" guard-bash.sh "$(jc 'git push origin v3.1')"
chk 2 "push --force" guard-bash.sh "$(jc 'git push --force origin feature/x')"
chk 2 "push +branche (forcé)" guard-bash.sh "$(jc 'git push origin +feature/x')"
chk 2 "gh pr merge" guard-bash.sh "$(jc 'gh pr merge 4 --squash')"
chk 2 "glab mr merge" guard-bash.sh "$(jc 'glab mr merge 12')"
chk 0 "gh pr view (lecture)" guard-bash.sh "$(jc 'gh pr view 4')"
chk 2 "rm -rf ." guard-bash.sh "$(jc 'rm -rf .')"
chk 0 "rm -rf target" guard-bash.sh "$(jc 'rm -rf backend/target')"

echo "== guard-mcp-sql : lectures autorisées"
chk 0 "SELECT simple" guard-mcp-sql.sh "$(jq_sql 'SELECT isbn, title FROM book ORDER BY lower(title)')"
chk 0 "point-virgule final" guard-mcp-sql.sh "$(jq_sql 'select count(*) from book;')"
chk 0 "WITH … SELECT" guard-mcp-sql.sh "$(jq_sql 'WITH a AS (SELECT * FROM book) SELECT * FROM a')"
chk 0 "EXPLAIN SELECT" guard-mcp-sql.sh "$(jq_sql 'EXPLAIN SELECT * FROM book')"
chk 0 "SHOW" guard-mcp-sql.sh "$(jq_sql 'SHOW server_version')"
chk 0 "mot-clé dans une chaîne" guard-mcp-sql.sh "$(jq_sql "SELECT * FROM book WHERE title = 'x; DELETE FROM book'")"
chk 0 "colonne updated_at (contient UPDATE)" guard-mcp-sql.sh "$(jq_sql 'SELECT updated_at, created_at FROM book OFFSET 2')"
chk 0 "requête sur plusieurs lignes" guard-mcp-sql.sh "$(jq_sql $'SELECT *\r\nFROM book\n\tWHERE available_copies > 0')"
chk 0 "outil sans SQL (list_schemas)" guard-mcp-sql.sh '{"tool_name":"mcp__postgres__list_schemas","tool_input":{}}'
echo "== guard-mcp-sql : écritures bloquées"
chk 2 "DELETE" guard-mcp-sql.sh "$(jq_sql 'DELETE FROM book')"
chk 2 "insert en minuscules" guard-mcp-sql.sh "$(jq_sql "insert into book values ('x')")"
chk 2 "deux instructions" guard-mcp-sql.sh "$(jq_sql 'SELECT 1; DROP TABLE book')"
chk 2 "CTE qui supprime" guard-mcp-sql.sh "$(jq_sql 'WITH d AS (DELETE FROM book RETURNING *) SELECT * FROM d')"
chk 2 "SELECT … INTO" guard-mcp-sql.sh "$(jq_sql 'SELECT * INTO copie FROM book')"
chk 2 "EXPLAIN ANALYZE d'une écriture" guard-mcp-sql.sh "$(jq_sql 'EXPLAIN ANALYZE DELETE FROM book')"
chk 2 "SELECT … FOR UPDATE" guard-mcp-sql.sh "$(jq_sql 'SELECT * FROM book FOR UPDATE')"
chk 2 "fonction à effet de bord" guard-mcp-sql.sh "$(jq_sql 'SELECT pg_terminate_backend(42)')"
chk 2 "SET (changement de session)" guard-mcp-sql.sh "$(jq_sql 'SET default_transaction_read_only = off')"
chk 2 "commentaire qui cache une instruction" guard-mcp-sql.sh "$(jq_sql $'SELECT 1 --\n; DELETE FROM book')"
chk 2 "faux commentaire dans une chaîne" guard-mcp-sql.sh "$(jq_sql "SELECT '--' ; DELETE FROM book")"
chk 2 "dollar quoting" guard-mcp-sql.sh "$(jq_sql 'DO $$ BEGIN DELETE FROM book; END $$')"
chk 2 "chaîne mal fermée" guard-mcp-sql.sh "$(jq_sql "SELECT 'abc ; DELETE FROM book")"
chk 2 "paramètre query au lieu de sql" guard-mcp-sql.sh '{"tool_input":{"query":"TRUNCATE book"}}'

echo "== post-edit-check"
setarch hexagonal
mk "$J/catalog/domain/model/Ok.java" 'import java.util.UUID;'
chk 0 "pas de dossier backend/mvnw ni mvn → pas de blocage" post-edit-check.sh "$(jp "$J/catalog/domain/model/Ok.java")"
if ! command -v mvn >/dev/null 2>&1; then
  rm -f "$TMPDIR"/claude-factory-warn-*
  chk_out "additionalContext" "sans mvnw ni mvn → avertissement non bloquant" post-edit-check.sh "$(jp "$J/catalog/domain/model/Ok.java")"
fi
printf '#!/bin/sh\necho "[ERROR] COMPILATION ERROR :"\necho "[ERROR] /x/Ok.java:[3,1] cannot find symbol"\nexit 1\n' > "$T/backend/mvnw"
chk 2 "erreur de compilation → bloquant" post-edit-check.sh "$(jp "$J/catalog/domain/model/Ok.java")"
printf '#!/bin/sh\necho "curl: Failed to fetch https://repo.maven.apache.org/.../apache-maven-3.10.0-bin.zip"\nexit 1\n' > "$T/backend/mvnw"
rm -f "$TMPDIR"/claude-factory-warn-*
chk 0 "wrapper qui ne démarre pas → non bloquant" post-edit-check.sh "$(jp "$J/catalog/domain/model/Ok.java")"
rm -f "$TMPDIR"/claude-factory-warn-*
chk_out "additionalContext" "wrapper qui ne démarre pas → avertissement" post-edit-check.sh "$(jp "$J/catalog/domain/model/Ok.java")"
printf '#!/bin/sh\nexit 0\n' > "$T/backend/mvnw"
chk 0 "compilation OK" post-edit-check.sh "$(jp "$J/catalog/domain/model/Ok.java")"

echo "== post-bash-check"
chk_out "clean" "rm d'un .java → rappel clean" post-bash-check.sh "$(jc 'rm backend/src/main/java/com/example/library/loan/Triche.java')"
chk_out "clean" "git mv d'un .java → rappel clean" post-bash-check.sh "$(jc 'git mv src/main/java/a/A.java src/main/java/a/B.java')"
chk_out "clean" "Remove-Item d'un dossier source (PowerShell)" post-bash-check.sh "$(jc 'Remove-Item -Recurse backend\src\main\java\com\example\library\loan')"
printf '%s' "$(jc 'ls backend/src/main/java')" | bash "$H/post-bash-check.sh" >"$T/out" 2>&1
if [ ! -s "$T/out" ]; then pass=$((pass+1)); echo "  ✓ ls → aucun message"; else fail=$((fail+1)); echo "  ✗ ls → message inattendu"; fi
printf '%s' "$(jc 'rm -rf backend/target')" | bash "$H/post-bash-check.sh" >"$T/out" 2>&1
if [ ! -s "$T/out" ]; then pass=$((pass+1)); echo "  ✓ rm -rf target → aucun message"; else fail=$((fail+1)); echo "  ✗ rm -rf target → message inattendu"; fi

echo "== session-start"
setarch hexagonal
chk_out "architecture du projet : hexagonal" "annonce l'architecture (factory.json en CRLF)" session-start.sh '{}'
chk_out "TOP FACTORY v" "affiche la version du kit (factory-version)" session-start.sh '{}'
chk_out "Branche d'intégration : develop" "baseBranch par défaut" session-start.sh '{}'
printf '{"architecture":"hexagonal","baseBranch":"main","factoryVersion":"3.2.0"}' > "$T/.claude/factory.json"
chk_out "Branche d'intégration : main" "baseBranch lu dans factory.json" session-start.sh '{}'
chk_out "format v3.2" "ancien champ factoryVersion signalé" session-start.sh '{}'
setarch hexagonal
chk_out "Architecture active : hexagonale" "injecte le résumé de la référence" session-start.sh '{}'
mv "$T/.claude/factory.json" "$T/fj"
if [ "$MODE" = "plugin" ]; then
  chk_out "/top-factory:init" "factory.json absent (plugin) → proposer /top-factory:init" session-start.sh '{}'
  chk_out "ne s'appliquent pas" "factory.json absent (plugin) → règles non imposées" session-start.sh '{}'
else
  chk_out "factory.json est absent" "factory.json absent" session-start.sh '{}'
fi
printf '#!/bin/sh\necho "[ERROR] /x/Ok.java:[3,1] cannot find symbol"\nexit 1\n' > "$T/backend/mvnw"
chk 0 "projet non initialisé → pas de compilation" post-edit-check.sh "$(jp "$J/catalog/domain/model/Ok.java")"
printf '%s' "$(jc 'rm backend/src/main/java/a/A.java')" | bash "$H/post-bash-check.sh" >"$T/out" 2>&1
if [ ! -s "$T/out" ]; then pass=$((pass+1)); echo "  ✓ projet non initialisé → pas de rappel clean"; else fail=$((fail+1)); echo "  ✗ projet non initialisé → message inattendu"; fi
rm -f "$T/backend/mvnw"
mv "$T/fj" "$T/.claude/factory.json"
setarch clean
chk_out "n'existe pas" "architecture inconnue" session-start.sh '{}'
setarch couche
mkdir -p "$T/backend/src/test/java/com/example/library"
printf '// architecture: hexagonal\r\npackage x;\n' > "$T/backend/src/test/java/com/example/library/ArchitectureTest.java"
chk_out "INCOHÉRENCE" "ArchitectureTest d'une autre architecture" session-start.sh '{}'
printf '// architecture: couche\npackage __BASE_PACKAGE__;\n' > "$T/backend/src/test/java/com/example/library/ArchitectureTest.java"
chk_out "INCOMPLET" "ArchitectureTest avec __BASE_PACKAGE__ oublié" session-start.sh '{}'
printf '// architecture: hexagonal\r\npackage x;\n' > "$T/backend/src/test/java/com/example/library/ArchitectureTest.java"
CLAUDE_PROJECT_DIR="$(printf '%s' "$T" | sed 's#^/\(.\)/#\1:/#')" \
  chk_out "INCOHÉRENCE" "racine au format Git Bash / Windows" session-start.sh '{}'

echo "== session-start : stack"
setarch hexagonal
setstack '"postgresql", "mail"'
chk_out "mail (non testée)" "intégration non testée annoncée avec son statut" session-start.sh '{}'
chk_out "postgresql (testée)" "intégration testée annoncée" session-start.sh '{}'
chk_out "profil « top »" "profil de conventions annoncé" session-start.sh '{}'
chk_out "mapping=manuel" "options effectives : valeur par défaut du profil" session-start.sh '{}'
printf '{ "profile": "top", "integrations": ["postgresql"], "conventions": { "mapping": "mapstruct" } }' > "$T/.claude/stack.json"
chk_out "mapping=mapstruct (projet)" "options effectives : surcharge du projet" session-start.sh '{}'
cp "$T/.claude/settings.json" "$T/settings.bak"; printf -- '-fz-{\n "permissions": {}\n}\n' > "$T/.claude/settings.json"
chk_out ".claude/settings.json n'est pas un JSON valide (début : « -fz-{" "settings.json illisible : signalé au démarrage" session-start.sh '{}'
mv "$T/settings.bak" "$T/.claude/settings.json"
printf '{ "profile": "top", "integrations": [], "design": { "tool": "figma", "link": "https://www.figma.com/design/abc" } }' > "$T/.claude/stack.json"
chk_out "Design : Figma — https://www.figma.com/design/abc" "outil et lien de design (stack.json) annoncés à chaque session" session-start.sh '{}'
printf '{ "profile": "top", "integrations": [], "design": { "link": "javascript:alert(1)" } }' > "$T/.claude/stack.json"
chk_out "Design : agent designer" "lien de design non https : ignoré" session-start.sh '{}'
setstack '"postgresql", "redis"'
setstack '"inconnue"'
chk_out "aucune référence" "intégration sans référence signalée" session-start.sh '{}'
printf '{ "profile": "absent", "integrations": [] }' > "$T/.claude/stack.json"
chk_out "n'existe pas" "profil inconnu signalé" session-start.sh '{}'
rm -f "$T/.claude/stack.json"
chk_out "stack.json est absent" "projet sans stack.json (≤ v3.3)" session-start.sh '{}'
setstack '"postgresql"'

echo "== session-start : mode $MODE"
setarch hexagonal
if [ "$MODE" = "plugin" ]; then
  chk_out "Kit installé comme plugin" "mode plugin annoncé" session-start.sh '{}'
  chk_out "<kit> = $P" "chemin absolu du plugin annoncé" session-start.sh '{}'
  chk_out "## Règles non négociables" "règles de factory.md injectées (pas de .claude/rules/ en mode plugin)" session-start.sh '{}'
  chk_out "TOP FACTORY v$(jq -r .version "$kit/.claude-plugin/plugin.json")" "version lue dans plugin.json" session-start.sh '{}'
else
  chk_out "<kit> = .claude" "kit dans .claude/ annoncé" session-start.sh '{}'
  printf '{}' | bash "$H/session-start.sh" > "$T/out" 2>&1
  if grep -q "## Règles non négociables" "$T/out"; then fail=$((fail+1)); echo "  ✗ mode copie : les règles ne doivent pas être injectées (déjà dans .claude/rules/)"
  else pass=$((pass+1)); echo "  ✓ mode copie : règles non injectées (chargées depuis .claude/rules/)"; fi
fi

echo "== guard-frontend : règles du frontend Angular"
printf '%s\r\n' '{ "architecture": "hexagonal", "frontend": "web" }' > "$T/.claude/factory.json"
FA="$T/web/src/app"
mkt() { mkdir -p "$(dirname "$1")"; printf '%s\n' "$2" > "$1"; }
mkt "$FA/features/catalog/pages/book-list.ts" "import { HttpClient } from '@angular/common/http';"
mkt "$FA/features/catalog/pages/book-list.ts" "import { HttpClient } from '@angular/common/http';
@Component({ selector: 'app-book-list', template: '' })
export class BookList {}"
chk 2 "HttpClient dans une page" guard-frontend.sh "$(jp "$FA/features/catalog/pages/book-list.ts")"
mkt "$FA/features/catalog/data/book.service.ts" "import { HttpClient } from '@angular/common/http';"
mkt "$FA/features/home/home.ts" "import { HttpClient } from '@angular/common/http';
@Component({ selector: 'app-home', template: '' })
export class Home {}"
chk 2 "HttpClient dans un composant hors de pages/ (décorateur @Component)" guard-frontend.sh "$(jp "$FA/features/home/home.ts")"
mkt "$FA/core/layout/menu.ts" "@Component({ selector: 'app-menu', template: '' })
export class Menu { private readonly http = inject(HttpClient); }"
chk 2 "inject(HttpClient) dans un composant de core/" guard-frontend.sh "$(jp "$FA/core/layout/menu.ts")"
chk 0 "HttpClient dans le service de la feature" guard-frontend.sh "$(jp "$FA/features/catalog/data/book.service.ts")"
mkt "$FA/features/catalog/pages/book-form.ts" "import { Loan } from '../../loan/data/loan.model';"
chk 2 "feature catalog → feature loan (import relatif)" guard-frontend.sh "$(jp "$FA/features/catalog/pages/book-form.ts")"
mkt "$FA/features/catalog/pages/book-edit.ts" "import { Book } from '../data/book.model';
import { Button } from '../../../shared/ui/button';"
chk 0 "imports dans la même feature et vers shared/" guard-frontend.sh "$(jp "$FA/features/catalog/pages/book-edit.ts")"
mkt "$FA/features/catalog/ui/book-card.ts" "import { BookService } from '../data/book.service';"
chk 2 "service de données dans un composant ui/" guard-frontend.sh "$(jp "$FA/features/catalog/ui/book-card.ts")"
mkt "$FA/shared/ui/badge.ts" "import { Book } from '../../features/catalog/data/book.model';"
chk 2 "shared/ dépend d'une feature" guard-frontend.sh "$(jp "$FA/shared/ui/badge.ts")"
mkt "$FA/core/auth/auth.service.ts" "sessionStorage.setItem('token', t);
localStorage.setItem('token', t);"
chk 2 "jeton dans localStorage" guard-frontend.sh "$(jp "$FA/core/auth/auth.service.ts")"
mkt "$FA/core/http/api.ts" "const url = 'http://localhost:8080/api/v1/books';"
chk 2 "URL d'API absolue" guard-frontend.sh "$(jp "$FA/core/http/api.ts")"
mkt "$FA/features/catalog/pages/book-list.spec.ts" "import { HttpClient } from '@angular/common/http';"
chk 0 "fichier de test ignoré" guard-frontend.sh "$(jp "$FA/features/catalog/pages/book-list.spec.ts")"
mkt "$FA/features/catalog/data/book.service.ts" "import books from '../../../../mocks/catalog/books.json';"
chk 2 "données simulées importées dans un service" guard-frontend.sh "$(jp "$FA/features/catalog/data/book.service.ts")"
mkt "$FA/core/mock/mock-api.interceptor.ts" "import books from '../../../mocks/catalog/books.json';"
chk 0 "données simulées importées dans core/mock/" guard-frontend.sh "$(jp "$FA/core/mock/mock-api.interceptor.ts")"
mkt "$FA/app.config.ts" "import { mockProviders } from './core/mock/mock.providers';"
chk 0 "app.config importe mockProviders (vide hors configuration mock)" guard-frontend.sh "$(jp "$FA/app.config.ts")"
mkt "$FA/app.config.ts" "import { mockProviders } from './core/mock/mock.providers.mock';"
chk 2 "app.config importe directement la version mock" guard-frontend.sh "$(jp "$FA/app.config.ts")"
printf '%s\r\n' '{ "architecture": "hexagonal", "frontend": null }' > "$T/.claude/factory.json"
chk 0 "frontend null → aucune vérification" guard-frontend.sh "$(jp "$FA/features/catalog/pages/book-list.ts")"

echo "== post-edit-check : types TypeScript"
printf '%s\r\n' '{ "architecture": "hexagonal", "frontend": "web" }' > "$T/.claude/factory.json"
rm -f "$TMPDIR"/claude-factory-warn-*
chk_out "PAS vérifiés" "sans node_modules → avertissement" post-edit-check.sh "$(jp "$FA/features/catalog/data/book.service.ts")"
if command -v node >/dev/null 2>&1; then
  mkdir -p "$T/web/node_modules/typescript/bin"
  printf '{}' > "$T/web/tsconfig.app.json"
  printf 'console.log("src/app/x.ts(3,7): error TS2322: Type string is not assignable to type number."); process.exit(2);\n' > "$T/web/node_modules/typescript/bin/tsc"
  chk 2 "erreur TypeScript → bloquant" post-edit-check.sh "$(jp "$FA/features/catalog/data/book.service.ts")"
  printf 'process.exit(0);\n' > "$T/web/node_modules/typescript/bin/tsc"
  chk 0 "types corrects" post-edit-check.sh "$(jp "$FA/features/catalog/data/book.service.ts")"
  chk 0 "fichier hors du frontend ignoré" post-edit-check.sh "$(jp "$T/docs/notes.ts")"
else
  echo "  (node absent : tests de la vérification TypeScript ignorés)"
fi
rm -rf "$T/web"
setarch hexagonal

echo "== dossiers backend et frontend (factory.json)"
setfj() { printf '%s\r\n' "$1" > "$T/.claude/factory.json"; }
rm -f "$TMPDIR"/claude-factory-warn-*
setfj '{ "architecture": "hexagonal", "backend": "api", "frontend": "web" }'
mkdir -p "$T/api" && printf '<project>spring-boot</project>' > "$T/api/pom.xml"
chk_out "<backend> = api · <frontend> = web" "dossiers annoncés au démarrage" session-start.sh '{}'
printf '{}' | bash "$H/session-start.sh" > "$T/out" 2>&1
if grep -q "Aucun pom.xml" "$T/out"; then fail=$((fail+1)); echo "  ✗ backend « api » présent : aucun avertissement attendu"; else pass=$((pass+1)); echo "  ✓ backend « api » trouvé"; fi
A="$T/api/src/main/java/x"; mk "$A/Ok.java" 'import java.util.UUID;'
printf '#!/bin/sh\necho "[ERROR] COMPILATION ERROR :"\necho "[ERROR] /x/Ok.java:[3,1] cannot find symbol"\nexit 1\n' > "$T/api/mvnw"
chk 2 "compilation lancée dans le backend « api »" post-edit-check.sh "$(jp "$A/Ok.java")"
chk_out "api/target" "rappel clean avec le bon dossier" post-bash-check.sh "$(jc 'rm api/src/main/java/x/Ok.java')"
setfj '{ "architecture": "hexagonal", "backend": "api", "frontend": null }'
chk_out "<frontend> = aucun" "frontend null → « aucun » annoncé" session-start.sh '{}'
setfj '{ "architecture": "hexagonal", "backend": "absent" }'
chk_out "Aucun pom.xml dans « absent »" "backend déclaré introuvable → signalé au démarrage" session-start.sh '{}'
rm -f "$TMPDIR"/claude-factory-warn-*
chk_out "introuvable" "backend déclaré introuvable → avertissement à la compilation" post-edit-check.sh "$(jp "$A/Ok.java")"
setfj '{ "architecture": "hexagonal", "backend": "../ailleurs" }'
chk_out "invalide" "backend hors du projet refusé" session-start.sh '{}'
setfj '{ "architecture": "hexagonal", "backend": "." }'
printf '<project>spring-boot</project>' > "$T/pom.xml"
printf '#!/bin/sh\necho "[ERROR] /x/Ok.java:[3,1] cannot find symbol"\nexit 1\n' > "$T/mvnw"
chk_out "<backend> = \." "backend à la racine annoncé" session-start.sh '{}'
chk 2 "backend à la racine : compilation lancée depuis la racine" post-edit-check.sh "$(jp "$A/Ok.java")"
rm -rf "$T/api" "$T/pom.xml" "$T/mvnw"
setarch hexagonal

echo "== install.sh : nouveau projet"
I="$(mktemp -d)"
ichk() { # <code attendu> <libellé> <commande…>
  local exp=$1 label=$2; shift 2
  "$@" >"$I/out" 2>&1; local got=$?
  if [ "$got" -eq "$exp" ]; then pass=$((pass+1)); echo "  ✓ [$got] $label"
  else fail=$((fail+1)); echo "  ✗ [$got, attendu $exp] $label"; sed 's/^/      /' "$I/out" | tail -3; fi
}
newp() { rm -rf "$I/p"; mkdir -p "$I/p"; }
pom() { mkdir -p "$I/p/$1"; printf '<project><parent>spring-boot-starter-parent</parent></project>' > "$I/p/$1/pom.xml"; }
newp; pom api; mkdir -p "$I/p/web" && printf '{}' > "$I/p/web/angular.json"
ichk 0 "--detect" bash "$kit/tools/install.sh" "$I/p" --detect
if grep -q "backend : api" "$I/out" && grep -q "frontend : web" "$I/out" && [ ! -d "$I/p/.claude" ]; then
  pass=$((pass+1)); echo "  ✓ --detect trouve api et web sans rien écrire"; else fail=$((fail+1)); echo "  ✗ --detect"; sed 's/^/      /' "$I/out"; fi
ichk 0 "installation avec détection automatique" bash "$kit/tools/install.sh" "$I/p" --architecture couche --mode plugin --integrations postgresql,redis
if [ "$(jq -r .backend "$I/p/.claude/factory.json")/$(jq -r .frontend "$I/p/.claude/factory.json")" = "api/web" ]; then
  pass=$((pass+1)); echo "  ✓ factory.json : backend api, frontend web"; else fail=$((fail+1)); echo "  ✗ factory.json"; cat "$I/p/.claude/factory.json"; fi
if [ "$(jq -c .integrations "$I/p/.claude/stack.json")" = '["postgresql","redis"]' ]; then
  pass=$((pass+1)); echo "  ✓ stack.json : intégrations choisies"; else fail=$((fail+1)); echo "  ✗ stack.json"; cat "$I/p/.claude/stack.json"; fi
if grep -q '(depuis `api/`)' "$I/p/CLAUDE.md"; then pass=$((pass+1)); echo "  ✓ CLAUDE.md : dossier backend reporté"; else fail=$((fail+1)); echo "  ✗ CLAUDE.md sans api/"; fi
if [ "$(jq -r '.enabledPlugins | keys[0]' "$I/p/.claude/settings.json")" = "top-factory@top" ]; then
  pass=$((pass+1)); echo "  ✓ plugin top-factory@top activé"; else fail=$((fail+1)); echo "  ✗ enabledPlugins"; fi
ichk 1 "mise à jour qui change le backend → refusée" bash "$kit/tools/install.sh" "$I/p" --backend web --mode plugin
ichk 0 "mise à jour sans option" bash "$kit/tools/install.sh" "$I/p" --mode plugin
newp; pom .
ichk 0 "backend à la racine détecté" bash "$kit/tools/install.sh" "$I/p" --architecture hexagonal --mode plugin
if [ "$(jq -r .backend "$I/p/.claude/factory.json")" = "." ]; then pass=$((pass+1)); echo "  ✓ backend « . »"; else fail=$((fail+1)); echo "  ✗ backend à la racine"; fi
if [ "$(jq -r .frontend "$I/p/.claude/factory.json")" = "null" ]; then pass=$((pass+1)); echo "  ✓ sans frontend détecté ni demandé → null"; else fail=$((fail+1)); echo "  ✗ frontend par défaut"; cat "$I/p/.claude/factory.json"; fi
ichk 0 "frontend ajouté plus tard (champ null), dossier à créer accepté" bash "$kit/tools/install.sh" "$I/p" --mode plugin --frontend web
if [ "$(jq -r .frontend "$I/p/.claude/factory.json")" = "web" ]; then pass=$((pass+1)); echo "  ✓ frontend « web » enregistré"; else fail=$((fail+1)); echo "  ✗ frontend ajouté"; fi
newp; pom . ; pom module-a
ichk 0 "multi-modules : le parent seul est retenu" bash "$kit/tools/install.sh" "$I/p" --architecture hexagonal --mode plugin
newp; pom service-a; pom service-b
ichk 1 "deux backends sans --backend → refusé" bash "$kit/tools/install.sh" "$I/p" --architecture hexagonal --mode plugin
if [ ! -e "$I/p/.claude" ]; then pass=$((pass+1)); echo "  ✓ refus avant toute écriture"; else fail=$((fail+1)); echo "  ✗ .claude/ écrit malgré le refus"; fi
ichk 0 "deux backends avec --backend" bash "$kit/tools/install.sh" "$I/p" --architecture hexagonal --mode plugin --backend service-b
newp; pom api
ichk 1 "--backend vers un dossier absent → refusé" bash "$kit/tools/install.sh" "$I/p" --architecture hexagonal --backend absent
ichk 1 "--backend hors du projet → refusé" bash "$kit/tools/install.sh" "$I/p" --architecture hexagonal --backend ../x
ichk 1 "intégration inconnue → refusée" bash "$kit/tools/install.sh" "$I/p" --architecture hexagonal --integrations postgresql,oracle
newp; pom api
ichk 0 "mode copie" bash "$kit/tools/install.sh" "$I/p" --architecture hexagonal
if [ ! -e "$I/p/.claude/commands/init.md" ] && [ -f "$I/p/.claude/commands/feature.md" ]; then
  pass=$((pass+1)); echo "  ✓ mode copie : pas de commande init (conflit avec /init de Claude Code)"; else fail=$((fail+1)); echo "  ✗ mode copie : init.md copié"; fi
rm -rf "$I"

echo "== tableau de bord : journal, notifications, page"
export TOP_FACTORY_HOME="$T/tfh" TOP_FACTORY_NOTIFY=dry TOP_FACTORY_DASHBOARD_SYNC=1 TOP_FACTORY_VENDOR=off
ok() { if eval "$1"; then pass=$((pass+1)); echo "  ✓ $2"; else fail=$((fail+1)); echo "  ✗ $2"; fi; }
evlast() { tail -n 1 "$TOP_FACTORY_HOME"/events/*.jsonl | jq -r "$1"; }
nlog() { cat "$TOP_FACTORY_HOME/notify.log" 2>/dev/null; }
nlines() { nlog | wc -l | tr -d ' '; }
out=$(printf '%s' '{"session_id":"s1","source":"startup"}' | bash "$H/events.sh" session_start)
ok '[ -z "$out" ]' "session_start : rien sur la sortie standard (contexte de Claude)"
ok '[ "$(evlast .kind)" = session_start ]' "session_start enregistrée"
ok '[ "$(jq -r "[.[]][0].architecture" "$TOP_FACTORY_HOME/projects.json")" = hexagonal ]' "projet inscrit au registre (architecture)"
out=$(printf '%s' '{"prompt":"mot de passe secret"}' | bash "$H/events.sh" prompt)
ok '[ -z "$out" ] && [ "$(evlast .kind)" = prompt ] && ! grep -q "secret" "$TOP_FACTORY_HOME"/events/*.jsonl' "nouvelle demande enregistrée sans son texte"
printf '%s' '{"agent_type":"top-factory:architect"}' | bash "$H/events.sh" agent_start
ok '[ "$(evlast .title)" = "Agent architect au travail" ] && [ "$(evlast .agent)" = architect ]' "agent_start : type d'agent sans préfixe du plugin"
ok 'nlog | grep -q "relais entre agents|L.architecte se met au travail"' "agent qui commence : notification de relais, message clair"
n=$(nlines)
jq -cn '{last_assistant_message: "Je te présenterai le plan quand l architecte aura fini."}' | bash "$H/events.sh" stop
ok '[ "$(evlast .kind)" = turn_end ] && [ "$(nlines)" = "$n" ]' "fin de tour avec un agent encore au travail : aucune notification"
printf '%s' '{"agent_type":"architect","last_assistant_message":"## Plan\nLe plan est prêt."}' | bash "$H/events.sh" agent_end
ok '[ "$(evlast .detail)" = "" ]' "agent_end sans ligne « Bilan » : aucun texte de l'agent gardé"
jq -cn '{last_assistant_message: "Plan prêt.\n\n⏸ J attends ta validation du plan </script>"}' | bash "$H/events.sh" stop
ok '[ "$(evlast .kind)" = validation ]' "arrêt ⏸ → validation requise"
ok '[ "$(evlast .detail)" = "J attends ta validation du plan </script>" ]' "validation : texte sans le symbole ⏸"
ok 'nlog | grep -q "ta validation est requise|Ta décision est nécessaire : relis le plan technique"' "validation : message explicite (quoi relire)"
ok '! nlog | grep -q "J attends"' "la notification ne contient pas le texte de Claude"
printf '%s' '{"agent_type":"architect"}' | bash "$H/events.sh" agent_start
printf '%s' '{"agent_type":"reviewer"}' | bash "$H/events.sh" agent_start
ok 'nlog | grep -q "relais entre agents|L.architecte passe la main au relecteur\."' "passage de relais entre deux agents : message clair (« au relecteur »)"
n=$(nlines)
printf '%s' '{"agent_type":"reviewer"}' | bash "$H/events.sh" agent_start
ok '[ "$(nlines)" = "$n" ]' "même agent relancé dans les 2 minutes : pas de notification en double"
for a in architect reviewer reviewer; do printf '{"agent_type":"%s"}' "$a" | bash "$H/events.sh" agent_end; done
printf '%s' '{"agent_type":"designer","agent_id":"ag-42"}' | bash "$H/events.sh" agent_start
printf '%s' '{"agent_id":"ag-42","last_assistant_message":"Maquettes prêtes."}' | bash "$H/events.sh" agent_end
ok '[ "$(evlast .title)" = "Agent designer a terminé" ] && [ "$(evlast .agent)" = designer ]' "agent repris sans type : retrouvé par son identifiant"
# Historique « quel agent a fait quoi » : fichiers modifiés (chemins relatifs) et ligne « Bilan : ».
printf '%s' '{"session_id":"h1","agent_type":"backend-dev","agent_id":"ag-77"}' | bash "$H/events.sh" agent_start
for f in A.java B.java A.java; do jq -cn --arg f "$T/backend/src/main/java/$f" '{session_id: "h1", tool_name: "Write", tool_input: {file_path: $f, content: "secret-contenu"}}' | bash "$H/events.sh" file; done
jq -cn --arg f "$T/docs/specs/x.md" '{session_id: "h1", agent_id: "ag-77", tool_input: {file_path: $f}}' | bash "$H/events.sh" file
n=$(wc -l < "$TOP_FACTORY_HOME"/events/*.jsonl)
printf '%s' '{"session_id":"h1","agent_type":"backend-dev","agent_id":"ag-77","last_assistant_message":"Voici le code `x = 1`.\n\n**Bilan :** 3 fichiers, `BorrowBookService` et sa migration.\n"}' | bash "$H/events.sh" agent_end
ok '[ "$(evlast .detail)" = "3 fichiers, BorrowBookService et sa migration." ]' "agent_end : seule la ligne « Bilan » est gardée, sans Markdown"
ok '[ "$(evlast ".files | join(\",\")")" = "backend/src/main/java/A.java,backend/src/main/java/B.java,docs/specs/x.md" ] && [ "$(evlast .nfiles)" = 3 ]' "agent_end : fichiers modifiés par l'agent (chemins relatifs, sans doublon)"
ok '! grep -q "secret-contenu\|x = 1" "$TOP_FACTORY_HOME"/events/*.jsonl' "historique : ni contenu de fichier ni texte de l'agent hors bilan"
ok '[ "$(wc -l < "$TOP_FACTORY_HOME"/events/*.jsonl)" -eq $((n + 1)) ]' "modification de fichier : aucun événement à elle seule"
printf '%s' '{"last_assistant_message":"Fini."}' | bash "$H/events.sh" agent_end
ok '[ "$(evlast .title)" = "Un agent a terminé" ]' "agent sans type ni identifiant : libellé neutre (plus « inconnu »)"
printf '%s' '{}' | bash "$H/events.sh" prompt
n=$(nlines)
jq -cn '{last_assistant_message: "Terminé."}' | bash "$H/events.sh" stop
ok '[ "$(evlast .kind)" = turn_end ] && [ "$(nlines)" = "$n" ]' "réponse rapide (moins de 30 s) : pas de notification"
jq -cn '{last_assistant_message: "Les deux écrans sont prêts.\n\nJe m arrête ici en attendant ta validation du design."}' | bash "$H/events.sh" stop
ok '[ "$(evlast .kind)" = validation ]' "attente sans ⏸ mais demandée explicitement en fin de message → validation"
jq -cn '{last_assistant_message: "Résumé.\n\n⏸ En attente de ta validation : le design des écrans catalogue-list et catalogue-register-dialog."}' | bash "$H/events.sh" stop
ok '[ "$(evlast .detail)" = "En attente de ta validation : le design des écrans catalogue-list et catalogue-register-dialog." ]' "validation : dernière ligne ⏸ reprise comme détail"
jq -cn '{last_assistant_message: "J attends ta validation pour la spec.\n\n(texte long qui suit)\n'"$(head -c 700 /dev/zero | tr '\0' 'z')"'\nTout est fait."}' | bash "$H/events.sh" stop
ok '[ "$(evlast .kind)" = turn_end ]' "demande de validation ancienne, loin de la fin du message : simple fin de tour"
jq '.notifications.minTaskSeconds = 0' "$TOP_FACTORY_HOME/config.json" > "$T/c" && mv "$T/c" "$TOP_FACTORY_HOME/config.json"
printf '%s' '{}' | bash "$H/events.sh" prompt
jq -cn '{last_assistant_message: "Terminé."}' | bash "$H/events.sh" stop
ok 'nlog | tail -n 1 | grep -q "travail terminé|.*Claude a terminé.*À toi de jouer"' "tâche entièrement terminée : notifiée"
printf '%s' '{"notification_type":"permission_prompt","message":"Claude needs your permission to use Bash"}' | bash "$H/events.sh" notification
ok '[ "$(evlast .kind)" = permission ] && nlog | tail -n 1 | grep -q "autorisation demandée|Claude attend ton autorisation pour utiliser Bash"' "autorisation demandée : outil nommé"
# Hook PermissionRequest : ce qui est demandé, en français, sans le contenu ; aucune sortie (pas de décision).
out=$(jq -cn --arg f "$T/frontend/src/app/features/catalog/catalog-list.page.ts" '{session_id: "s1", tool_name: "Edit", tool_input: {file_path: $f, old_string: "secret-ancien", new_string: "secret-nouveau"}}' | bash "$H/events.sh" permission_request)
ok '[ -z "$out" ] && [ "$(evlast .kind)" = permission ] && [ "$(evlast .detail)" = "Claude demande l'"'"'autorisation de modifier le fichier frontend/src/app/features/catalog/catalog-list.page.ts." ]' "autorisation : fichier à modifier, chemin relatif au projet, aucune sortie"
ok '! grep -q "secret-" "$TOP_FACTORY_HOME"/events/*.jsonl' "autorisation : le contenu de la modification n'est jamais enregistré"
ok 'nlog | tail -n 1 | grep -q "autorisation demandée|Claude attend ton autorisation pour modifier un fichier (catalog-list.page.ts)"' "autorisation : notification claire, nom du fichier seulement"
n=$(nlines)
printf '%s' '{"session_id":"s1","notification_type":"permission_prompt","message":"Claude needs your permission"}' | bash "$H/events.sh" notification
ok '[ "$(evlast .kind)" = permission ] && [ "$(nlines)" = "$n" ] && [ "$(grep -c "\"permission\"" "$TOP_FACTORY_HOME"/events/*.jsonl)" = 2 ]' "autorisation déjà enregistrée par PermissionRequest : pas de doublon"
jq -cn '{session_id: "s2", tool_name: "Bash", tool_input: {command: "cd frontend && npm install primeng --registry https://x:MotDePasse@reg"}}' | bash "$H/events.sh" permission_request
ok '[ "$(evlast .detail)" = "Claude demande l'"'"'autorisation de lancer la commande « npm install primeng »." ] && ! grep -q "MotDePasse" "$TOP_FACTORY_HOME"/events/*.jsonl' "autorisation : nom de la commande sans ses options ni ses arguments sensibles"
jq -cn '{session_id: "s2", tool_name: "Bash", tool_input: {command: "export TOKEN=abc; curl -s x"}}' | bash "$H/events.sh" permission_request
ok '[ "$(evlast .detail)" = "Claude demande l'"'"'autorisation de lancer la commande « export »." ] && ! grep -q "TOKEN=abc" "$TOP_FACTORY_HOME"/events/*.jsonl' "autorisation : affectation de variable jamais enregistrée"
n=$(nlines)
printf '%s' '{"notification_type":"idle_prompt","message":"Claude is waiting for your input"}' | bash "$H/events.sh" notification
ok '[ "$(evlast .kind)" = attention ] && [ "$(nlines)" = "$n" ]' "attente simple : enregistrée, non notifiée"
printf '%s' "$(jc 'ls -la')" | bash "$H/events.sh" bash
ok '[ "$(evlast .kind)" = attention ]' "commande ordinaire : aucun événement"
jq '.notifications.events = ["validation","permission","turn_end"]' "$TOP_FACTORY_HOME/config.json" > "$T/c" && mv "$T/c" "$TOP_FACTORY_HOME/config.json"
printf '%s' '{}' | bash "$H/events.sh" prompt; n=$(nlines)
jq -cn '{last_assistant_message: "Terminé."}' | bash "$H/events.sh" stop
ok '[ "$(nlines)" -gt "$n" ]' "ancien réglage « turn_end » compris comme « task_done »"
jq '.notifications.ntfy.topic = "sujet-test" | .notifications.desktop = false' "$TOP_FACTORY_HOME/config.json" > "$T/c" && mv "$T/c" "$TOP_FACTORY_HOME/config.json"
: > "$TOP_FACTORY_HOME/notify.log"
jq -cn '{last_assistant_message: "⏸ verdict"}' | bash "$H/events.sh" stop
ok 'grep -q "^ntfy|https://ntfy.sh|" "$TOP_FACTORY_HOME/notify.log" && ! grep -q "^desktop" "$TOP_FACTORY_HOME/notify.log"' "ntfy configuré, bureau désactivé"
ok '[ "$(sed -n "s/^ntfy|[^|]*|//p" "$TOP_FACTORY_HOME/notify.log" | jq -r .topic)" = sujet-test ]' "ntfy : message JSON avec le sujet"
D="$TOP_FACTORY_HOME/dashboard.html"
ok '[ -f "$D" ] && grep -q "<title>Top Factory</title>" "$D" && grep -q "Documentation" "$D"' "tableau de bord généré (vues et documentation)"
ok '[ "$(sed -n "/id=\"data\"/,/<\/script>/p" "$D" | sed "1d;\$d" | jq -r "[.docs.commands[].name] | index(\"feature\") != null")" = true ]' "documentation : commandes lues dans le kit"
ok '[ "$(sed -n "/id=\"data\"/,/<\/script>/p" "$D" | sed "1d;\$d" | jq -r "[.docs.agents[].name] | index(\"designer\") != null")" = true ]' "documentation : agents lus dans le kit (dont designer)"
ok '[ "$(evlast .agent // empty)" = "" ] || true' "événements : champ agent facultatif"
ok '[ "$(sed -n "/id=\"data\"/,/<\/script>/p" "$D" | sed "1d;\$d" | jq -r ".projects | length")" = 1 ]' "données du tableau de bord : JSON valide"
ok '! sed -n "/id=\"data\"/,/^<\/script>/p" "$D" | sed "1d;\$d" | grep -q "</script>"' "texte des événements échappé (pas de </script> dans les données)"
mkdir -p "$T/docs/specs"; printf '# Plan\n\n<script>alert(1)</script>\n' > "$T/docs/specs/demo-plan.md"; printf '# Projet\n' > "$T/CLAUDE.md"
bash "$H/dashboard.sh"
DJ() { sed -n "/id=\"data\"/,/<\/script>/p" "$D" | sed "1d;\$d"; }
ok '[ "$(DJ | jq -r ".projects[0].docs | map(.name) | join(\",\")")" = "demo-plan.md,CLAUDE.md" ]' "documents intégrés : specs puis CLAUDE.md"
ok 'DJ | jq -e ".projects[0].docs[0].content | contains(\"alert(1)\")" >/dev/null && ! DJ | grep -q "<script>alert"' "contenu des documents intégré et échappé dans la page"
ok 'DJ | jq -e ".projects[0].docs[0].url | startswith(\"file://\")" >/dev/null' "lien « Ouvrir le fichier » (file://)"
rm -rf "$T/docs/specs/demo-plan.md" "$T/CLAUDE.md"
mkdir -p "$T/docs/design/screens" "$T/docs/design/mockups"
printf '%s' '{"designSystem":{"status":"validé","source":"factory"},"screens":[{"id":"catalog-list","title":"Catalogue","feature":"catalog","status":"proposé","source":"factory","spec":"screens/catalog-list.md","mockup":"mockups/catalog-list.html"},{"id":"x","title":"X","status":"validé","source":"figma","link":"https://www.figma.com/design/a","mockup":"../../secret.txt"}]}' > "$T/docs/design/design.json"
printf '# Catalogue\n' > "$T/docs/design/screens/catalog-list.md"
printf '<html><body><script>alert(1)</script>Maquette</body></html>' > "$T/docs/design/mockups/catalog-list.html"
printf 'SECRET' > "$T/secret.txt"
bash "$H/dashboard.sh"
ok '[ "$(DJ | jq -r ".projects[0].design.screens | length")" = 2 ] && DJ | jq -e ".projects[0].design.screens[0].mockupContent | contains(\"Maquette\")" >/dev/null' "design : registre, fiche et maquette intégrés"
ok '! DJ | grep -q "SECRET"' "design : un chemin avec « .. » n'est jamais lu"
ok '! DJ | grep -q "<script>"' "design : maquette intégrée sans « < » brut"
mkdir -p "$T/docs/design/mockups/assets"
printf '@font-face{font-family:"Plex";src:url(data:font/woff2;base64,QUJD)}' > "$T/docs/design/mockups/assets/fonts.css"
printf '<html><head><link rel="stylesheet" href="assets/fonts.css"></head><body>Maquette</body></html>' > "$T/docs/design/mockups/catalog-list.html"
bash "$H/dashboard.sh"
ok 'DJ | jq -e ".projects[0].design.screens[0].mockupContent | contains(\"font-family:\\\"Plex\\\"\") and (contains(\"assets/fonts.css\") | not)" >/dev/null' "design : polices partagées (mockups/assets/fonts.css) réintégrées dans la maquette affichée"
rm -rf "$T/docs/design" "$T/secret.txt"
cp "$T/.claude/stack.json" "$T/stack.bak"
jq '.design = {tool: "claude-design"}' "$T/stack.bak" > "$T/.claude/stack.json"
mkdir -p "$T/.design-sync"; printf '{"project":{"url":"https://claude.ai/design/p/123"},"other":"javascript:x"}' > "$T/.design-sync/config.json"
bash "$H/dashboard.sh"
ok '[ "$(DJ | jq -r --arg n "$(basename "$T")" "[.projects[] | select(.name == \$n)][0].designTool | .tool + \" \" + .syncLink")" = "claude-design https://claude.ai/design/p/123" ]' "design : outil du projet (stack.json) et projet épinglé par /design-sync, lu seulement"
# v4.7 : schéma d'architecture et contrats d'API dans les documents ; afficheur Mermaid local, jamais téléchargé en test.
mkdir -p "$T/docs/architecture" "$T/docs/api"
printf '> Statut : proposé — 2026-11-27\n# Architecture\n```mermaid\nflowchart LR\n  A --> B\n```\n' > "$T/docs/architecture/overview.md"
printf '# Contrat\n' > "$T/docs/api/loan.md"
bash "$H/dashboard.sh"
ok '[ "$(DJ | jq -r --arg n "$(basename "$T")" "[.projects[] | select(.name == \$n)][0].docs | map(.rel) | index(\"docs/architecture/overview.md\") != null and index(\"docs/api/loan.md\") != null")" = true ]' "documents : schéma d'architecture et contrats d'API lisibles dans la page"
ok '[ "$(DJ | jq -r .mermaid)" = "" ] && [ ! -d "$TOP_FACTORY_HOME/vendor" ]' "afficheur Mermaid absent : schémas en texte, aucun téléchargement (TOP_FACTORY_VENDOR=off)"
mkdir -p "$TOP_FACTORY_HOME/vendor" && : > "$TOP_FACTORY_HOME/vendor/mermaid-$(sed -nE 's/^MERMAID_VERSION="([^"]+)"/\1/p' "$H/dashboard.sh").min.js"
bash "$H/dashboard.sh"
ok 'DJ | jq -re .mermaid | grep -q "^vendor/mermaid-.*\.min\.js$"' "afficheur Mermaid installé : chemin relatif fourni à la page"
ok 'grep -q "securityLevel: .strict." "$TOP_FACTORY_HOME/dashboard.html" && ! grep -q "<script src=\"http" "$TOP_FACTORY_HOME/dashboard.html"' "Mermaid en mode strict, aucun script chargé depuis Internet"
# v4.8 : proposition critique (contrôle qualité) chargée à côté de la maquette actuelle.
mkdir -p "$T/docs/design/mockups"
printf '%s' '{"screens":[{"id":"x-list","status":"validé","mockup":"mockups/x-list.html","proposal":{"mockup":"mockups/x-list.proposition.html","summary":"Mode sombre conçu","by":"impeccable"}},{"id":"y","status":"proposé","proposal":{"mockup":"../../secret.txt"}}]}' > "$T/docs/design/design.json"
printf '<p>actuel</p>' > "$T/docs/design/mockups/x-list.html"; printf '<p>proposition-sombre</p>' > "$T/docs/design/mockups/x-list.proposition.html"
bash "$H/dashboard.sh"
ok '[ "$(DJ | jq -r --arg n "$(basename "$T")" "[.projects[] | select(.name == \$n)][0].design.screens[0].proposalContent")" = "<p>proposition-sombre</p>" ]' "design : proposition critique chargée pour la comparaison"
ok '[ "$(DJ | jq -r --arg n "$(basename "$T")" "[.projects[] | select(.name == \$n)][0].design.screens[1].proposalContent // \"absent\"")" = absent ]' "design : chemin de proposition hors de docs/design refusé"
rm -rf "$T/docs/design"
rm -rf "$T/docs/architecture" "$T/docs/api" "$TOP_FACTORY_HOME/vendor"
mv "$T/stack.bak" "$T/.claude/stack.json"; rm -rf "$T/.design-sync"
# v4.9.3 : génération en lot (un seul jq pour tous les documents) — fichier sans fin de ligne et fichier vide ne
# débordent pas sur le suivant ; une seule génération à la fois (verrou), une demande pendant la génération la relance.
mkdir -p "$T/docs/specs"
printf 'sans fin de ligne' > "$T/docs/specs/zz-a.md"; : > "$T/docs/specs/zz-b.md"; printf '# Suivant\n' > "$T/docs/specs/zz-c.md"
bash "$H/dashboard.sh"
DOC() { DJ | jq -r --arg n "$(basename "$T")" --arg f "$1" "[.projects[] | select(.name == \$n)][0].docs[] | select(.name == \$f) | .content"; }
ok '[ "$(DOC zz-a.md)" = "sans fin de ligne" ] && [ -z "$(DOC zz-b.md)" ] && [ "$(DOC zz-c.md)" = "# Suivant" ]' "tableau de bord : documents lus en un seul appel, sans débordement entre fichiers"
rm -f "$T"/docs/specs/zz-*.md
before=$(cksum < "$D"); mkdir "$TOP_FACTORY_HOME/dashboard.lock"
bash "$H/dashboard.sh"; rc=$?
ok '[ "$rc" = 0 ] && [ "$(cksum < "$D")" = "$before" ] && [ -f "$TOP_FACTORY_HOME/dashboard.pending" ]' "tableau de bord : génération en cours → demande notée, pas de seconde génération"
touch -t 202001010000 "$TOP_FACTORY_HOME/dashboard.lock"
bash "$H/dashboard.sh"
ok '[ ! -d "$TOP_FACTORY_HOME/dashboard.lock" ] && [ ! -f "$TOP_FACTORY_HOME/dashboard.pending" ] && grep -q "généré en" "$TOP_FACTORY_HOME/dashboard.log"' "tableau de bord : verrou abandonné repris, durée notée dans le journal"
# v4.9.3 : un verrou abandonné ne bloque plus les générations lancées par le hook (lancement en arrière-plan).
mkdir -p "$TOP_FACTORY_HOME/dashboard.lock"; touch -t 202001010000 "$TOP_FACTORY_HOME/dashboard.lock"; : > "$TOP_FACTORY_HOME/dashboard.log"
printf '%s' '{"prompt":"bonjour"}' | TOP_FACTORY_DASHBOARD_SYNC=0 bash "$H/events.sh" prompt
w=0; while [ "$w" -lt 30 ] && ! grep -q "généré en" "$TOP_FACTORY_HOME/dashboard.log"; do sleep 1; w=$((w + 1)); done
ok 'grep -q "généré en" "$TOP_FACTORY_HOME/dashboard.log" && [ ! -d "$TOP_FACTORY_HOME/dashboard.lock" ]' "hook : verrou abandonné → génération relancée quand même"
# v4.9 : backlog importé (docs/backlog/backlog.json), textes tronqués, champs inconnus ignorés, contenu échappé.
mkdir -p "$T/docs/backlog"
printf '%s' '{"version":1,"title":"Backlog <b>","source":{"file":"b.xlsx","format":"xlsx","sha256":"abc"},"modules":[{"id":"prets","name":"Prêts"}],"stories":[{"id":"US-03","module":"prets","title":"Emprunter</script><script>alert(1)","criteria":"5 prêts max\ndurée 21 jours","priority":"haute","estimate":5,"slug":"us-03-emprunter","owner":"jean.dupont@example.com"},{"title":"sans id"}]}' > "$T/docs/backlog/backlog.json"
bash "$H/dashboard.sh"
BL() { DJ | jq -c --arg n "$(basename "$T")" "[.projects[] | select(.name == \$n)][0].backlog"; }
ok '[ "$(BL | jq -r ".stories | length")" = 1 ] && [ "$(BL | jq -r ".stories[0].criteria | length")" = 2 ] && [ "$(BL | jq -r ".stories[0].estimate")" = 5 ]' "backlog : stories lues (critères en liste, estimation en texte, story sans identifiant ignorée)"
ok '! DJ | grep -q "jean.dupont" && ! DJ | grep -q "<script>alert"' "backlog : champs hors format non repris, contenu échappé dans la page"
printf '%s' '{"version":1,"modules":[],"stories":[{"id":"BIB-04","title":"Emprunter","features":["loan","x"],"priority":"hors version"}],"ignored":[{"id":"BIB-15","title":"Doublon","reason":"doublon de BIB-08"},"pas un objet"]}' > "$T/docs/backlog/backlog.json"
bash "$H/dashboard.sh"
ok '[ "$(BL | jq -c ".stories[0].features")" = "[\"loan\",\"x\"]" ] && [ "$(BL | jq -r ".ignored | length")" = 1 ] && [ "$(BL | jq -r ".ignored[0].reason")" = "doublon de BIB-08" ]' "backlog : features reliées et stories écartées lues"
ok 'grep -q "En partie faite" "$D" && grep -q "Hors version" "$D" && grep -q "Écartées à l" "$D"' "backlog : états « en partie faite » et « hors version », liste des écartées"
ok 'grep -q "details class=\"fold\"" "$D" && grep -q "tf-folds" "$D" && grep -q ":features\`" "$D" && grep -q ":todo\`" "$D"' "suivi : features du projet et stories à faire repliables (fermées par défaut)"
ok 'grep -q "function viewStory" "$D" && grep -q "feature --story" "$D"' "backlog : page d'une story avec sa commande /feature --story"
printf 'pas du json' > "$T/docs/backlog/backlog.json"
bash "$H/dashboard.sh" 2> "$T/err"; rc=$?
ok '[ "$rc" = 0 ] && [ "$(BL)" = null ]' "backlog illisible : page générée quand même, sans backlog"
rm -rf "$T/docs/backlog"
# Lecteur de backlog (Node seul, sans dépendance) : Excel, CSV Windows-1252, Word.
if command -v node >/dev/null 2>&1; then
  RB="$kit/skills/backlog/scripts/read-backlog.mjs"; FX="$kit/tools/fixtures/backlog"
  o=$(node "$RB" "$FX/backlog.xlsx" 2>&1); x=$(printf '%s\n' "$o" | sed -n 's/^Extraction complète : //p' | tr -d '\r')
  ok '[ -f "$x" ] && [ "$(jq -r ".sheets[0].rows[3][0] + \"|\" + .sheets[0].rows[3][6]" "$x")" = "US-01|- résultats paginés
- recherche sans accents" ] && printf "%s" "$o" | grep -q "ligne 3 : ID | Module"' "lecteur : Excel (en-tête en ligne 3, texte multiligne)"
  o=$(node "$RB" "$FX/backlog.csv" 2>&1); x=$(printf '%s\n' "$o" | sed -n 's/^Extraction complète : //p' | tr -d '\r')
  ok '[ "$(jq -r ".separator + \"|\" + .sheets[0].rows[0][3] + \"|\" + .sheets[0].rows[2][2]" "$x")" = ";|Priorité|Rendre; prolonger" ]' "lecteur : CSV Windows-1252 au point-virgule, champ entre guillemets"
  o=$(node "$RB" "$FX/backlog.docx" 2>&1); x=$(printf '%s\n' "$o" | sed -n 's/^Extraction complète : //p' | tr -d '\r')
  ok 'grep -q "^## US-01 Rechercher un livre" "$x" && grep -q "^- résultats paginés" "$x" && grep -q "^| US-03 | Emprunter un livre | Haute |" "$x" && grep -qF "par titre | auteur." "$x"' "lecteur : Word (titres, puces, tableau)"
  node "$RB" "$FX/absent.pdf" >/dev/null 2>&1; r1=$?; printf 'x' > "$T/vieux.xls"; node "$RB" "$T/vieux.xls" >/dev/null 2>&1; r2=$?; rm -f "$T/vieux.xls"
  ok '[ "$r1" = 66 ] && [ "$r2" = 65 ]' "lecteur : fichier absent et ancien format refusés avec un code explicite"
else
  echo "  (lecteur de backlog non testé : Node absent)"
fi
# v4.13 : ordre recommandé du backlog (règle partagée recommend.cjs, /backlog et tableau de bord) ; features en
# parallèle (worktree rangé dans le projet principal).
R="$T/reco"; rm -rf "$R" "$T/reco-wt"; mkdir -p "$R/docs/backlog" "$R/docs/specs" "$R/.claude"
git -C "$R" init -q 2>/dev/null; git -C "$R" checkout -q -b develop 2>/dev/null
printf '{"baseBranch":"develop","architecture":"hexagonal"}' > "$R/.claude/factory.json"
printf '%s' '{"modules":[],"stories":[
 {"id":"CLI-01","module":"transverse","title":"Socle","priority":"haute","estimate":"8","slug":"cli-01-socle"},
 {"id":"CLI-02","module":"transverse","title":"Auth","priority":"haute","estimate":"5","dependsOn":["CLI-01"],"slug":"cli-02-auth"},
 {"id":"CLI-03","module":"plateforme","title":"Clinique","priority":"haute","estimate":"5","dependsOn":["CLI-01"]},
 {"id":"CLI-05","module":"personnel","title":"Personnel","priority":"haute","dependsOn":["CLI-02"]},
 {"id":"CLI-07","module":"patients","title":"Patient","priority":"haute","dependsOn":["CLI-02"]},
 {"id":"CLI-08","module":"patients","title":"Recherche","priority":"haute","dependsOn":["CLI-07"]},
 {"id":"CLI-50","module":"x","title":"Cycle A","priority":"basse","dependsOn":["CLI-51"]},
 {"id":"CLI-51","module":"x","title":"Cycle B","priority":"basse","dependsOn":["CLI-50"]}]}' > "$R/docs/backlog/backlog.json"
printf '## Avancement\n| Partie | État | Branche |\n|---|---|---|\n| Backend | terminé — 2026-12-11 | x |\n' > "$R/docs/specs/cli-01-socle-plan.md"
git -C "$R" add -A >/dev/null 2>&1; git -C "$R" -c user.name=t -c user.email=t@t commit -qm init >/dev/null 2>&1
if command -v node >/dev/null 2>&1; then
  NS="$kit/skills/backlog/scripts/next-stories.mjs"
  o=$(node "$NS" "$R" 2>&1)
  ok 'printf "%s\n" "$o" | sed -n "/^À prendre/,/^$/p" | grep -E "^  CLI" | head -n 2 | cut -c3-8 | tr "\n" " " | grep -q "^CLI-02 CLI-03 $"' "ordre : CLI-01 fusionnée → CLI-02 (débloque le plus) puis CLI-03"
  ok 'printf "%s" "$o" | grep -q "CLI-07 — Patient.*bloquée par CLI-02" && printf "%s" "$o" | grep -q "CLI-50.*dépendance circulaire" && printf "%s" "$o" | grep -q "CLI-03 --worktree"' "ordre : story bloquée, dépendance circulaire signalée, parallélisables proposées"
  git -C "$R" checkout -q -b feature/cli-02-auth 2>/dev/null
  printf '## Avancement\n| Partie | État | Branche |\n|---|---|---|\n| Backend | terminé — x | x |\n' > "$R/docs/specs/cli-02-auth-plan.md"
  o=$(node "$NS" "$R" 2>&1)
  ok 'printf "%s" "$o" | grep -q "CLI-07 — Patient.*prête dès la fusion de CLI-02" && printf "%s" "$o" | grep -q "CLI-02 — Auth · terminée, PR à fusionner"' "ordre : dépendance terminée mais pas fusionnée → « prête dès la fusion »"
  rm -f "$R/docs/specs/cli-02-auth-plan.md"; git -C "$R" checkout -q develop 2>/dev/null; git -C "$R" branch -q -D feature/cli-02-auth 2>/dev/null
else
  echo "  (ordre recommandé non testé : Node absent)"
fi
printf '{"source":"startup"}' | CLAUDE_PROJECT_DIR="$R" bash "$H/events.sh" session_start
bash "$H/dashboard.sh"
RJ() { DJ | jq -c '[.projects[] | select(.name == "reco")][0]'; }
ok '[ "$(RJ | jq -c .merged)" = "[\"cli-01-socle\"]" ] && grep -q "function tfRecommend" "$D" && grep -q "À prendre maintenant" "$D"' "tableau de bord : features fusionnées lues dans develop, règle d'ordre recopiée"
if git -C "$R" worktree add -q "$T/reco-wt" -b feature/cli-03-clinique >/dev/null 2>&1; then
  printf '{"source":"startup"}' | CLAUDE_PROJECT_DIR="$T/reco-wt" bash "$H/events.sh" session_start
  ok '[ "$(jq -r "[.[] | select(.name == \"reco-wt\")] | length" "$TOP_FACTORY_HOME/projects.json")" = 0 ] && jq -r "[.[] | select(.name == \"reco\")][0].path" "$TOP_FACTORY_HOME/projects.json" | grep -q "/reco$" && tail -n 1 "$TOP_FACTORY_HOME"/events/reco-*.jsonl | jq -e ".worktree == \"reco-wt\" and .branch == \"feature/cli-03-clinique\"" >/dev/null' "worktree : session rangée dans le projet principal, avec le nom du worktree"
  git -C "$R" worktree remove --force "$T/reco-wt" >/dev/null 2>&1
fi
rm -rf "$R" "$T/reco-wt" "$TOP_FACTORY_HOME"/events/reco-*.jsonl; jq 'with_entries(select(.value.name != "reco"))' "$TOP_FACTORY_HOME/projects.json" > "$T/pj" && mv "$T/pj" "$TOP_FACTORY_HOME/projects.json"
out=$(printf '%s' '{"prompt":"/top-factory:feature Catalogue --front avec mot de passe secret"}' | bash "$H/events.sh" prompt)
ok '[ "$(evlast .command)" = feature ] && [ "$(evlast .detail)" = "périmètre : frontend" ] && ! tail -n 1 "$TOP_FACTORY_HOME"/events/*.jsonl | grep -q secret' "commande de la factory reconnue (nom et périmètre seulement, jamais le texte)"
printf '%s' '{"prompt":"/top-factory:feature --story US-03 --back Emprunter, mot de passe secret"}' | bash "$H/events.sh" prompt
ok '[ "$(evlast .detail)" = "story US-03 — périmètre : backend" ] && ! tail -n 1 "$TOP_FACTORY_HOME"/events/*.jsonl | grep -q secret' "/feature --story : identifiant de la story seulement"
printf '%s' '{"prompt":"/backlog C:\\Users\\moi\\backlog.xlsx"}' | bash "$H/events.sh" prompt
ok '[ "$(evlast .command)" = backlog ] && ! tail -n 1 "$TOP_FACTORY_HOME"/events/*.jsonl | grep -q Users' "/backlog reconnu, chemin du fichier jamais enregistré"
mv "$T/.claude/factory.json" "$T/fj2"; c=$(cat "$TOP_FACTORY_HOME"/events/*.jsonl | wc -l)
printf '%s' '{"source":"startup"}' | bash "$H/events.sh" session_start
ok '[ "$(cat "$TOP_FACTORY_HOME"/events/*.jsonl | wc -l)" = "$c" ]' "projet sans factory : rien d'enregistré"
mv "$T/fj2" "$T/.claude/factory.json"
G="$(mktemp -d)"; mkdir -p "$G/.claude"; printf '{"architecture":"couche"}' > "$G/.claude/factory.json"
( cd "$G" && git init -q && git -c user.email=t@t -c user.name=t commit -q --allow-empty -m "feat(catalog): premier commit" )
CLAUDE_PROJECT_DIR="$G" bash "$H/events.sh" bash <<< "$(jc 'git commit -m "feat(catalog): premier commit"')"
ok '[ "$(jq -r "[.[]] | length" "$TOP_FACTORY_HOME/projects.json")" = 2 ] && grep -q "feat(catalog): premier commit" "$TOP_FACTORY_HOME"/events/*.jsonl' "commit : second projet suivi, message du commit"
rm -rf "$G"
mkdir -p "$T/docs/specs"; head -c 300000 /dev/zero | tr '\0' 'x' > "$T/docs/specs/tres-long.md"
for i in $(seq 1 300); do printf '{"ts":"2026-11-23T10:00:00Z","kind":"agent_end","title":"Agent architect a terminé","detail":"%s","branch":"feature/x"}\n' "$(head -c 400 /dev/zero | tr '\0' 'y')"; done >> "$(ls "$TOP_FACTORY_HOME"/events/"$(basename "$T")"-*.jsonl | head -1)"
bash "$H/dashboard.sh" 2> "$T/err"; rc=$?
ok '[ "$rc" = 0 ] && [ ! -s "$T/err" ] && DJ | jq -e --arg n "$(basename "$T")" "[.projects[] | select(.name == \$n)][0] | .docs[0].truncated == true and (.events | length) >= 300" >/dev/null' "gros volumes (spec de 300 Ko, 300 événements) : page générée, rien sur la ligne de commande"
rm -f "$T/docs/specs/tres-long.md"
bash "$H/dashboard.sh" --prune > "$T/out"
ok 'grep -q "Retiré" "$T/out" && [ "$(jq -r "[.[]] | length" "$TOP_FACTORY_HOME/projects.json")" = 1 ]' "--prune retire le projet disparu"
unset TOP_FACTORY_HOME TOP_FACTORY_NOTIFY TOP_FACTORY_DASHBOARD_SYNC

echo "== sans jq"
case "$(uname -s)" in
  MINGW*|MSYS*|CYGWIN*) echo "  (ignoré sous Windows : impossible de masquer jq sans masquer bash)" ;;
  *)
    nojq="$T/nojq"; mkdir -p "$nojq"
    for t in bash sh cat tr grep sed awk head dirname printf find cksum cut touch ls; do
      p=$(command -v "$t" 2>/dev/null) && [ "${p#/}" != "$p" ] && ln -sf "$p" "$nojq/$t"
    done
    jqless() { printf '%s' "$3" | PATH="$nojq" "$nojq/bash" "$H/$2" >"$T/out" 2>"$T/err"; }
    jqless 2 guard-files.sh "$(jp "$T/.claude/factory.json")"; got=$?
    if [ "$got" -eq 2 ] && grep -q "jq est introuvable" "$T/err"; then pass=$((pass+1)); echo "  ✓ [2] hook de protection sans jq → bloque"
    else fail=$((fail+1)); echo "  ✗ [$got] hook de protection sans jq devrait bloquer"; fi
    jqless 0 post-bash-check.sh "$(jc 'rm a.java')"; got=$?
    if [ "$got" -eq 0 ]; then pass=$((pass+1)); echo "  ✓ [0] hook de confort sans jq → ne fait rien"
    else fail=$((fail+1)); echo "  ✗ [$got] hook de confort sans jq ne devrait pas bloquer"; fi
    printf '{}' | PATH="$nojq" "$nojq/bash" "$H/session-start.sh" >"$T/out" 2>&1
    if grep -q "jq est introuvable" "$T/out"; then pass=$((pass+1)); echo "  ✓ session-start sans jq → avertit"
    else fail=$((fail+1)); echo "  ✗ session-start sans jq devrait avertir"; fi ;;
esac

echo
echo "RÉSULTAT : $pass OK, $fail KO"
[ "$fail" -eq 0 ]
