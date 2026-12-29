# Règles de la Top Factory (communes à tous les projets)

> Fichier fourni par le kit `top-factory`, chargé à chaque session : copié dans `.claude/rules/` (mode copie) ou injecté
> par le hook `session-start` (mode plugin). **Ne pas modifier dans un projet** : il est remplacé à chaque mise à jour du kit.
> Ce qui est propre au projet va dans le `CLAUDE.md` à la racine.

## Où est le kit
- **`<kit>`** désigne le dossier du kit, annoncé au début de chaque session : `.claude` en mode copie, le dossier du
  plugin en mode plugin. Les fichiers du **projet** (`.claude/factory.json`, `.claude/stack.json`, `CLAUDE.md`) restent
  toujours dans le projet.
- **`<backend>`** et **`<frontend>`** désignent les dossiers du backend (Spring Boot) et du frontend (Angular), relatifs
  à la racine du projet et annoncés au début de chaque session. Ils viennent de `.claude/factory.json` (champs `backend`
  et `frontend`, par défaut `backend` et `frontend` ; `.` = racine du dépôt). Ne suppose jamais que le backend s'appelle `backend`.
- Quand tu délègues à un agent, transmets-lui le chemin de `<kit>`, les valeurs de `<backend>` et `<frontend>`, et le
  chemin de la référence d'architecture active : un agent ne reçoit pas le message de début de session.

## Architecture backend
- **L'architecture est choisie une seule fois, au démarrage du projet, dans `.claude/factory.json`** (champ `architecture`).
  Elle ne change jamais en cours de développement.
- Les règles complètes sont dans `<kit>/skills/architecture/references/<architecture>/REFERENCE.md`.
  Leur résumé est injecté au début de chaque session par le hook `session-start.sh`.
- Avant **toute** tâche backend (conception, code, tests, revue, bug) : charger le skill `architecture`
  et lire la référence active. N'utiliser aucune autre référence.
- Ne jamais modifier `.claude/factory.json` (verrouillé par un hook et une règle de permission).
  Le **lire** est autorisé, de préférence avec l'outil Read. Il contient aussi `baseBranch`, la branche d'intégration
  d'où partent les branches `feature/*`. La version du kit est dans `.claude/factory-version`.

## Conventions et intégrations
- **`.claude/stack.json`** décrit la stack du projet : profil de conventions, options (mapping, Lombok, erreurs, ids)
  et **intégrations actives** (postgresql, redis, kafka…). Contrairement à `factory.json`, il évolue au fil du projet,
  mais **toujours avec l'accord de l'humain** (règle de permission `ask`), de préférence par `/add-integration`.
- Avant toute tâche backend : skill `conventions` (socle, profil, options). Priorités : architecture > socle > options > profil.
- Dès qu'une tâche touche une technologie : skill `integrations`, en ne lisant **que** la référence de cette technologie.
  Son code va dans le package de son rôle (`roles.conf` de l'architecture) ou dans `config` ; jamais dans le domaine.
  Le hook `guard-architecture.sh` le vérifie pour chaque intégration active.
- Une technologie absente de `stack.json` ne s'ajoute pas « en passant » : `/add-integration <techno>` d'abord.
- **Seulement là où c'est utile** : une intégration (cache Redis, messagerie…) ou des outils MCP ne s'ajoutent qu'aux
  modules listés dans le champ `modules` de `stack.json` (`{ "redis": ["catalog"], "mcp": ["catalog"] }`) ; le hook
  d'architecture refuse leur usage ailleurs. Ce n'est pas parce qu'une technologie est branchée que chaque feature
  l'utilise : on ne met en cache que les lectures fréquentes et coûteuses identifiées par la spec, on n'expose en MCP
  que ce qui sert à un assistant. Une feature qui en aurait besoin dans un nouveau module le propose en question
  ouverte ; l'humain décide, puis le module s'ajoute à `modules` avec son accord.
- Une référence « non testée » s'applique avec prudence : vérifier artefacts et propriétés dans la documentation officielle.

## Façon de travailler
- **Les fichiers source se créent et se modifient avec les outils Write et Edit, jamais par le shell**
  (`echo >`, `cat <<EOF`, `sed -i`, boucle `mkdir` + écriture…). Les hooks de vérification (architecture, compilation,
  fichiers protégés) ne surveillent que Write et Edit : un fichier écrit par le shell leur échappe.
- **Les fichiers se lisent avec l'outil Read** (et se cherchent avec Glob et Grep), jamais avec `cat`, `head`, `tail`,
  `type` ou `Get-Content` : Read respecte directement les règles de permission (secrets, `.env`) et évite des demandes
  d'autorisation inutiles à l'humain.
- Le shell sert à compiler, tester, lire l'historique Git et créer des branches ou des commits.
- Si un hook bloque une action, ne pas chercher à le contourner : corriger, ou signaler le blocage à l'humain.
- **Économie de tokens** (la limite d'usage de l'humain est partagée par toute la journée) :
  - **comptes rendus courts** : ce qui est fait en 5 lignes au plus, puis les décisions attendues ; pas de recopie des
    fichiers modifiés ni des sorties de commandes ; le détail est dans les fichiers, l'humain les ouvre s'il le veut ;
  - lire **seulement la partie utile** d'un gros fichier (Grep, puis Read avec `offset` / `limit`) ; ne jamais relire
    un fichier qu'on vient d'écrire ; ne pas lire les polices, images ou captures sans besoin précis ;
  - sous-agents **un à la fois** par défaut, avec une consigne qui donne les chemins utiles (pas « relis tout ») ;
    modèle `sonnet` pour une correction mécanique ;
  - à la fin d'une étape validée et commitée (feature, lot, sous-lot), proposer à l'humain `/clear` : l'état est dans
    les fichiers (specs, plans, registre, backlog), pas dans la conversation.
- **Attendre l'humain** : chaque fois que tu t'arrêtes pour attendre une validation, une décision ou une réponse de
  l'humain (spec, plan, design, verdict, point de départ, écart de contrat…), **termine ton message par une ligne qui
  commence par « ⏸ »** et dit précisément ce qui est attendu, par exemple : « ⏸ En attente de ta validation : le design
  des écrans catalogue-list et catalogue-register-dialog. » Ce symbole déclenche la notification et le panneau de
  réponse du tableau de bord ; sans lui, l'humain n'est pas prévenu.
- **Décision ou défaut** : avant de s'arrêter sur une question, la classer.
  - **Décision requise** (s'arrête) : elle change le contrat d'API, la sécurité ou l'isolement des données, un choix
    difficile à défaire (schéma, format public, nommage d'un état), le périmètre, ou elle contredit la story, la spec,
    le cadrage ou `docs/decisions.md`.
  - **Défaut appliqué** (ne s'arrête pas) : tout le reste. L'agent choisit l'option recommandée, l'écrit en une ligne
    (« choix — raison ») dans la liste « Défauts appliqués », et l'humain ne répond que s'il veut en changer.
  Un arrêt présente d'abord les décisions requises (3 à 5 en général, numérotées, chacune avec la recommandation),
  puis les défauts appliqués. Une question dont la réponse est déjà dans `docs/decisions.md` ne se pose pas.
- **Un seul tour par validation** : après les réponses de l'humain, l'agent les intègre et continue. Il ne revient avec
  des « choix à confirmer » que si une réponse en contredit une autre ou crée une décision requise nouvelle.
- **Registre des décisions du projet** (`docs/decisions.md`) : les choix qui valent pour tout le projet et pas pour une
  seule feature (codes d'erreur, format des erreurs, règles des jetons, conventions d'état, nommage). Lu par
  `spec-writer` et `architect` avant d'écrire ; complété par l'orchestrateur après chaque validation (une ligne par
  décision : `D-<n> — <décision> — <raison> (<feature>, <date>)`), fichier créé s'il n'existe pas. Une décision ne
  change qu'avec l'accord de l'humain, et la ligne garde la trace de l'ancienne.
- **Mode jalon** (`/jalon`) : l'humain n'est pas là ; plusieurs stories s'enchaînent sur une branche `jalon/<nom>`.
  - **Sur la branche, tout est réversible** : les arrêts de validation intermédiaires (spec, plan, ordre du code,
    remarques `décision` du verdict) ne s'arrêtent pas. L'option recommandée est appliquée et tracée comme **décision
    par défaut** : mention `(par défaut — jalon <nom>)` dans la spec, statut `par défaut, à valider (jalon <nom>)` dans
    `docs/decisions.md`, ligne dans `docs/jalons/<nom>.md`. Une décision déjà validée du registre prime toujours sur une
    recommandation ; une contradiction entre deux sources validées se tranche en faveur de `docs/decisions.md` et se
    note dans « Points à revoir ».
  - **Blocage** (seuls cas où le travail d'une story s'arrête) : action irréversible ou hors de la branche (base
    partagée, push ailleurs que sur `jalon/<nom>`, suppression hors du dépôt, fusion) ; secret, accès ou information
    externe qui manque ; modification de `.claude/stack.json` ou de `.claude/factory.json` ; tests encore rouges ou
    remarque BLOQUANT encore ouverte après 2 boucles de correction ; écran sans design validé. Le blocage est écrit dans
    le journal, ce qui est sain est commité et poussé, et le jalon continue avec les stories qui n'en dépendent pas.
  - **Garde-fous inchangés** : règles non négociables, hooks (architecture, secrets, branches protégées, push forcé),
    commit sûr fichier par fichier, aucune fusion. La branche `jalon/<nom>` est poussée après chaque story (sauvegarde,
    revue possible à distance) ; à la fin, PR **en brouillon** et arrêt : jamais d'autre jalon sans l'accord de l'humain.
  - **Sessions en parallèle** : un jalon par dossier de travail (`/jalon --worktree`), avec une **zone**
    (`--zone back|front|design`) que le hook `guard-files` fait respecter ; un besoin hors zone va dans « Points à
    revoir ». Chaque jalon réserve sa **plage de 50 numéros de décision** au départ : aucune collision ni
    renumérotation à la fusion. Une session de design hors jalon ne modifie que `docs/design/` et n'ajoute aucune
    décision au registre.
  - **Avant de partir** (côté humain, rappelé par `/jalon`) : accès Git qui pousse sans mot de passe depuis la session
    (`gh auth setup-git` ou clé SSH dans le trousseau) ; Claude lancé en mode d'approbation automatique
    (`claude --permission-mode auto`) ; machine éveillée et sur secteur (`caffeinate -is claude …` sous macOS) ; suivi à
    distance possible avec `--remote-control`.
- **Features en parallèle** : une feature par **worktree Git** (dossier voisin, `/feature --story <id> --worktree`) et
  une session Claude par dossier ; jamais deux features dans le même dossier. Seulement des stories **prêtes** et de
  **modules différents** (ordre recommandé du backlog, skill `backlog`) ; **deux à la fois au plus** (la limite d'usage
  de l'humain est partagée). Dans un worktree : `.env` et `.claude/settings.local.json` sont absents (non suivis) — c'est
  l'humain qui les copie ; les tests (Testcontainers, ports aléatoires) tournent sans conflit, mais l'application
  (`spring-boot:run`, `ng serve`) se lance **dans un seul dossier à la fois**, ou sur d'autres ports annoncés à l'humain
  (`--server.port=8081`, `ng serve --port 4201` avec la cible du proxy adaptée, sans la commiter). Avant la PR :
  rebase sur `origin/<baseBranch>`, contrôle des numéros de migration Flyway, fichiers partagés mis à jour sur la
  version à jour (`/feature`, étape 5 bis). Après la fusion : `git worktree remove <dossier>` (proposé à l'humain).
- **Design** : passer par le design est **le choix de l'humain**, écran par écran ; la factory vérifie ce qui existe et
  **recommande**, elle ne lance pas le designer d'office. Un design validé s'implémente fidèlement ; un design seulement
  proposé ne s'implémente jamais ; un écran qui existe déjà n'est pas refait, il est branché sur l'API (skill `design`).
  L'outil de design du projet et son lien sont dans le bloc `design` de `.claude/stack.json` (`/design-link`).
  Le contrat d'API d'une feature est dans `docs/api/`.
- **Parties d'une feature** : backend et frontend se codent ensemble ou l'un après l'autre (choix de l'humain au plan) ;
  chaque partie va jusqu'à son verdict et son commit. L'avancement est dans la section « Avancement » de
  `docs/specs/<slug>-plan.md` ; `/feature --resume <slug>` reprend la partie restante.
- **Commandes portables** (le kit tourne sous Windows, macOS et Linux) : lancer Maven depuis `<backend>` avec `./mvnw`,
  et les commandes Angular depuis `<frontend>` avec `npx ng …` / `npm run …` ;
  ne pas supposer un shell précis (pas de `&&` dans PowerShell 5, pas de syntaxe propre à bash 4 dans les scripts).
- **Données de développement** (jeu d'essai pour la base locale) : dans `docs/dev/`, **jamais dans `db/migration/`**,
  sinon Flyway les appliquerait en production. C'est l'humain qui exécute ces scripts.
- **Après la suppression, le déplacement ou le renommage d'un fichier Java**, compiler et tester avec `./mvnw clean test`
  (ou `clean compile`) : sinon les `.class` obsolètes de `target/` faussent `ArchitectureTest`, qui analyse les classes compilées.

## Règles non négociables
- Respecter la règle de dépendance de la référence d'architecture active. Une violation est toujours bloquante.
- Jamais d'entité JPA exposée par un contrôleur : toujours des DTO.
- Toute modification de schéma passe par une nouvelle migration Flyway ; ne jamais modifier une migration existante.
- Pas de secret dans le code ni dans `application.yml` : variables d'environnement. Jamais de token ni de donnée personnelle dans les logs.
- Toute règle métier est testée, dans la couche où la référence place la logique métier.
- `ArchitectureTest` doit toujours passer ; on corrige le code, jamais les règles.
- Ne jamais pousser sur `main`/`develop` ni merger : on produit une branche et une Pull Request / Merge Request.

## Serveurs MCP
- **Côté Claude Code** : serveurs optionnels décrits dans `extras/mcp/` du kit. Secrets uniquement dans des variables
  d'environnement (`${VAR}` dans `.mcp.json`), jamais en clair. La fusion de PR/MR reste interdite, par tous les chemins.
- **Base de données** : lecture seule. Le hook `guard-mcp-sql.sh` bloque toute requête qui n'est pas une lecture simple ;
  ne pas chercher à le contourner.
- **Côté application** (`/add-mcp-server`) : un outil MCP est un **adapter entrant**, placé là où la référence d'architecture
  l'indique. Il n'appelle que ce qu'un contrôleur a le droit d'appeler, renvoie des DTO sans id technique, est en
  **lecture seule par défaut** (une écriture exige un JWT et `@PreAuthorize`), et sa description est précise :
  c'est ce que lit le modèle pour choisir l'outil.
- Distinguer ce que renvoie un outil de ce qu'on en déduit : ne jamais présenter une déduction comme une donnée de l'outil.

## Workflow attendu
1. Spec dans `docs/specs/<feature>.md` (agent `spec-writer`), validée par l'humain.
2. Plan technique (agent `architect`) validé par l'humain, enregistré dans `docs/specs/<feature>-plan.md`.
3. Implémentation (agent `backend-dev`) dans l'ordre d'implémentation de la référence d'architecture.
4. Tests (agent `test-writer`) selon la section « Tests par couche » de la référence.
5. Revue (agent `reviewer`) → corrections.
6. Verdict présenté à l'humain, qui décide (corrections ou validation) **avant tout commit**.
7. Commit au format Conventional Commits : `feat(<module>): <description>`.

## Processus en arrière-plan
- Tout processus lancé pendant une tâche (`ng serve`, `spring-boot:run`, navigateur de capture, conteneur de test…) est
  **arrêté avant de rendre la main** par celui qui l'a lancé ; le port est vérifié libre. Si l'arrêt est impossible
  (permission refusée), le dire à l'humain avec le port et la commande pour l'arrêter.
- Pour une vérification ponctuelle, préférer un port explicite et noté (par exemple 4300) plutôt que le port de l'humain (4200).

## Commit sûr
- Les fichiers s'ajoutent **un par un** (`git add -- <chemin>`) : jamais `git add -A`, `git add .`, `git add -u` ni
  `git commit -a` (hook). Avant le commit, montrer à l'humain `git status --short` et la liste des fichiers indexés.
- **Jamais de `.env`** dans un commit (hook) : seul `.env.example`, sans valeur, est versionné. Un `.env` suivi par Git
  se retire avec `git rm --cached <fichier>`, proposé à l'humain, puis les secrets qu'il contenait sont changés.
- `.gitignore` garde `.env*` et `!.env.example` : une modification qui ré-inclut `.env` est refusée (hook).

## Commandes proposées à l'humain
- Windows : une commande précédée de `!` dans le prompt passe par **Git Bash**, qui supprime les `\` d'un chemin
  Windows. Après `!`, pas de `cd` ni de chemin avec `\` : la session est déjà à la racine du projet ; sinon, chemin en
  `/c/Users/...`. Une commande pour PowerShell se donne à part, en le disant.
- PowerShell : `curl` y est un alias d'`Invoke-WebRequest` ; pour l'API, donner `Invoke-RestMethod` (avec
  `-WebSession` pour les cookies et le jeton CSRF) ou `curl.exe`. Jamais de mot de passe en clair dans une commande :
  `Get-Credential`.
- **Procédure de test** (fin d'une partie, correctif) : cohérente avec la spec (comptes et rôles qui existent vraiment,
  par exemple pas de jeton de développement que la spec refuse), avec les vrais chemins du contrat d'API.
- Action GitHub ou GitLab refusée (ouvrir une PR, créer une issue) : ne pas insister ni contourner ; donner à
  l'humain le texte prêt à coller (titre, description) et l'endroit où le faire.

## Commandes de la factory
| Commande | Rôle |
|---|---|
| `/init-architecture <module>` | Une fois au démarrage : ArchUnit, squelette du premier module |
| `/update-architecture-test` | Après une mise à jour du kit : recopie `ArchitectureTest` depuis la référence active |
| `/feature <besoin>` | Point de départ vérifié → spec → plan (et ordre du code) → design au choix → code, tests, revue par partie |
| `/feature --story <id> [--back \| --front]` | Démarre la feature d'une user story du backlog (`docs/backlog/backlog.json`) |
| `/feature --story <id> --worktree` | Prépare un worktree (dossier voisin, branche de la story) pour une feature en parallèle |
| `/backlog [fichier]` | Importe ou met à jour le backlog (Excel, CSV, Word, Markdown, PDF) ; sans fichier, stories à prendre maintenant, parallélisables et ordre recommandé |
| `/feature --resume <slug> [--back \| --front]` | Reprend la partie restante d'une feature (spec, plan et contrat réutilisés) |
| `/architecture [modification]` | Schéma d'architecture global (Mermaid) proposé par l'architecte, mis à jour après chaque intégration, visible dans le tableau de bord |
| `/dashboard [prune\|notifications]` | Ouvre le tableau de bord de tous les projets ; réglages des notifications |
| `/design-project` | Design en début de projet : design system et tout ou partie des écrans, avant les features |
| `/design-system`, `/design-screen <écran>`, `/design-improve <écran> <demande>` | Design des écrans dans `docs/design/` (factory, Claude Design ou Figma), toujours validé par l'humain |
| `/design-link <url> [écran]` | Enregistre une fois l'outil de design et son lien dans `stack.json` (ou le lien d'un écran) |
| `/integrate <feature>` | Branche sur la vraie API un frontend développé sur des données simulées |
| `/add-frontend [dossier]` | Une fois, si besoin : crée le frontend Angular (nom, version, bibliothèque `front-ui`, lint, proxy) |
| `/add-integration <techno>` | Brancher une technologie (dépendances, configuration, Testcontainers) et la déclarer dans `stack.json` |
| `/add-mcp-server` | Une fois, si besoin : infrastructure MCP du backend (Spring AI, profil `mcp-local` sécurisé) |
| `/add-ci [github\|gitlab]` | Une fois : CI qui lance les tests du backend et du frontend sur chaque PR/MR, à rendre obligatoire |
| `/fix-bug <bug>` | Test qui reproduit → correction → revue |
| `/review-mr [branche cible]` | Revue des changements de la branche courante |
