# Changelog

## v4.16.0 — Jalons en parallèle : dossier de travail, zone et plage de décisions
Mettre à jour le plugin. Rien à faire dans les projets.

Retour de 100T : faire tourner un jalon backend, les designs et un jalon frontend en même temps demandait des
commandes Git à la main, et les numéros de décision se chevauchaient (renumérotation à la fusion du jalon clinique).
On garde **une seule** branche d'intégration ; c'est la session qui est cloisonnée, pas la branche.
- **`/jalon --worktree`** : crée le dossier de travail voisin et sa branche `jalon/<nom>`, puis donne les deux commandes
  pour y lancer le jalon.
- **`/jalon --zone back|front|design`** : `back` ne touche ni au frontend ni à `docs/design/` ; `front` ne touche qu'au
  frontend et à `docs/` hors `docs/design/` ; `design` qu'à `docs/design/`. Le hook `guard-files` refuse toute
  écriture (Write, Edit) hors zone ; la zone est un fichier du répertoire Git du dossier de travail, jamais commité, et
  `session-start` l'annonce. Un besoin hors zone va dans « Points à revoir ».
- **Plage de décisions** : chaque jalon réserve au départ un bloc de 50 numéros, après les décisions de la branche
  d'intégration et les plages des autres jalons ouverts (ligne « Décisions réservées » de leur journal).
- Limite : la zone s'applique aux outils d'écriture de fichiers ; une écriture par une commande shell n'est pas filtrée.

## v4.15.3 — Backlog : parties sur plusieurs lignes
Mettre à jour le plugin. Rien à faire dans les projets.

- `next-stories.mjs` ne lisait que les lignes « Backend » et « Frontend » exactes de l'Avancement. Sur 100T, les plans de
  CLI-01 et CLI-02 découpent une partie en plusieurs lignes (« Backend 02a », « Frontend `auth-login` », « Backend,
  version couche-ddd ») : aucune n'était lue, les deux stories restaient « en cours » et bloquaient CLI-19 et CLI-22.
  Toute ligne qui commence par Backend ou Frontend compte maintenant, et toutes doivent être finies.

## v4.15.2 — Le relecteur peut toujours lire le diff Git
Mettre à jour le plugin, puis `/top-factory:init` dans chaque projet (réécrit `.claude/settings.json`).

- Sur 100T (jalon cœur-métier), l'approbation automatique a refusé la commande Git du `reviewer` : il a relu les fichiers
  sans pouvoir comparer les tests modifiés à leur version d'avant. Le `reviewer` utilise désormais les commandes Git sous
  leur forme simple (sans `-C`, `--no-pager`, tube ni redirection) et compare toujours un test existant modifié à sa
  version d'avant.
- Permissions : `git show`, `git merge-base` et les formes `git --no-pager diff|log|show` autorisées (lecture seule).

## v4.15.1 — Backlog : une story fusionnée n'est plus vue comme « bloquante »
Mettre à jour le plugin. Rien à faire dans les projets.

- `next-stories.mjs` (ordre recommandé, `/backlog`) ne reconnaissait une partie finie que si son état dans la section
  « Avancement » du plan commençait par `terminé`. Sur 100T, des plans fusionnés écrits « livré » ou « fusionné »
  laissaient CLI-01 et CLI-02 « en cours », et presque tout le backlog paraissait bloqué. Sont maintenant finis :
  `terminé`, `livré`, `fusionné`, et les parties sans objet (`hors périmètre`, `non prévu`, `sans objet`, `—`), accents
  et majuscules ignorés. Même tolérance dans le tableau de bord. `/feature` continue d'écrire `terminé — <date>`.

## v4.15.0 — Mode jalon : plusieurs stories en autonomie, revue à la fin
Mettre à jour le plugin, puis `/top-factory:init` dans chaque projet (réécrit `.claude/settings.json`).

Retour de 100T : le travail s'arrêtait dès que l'humain n'était pas disponible, alors que la plupart des arrêts se
concluaient par « d'accord avec la recommandation ».
- **`/jalon <nom> <story>…`** : enchaîne jusqu'à quatre stories sur une branche `jalon/<nom>` avec la procédure de
  `/feature`. Un seul arrêt au départ (présentation du jalon), puis plus aucun jusqu'à la fin : les décisions requises
  sont appliquées **par défaut** (option recommandée) et tracées dans la spec, `docs/decisions.md`
  (`par défaut, à valider`) et le journal `docs/jalons/<nom>.md`. Branche poussée après chaque story ; à la fin,
  PR **en brouillon** et arrêt. `--resume <nom>` reprend après une interruption.
- **Règle « Mode jalon »** : cas de blocage limités (irréversible ou hors branche, secret manquant, `stack.json` ou
  `factory.json`, tests rouges après 2 boucles, écran sans design validé) ; le jalon continue avec les stories qui ne
  dépendent pas d'une story bloquée ; garde-fous et hooks inchangés ; rappel des réglages côté humain (accès Git,
  `--permission-mode auto`, machine éveillée, `--remote-control`).
- **Permissions** (`templates/settings.json`) : `git push` n'est plus en `ask` ; le push d'une branche `feature/*` ou
  `jalon/*` et `gh pr create --draft` sont autorisés. Les autres push suivent le mode d'approbation de la session ;
  push sur `main`, `master`, `develop` et push forcé restent bloqués par le hook `guard-bash`, la fusion reste humaine.

## v4.14.1 — Couches vides tolérées dans `ArchitectureTest` (`couche`, `couche-ddd`)
Mettre à jour le plugin. Projets en `couche` ou `couche-ddd` : `/top-factory:update-architecture-test`
(ou ajouter `.withOptionalLayers(true)` après `.consideringOnlyDependenciesInLayers()`).

- `layers_are_respected` échouait tant qu'une couche déclarée (Mcp, Listener, Infra…) n'avait aucune classe, alors que
  `scaffold.md` demande de ne pas les créer d'avance. Ajout de `.withOptionalLayers(true)` : les dépendances autorisées
  ne changent pas. Constaté sur 100T avec ArchUnit 1.5.1.

## v4.14.0 — Architecture `couche-ddd` (en couches + DDD pragmatique, couche puis module)
Mettre à jour le plugin. Projets existants : rien à faire (`couche` et `hexagonal` sont inchangées).

- **Nouvelle référence `couche-ddd`** : découpage par couche puis par module (`controller/<module>`, `service/<module>`,
  `domain/<module>`, `repository/<module>`…), entités JPA = agrégats sans setter public, value objects `@Embeddable`,
  services transactionnels, communication entre modules par la seule façade `service/<module>/<Module>Api` et ses DTO,
  référence par identifiant entre modules.
- **`ArchitectureTest`** : couches ancrées sur le package racine (pas de confusion avec `org.springframework.data.domain`),
  modules isolés (slices sur le deuxième segment), `<Module>Api` réservée aux services, entités et `@Embeddable`
  dans `domain`, pas de setter public sur une entité, `common` indépendant.
- **Hook `guard-architecture`** : règles `rules.conf` adaptées au découpage couche puis module (`@Setter`/`@Data`
  refusés dans le domaine) ; tests ajoutés dans `tools/test-hooks.sh`.
- **`/init-architecture`** : la recherche d'un module existant suit la structure de la référence (module en premier
  ou en deuxième segment).

### À faire dans un projet existant
- Rien. Pour **changer** l'architecture d'un projet (ex. 100T : `hexagonal` → `couche-ddd`), c'est une opération humaine :
  tag d'archive, suppression du code Java et de l'ancien `ArchitectureTest`, modification de `.claude/factory.json`
  à la main, puis `/top-factory:init-architecture <premier-module>`.

## v4.13.0 — Ordre recommandé du backlog, features en parallèle
Mettre à jour le plugin ; rien à faire dans les projets. Pour voir les fusions à jour : `git fetch origin <baseBranch>`.

- **Ordre recommandé** (règle unique `skills/backlog/scripts/recommend.cjs`) : une dépendance n'est satisfaite que
  **fusionnée** dans `origin/<baseBranch>` (plan présent) ; chaque story est prête, « prête dès la fusion de » ou
  « bloquée par » ; ordre par priorité, puis stories débloquées (chemin critique), puis estimation ; tri topologique,
  dépendances circulaires ou introuvables signalées.
- **Tableau de bord**, onglet Backlog : « À prendre maintenant » (3 stories, commande à copier), stories
  parallélisables (modules différents, `--worktree`), ordre complet ; rang et disponibilité sur chaque story.
- **`/backlog`** sans fichier : `node <kit>/skills/backlog/scripts/next-stories.mjs` (Node seul, rien d'écrit), même règle.
- **`/feature --story <id> --worktree`** : prépare un worktree voisin sur la branche de la story ; `/feature` accepte de
  démarrer dans un worktree secondaire ; une dépendance non fusionnée est signalée.
- **Avant la PR** (étape 5 bis) : rebase proposé si `origin/<baseBranch>` a avancé, contrôle des numéros de migration
  Flyway, fichiers partagés (`decisions.md`, schéma, backlog, design, `CLAUDE.md`) mis à jour sur la version à jour.
- **Règle « Features en parallèle »** : un worktree et une session par feature, stories prêtes de modules différents,
  deux à la fois au plus, `.env` copié par l'humain, application lancée dans un seul dossier à la fois.
- **Journal** : une session ouverte dans un worktree est rangée dans le projet principal (champ `worktree`).

## v4.12.0 — Moins d'allers-retours dans `/feature`
Mettre à jour le plugin. Projets existants : rien d'obligatoire ; `docs/decisions.md` se crée à la prochaine feature.
Projet qui utilise `multitenant-schema` sur l'ancien modèle (un seul champ de statut, 401 sans claim tenant) : comparer
avec la référence mise à jour.

Retour de CLI-01 sur 100T : six arrêts pour une feature backend, la plupart pour confirmer la proposition de l'agent.
- **Décision ou défaut** (règles communes) : seules les décisions requises (contrat, sécurité, irréversible, périmètre,
  contradiction) arrêtent ; le reste est appliqué et listé en une ligne, contestable.
- **Un seul tour par validation** : plus de « choix à confirmer » après les réponses de l'humain, sauf contradiction.
- **Registre `docs/decisions.md`** : les choix valables pour tout le projet ne se redemandent plus d'une feature à l'autre.
- **Revue** : chaque remarque marquée `auto` ou `décision` ; les `auto` sont corrigées sans arrêt, puis suite de tests
  complète ; la revue de suivi ne relit que les fichiers modifiés.
- **Clôture avant le verdict** : schéma d'architecture, reports dans le backlog, procédure d'exploitation et registre
  préparés sur la branche et validés avec le verdict ; texte de la PR fourni à la fin.
- **Architecte** : vérifications ajoutées (un champ par information, ressource technique résolue et jamais utilisée
  telle quelle, 401 / 403).
- **`auth-token`** : section « Validation du jeton » (algorithme imposé, `exp` et `kid` obligatoires, secret vérifié au
  démarrage, 401 / 403).
- **`multitenant-schema`** : `status` et `schema_state` séparés, codes `TENANT_MISSING` / `TENANT_UNKNOWN` /
  `TENANT_SUSPENDED` (403) et `TENANT_UNAVAILABLE` (503), contrainte de format du schéma, migration des tenants
  suspendus au démarrage, relance explicite d'un tenant `FAILED`, tests correspondants.

## v4.11.0 — Économie de tokens
Mettre à jour le plugin. Projets dont les maquettes intègrent des polices en base64 : les sortir dans
`docs/design/mockups/assets/fonts.css` et les charger par `<link rel="stylesheet" href="assets/fonts.css">` (une fois).

- **Polices des maquettes** : jamais en base64 dans une maquette (centaines de Ko relus à chaque lecture par un agent) ;
  un seul `mockups/assets/fonts.css` partagé, que le tableau de bord réintègre au rendu dans l'iframe isolée (test ajouté).
- **Règles communes** : comptes rendus courts (5 lignes puis les décisions), lecture partielle des gros fichiers,
  sous-agents un à la fois, `sonnet` pour les corrections mécaniques, `/clear` proposé à la fin d'une étape commitée.
- **`/design-project`, `/design-screen`** : corrections ordinaires avec le modèle `sonnet` ou directement avec Edit ;
  critique à deux évaluations seulement sur demande ou en fin de lot.

## v4.10.2 — `fhir` : retour du branchement sur 100T
Mettre à jour le plugin ; rien à faire dans les projets.

- Infrastructure FHIR validée sur 100T (HAPI FHIR 9.0.0, Spring Boot 4.2) ; la référence reste **non testée** jusqu'à
  la validation d'un premier fournisseur de ressources.
- Dépendance `hapi-fhir-caching-caffeine` (test) obligatoire avec le validateur (erreur HAPI-2200 sinon).
- Servlet `RestfulServer` chargé au démarrage ; pagination par `setDefaultPageSize` / `setMaximumPageSize` ;
  `FifoMemoryPagingProvider` déconseillé en multi-tenant.
- Sécurité : une `SecurityFilterChain` dédiée désactive la chaîne par défaut de Spring Boot (chaîne de repli à prévoir) ;
  401 par `BearerTokenAuthenticationEntryPoint` ; déclaration possible avant l'authentification du projet.
- Tests de bout en bout : `RANDOM_PORT` et vrai client HTTP (MockMvc ne passe pas par le servlet), `JwtDecoder` de test,
  Testcontainers si `multitenant-schema` est actif.

## v4.10.1 — `multitenant-schema` testée sur 100T
Mettre à jour le plugin. Projet qui utilise `multitenant-schema` : passer `spring.jpa.hibernate.ddl-auto` à `none`.

- Référence validée sur 100T (Spring Boot 4.2, Hibernate 7.4, Flyway 12) : statut **testée**.
- Noms corrigés : constantes dans `MultiTenancySettings` (plus dans `AvailableSettings` en Hibernate 7) ;
  `HibernatePropertiesCustomizer` dans `org.springframework.boot.hibernate.autoconfigure` en Spring Boot 4 ;
  ordre du filtre après `SecurityFilterProperties.DEFAULT_FILTER_ORDER`.
- **`ddl-auto: none`** au lieu de `validate` : la validation visait le schéma plateforme et aurait fait échouer le
  démarrage dès la première table d'un tenant. Le mapping est vérifié par les tests de persistance sur un schéma de tenant.
- `EntityManagerFactory` démarrée après les migrations (Flyway automatique étant coupé) ; indicateur de santé `tenancy`.

## v4.10.0 — Prérequis d'un SaaS de santé : multi-tenant, FHIR, événements de domaine
Mettre à jour le plugin. Projets existants : rien d'obligatoire ; les nouvelles intégrations s'ajoutent avec
`/top-factory:add-integration`.

- **Intégration `multitenant-schema`** (non testée) : un schéma PostgreSQL par client, choisi d'après le claim du JWT ;
  Hibernate multi-tenant (résolveur et fournisseur de connexions dans `config/tenancy`), Flyway piloté par le code
  (schéma plateforme puis chaque tenant), tâches planifiées qui bouclent sur les tenants, test d'isolement obligatoire.
  Le domaine et la couche application ignorent le tenant (règles du hook).
- **Intégration `fhir`** (non testée) : façade HL7 FHIR R4 avec HAPI FHIR sous `/fhir` — le domaine garde son modèle,
  des providers (`adapter/in/web/fhir`) n'appellent que des ports d'entrée et des mappers produisent les ressources ;
  tableau de correspondance type pour un établissement de soins (Patient, Encounter, Location pour les lits,
  MedicationRequest, Coverage, Invoice…), validation des ressources en test, accès protégé par JWT. HAPI FHIR et
  `org.hl7.fhir` interdits hors de la façade, d'un client tiers ou de la configuration.
- **Architecture hexagonale : DDD tactique complété.**
  - **Événements de domaine** : levés par l'agrégat (`domain/event`), publiés par le use case après la sauvegarde via
    un port (`adapter/out/event`), traduits en événements publics (`<module>.api.event`), écoutés après le commit par
    un listener de `adapter/in/module` dans une nouvelle transaction ; outbox recommandée pour les faits à ne jamais perdre.
  - **Carte des contextes** (`docs/architecture/context-map.md`) : relations entre bounded contexts (client-fournisseur,
    conformiste, couche anti-corruption), langage omniprésent par module.
  - Règles : une transaction modifie un seul agrégat ; référence entre agrégats par identifiant. Grille de revue et
    tests par couche complétés. `ArchitectureTest` inchangé.

## v4.9.3 — Tableau de bord : plus de blocage après une génération interrompue, sections repliables
Mettre à jour le plugin ; rien à faire dans les projets.

- Un verrou laissé par une génération interrompue (fenêtre fermée, poste mis en veille) empêchait le hook de relancer
  le tableau de bord : il ne se mettait plus à jour. Au-delà de 5 minutes, le verrou est ignoré et repris.
- Lancé par un hook, le tableau de bord écrit ses erreurs dans `~/.top-factory/dashboard.log` au lieu de les perdre.
- **Suivi d'un projet** : « Features du projet » et « À faire — backlog » sont repliables et **repliées par défaut**
  (titre et nombre toujours visibles) ; ce que tu ouvres reste ouvert, y compris après l'actualisation automatique.

## v4.9.2 — Hooks rapides sous Windows ; backlog : références qui ne vieillissent pas
Mettre à jour le plugin ; rien à faire dans les projets.

- **Hook `UserPromptSubmit` qui dépassait 15 s sous Windows** (mesuré : 28,5 s par demande sur Bibliothèque). Deux
  causes, corrigées :
  - le tableau de bord, lancé « en arrière-plan », gardait les descripteurs du hook sous Git Bash et Claude Code
    attendait la fin de sa génération. Il est maintenant lancé par PowerShell `Start-Process`, qui ne transmet rien
    (`TOP_FACTORY_DETACH=classic` revient à l'ancien lancement) ;
  - la génération lançait près de **600 programmes** (un `date`, un `basename`, un `jq`… par fichier), à 30-50 ms chacun
    sous Windows. Elle en lance **moins de 80** : dates de tous les fichiers en un `stat`, tous les documents et
    maquettes lus par un seul `jq`, commandes et agents du kit lus par un seul `awk`. Page identique (comparée champ
    par champ avant et après).
- Une seule génération à la fois (verrou `dashboard.lock`) ; une demande qui arrive pendant une génération la fait
  recommencer une fois à la fin. `/dashboard` attend la génération en cours avant d'ouvrir la page.
- Le hook lui-même lance 34 programmes au lieu de 55 par demande (champs lus sans programme intermédiaire).
- `dashboard.log` note la durée de chaque génération (diagnostic) ; `TOP_FACTORY_PROFILE=1` détaille les étapes.

- `sourceRef` (feuille et ligne de la story) est recalculé à chaque mise à jour : les lignes bougent d'une version du
  fichier à l'autre. Constaté sur Bibliothèque : la ligne 18 de la v1 (une sous-tâche) est BIB-15 dans la v2.
- Les notes ne citent plus de numéro de ligne ou de cellule, seulement des identifiants de story ou le contenu.

## v4.9.1 — Backlog : ce que le test sur Bibliothèque a montré
Mettre à jour le plugin ; rien à faire dans les projets (les champs ajoutés à `backlog.json` sont facultatifs).

- **Features faites avant l'import** : une story peut être reliée à une ou plusieurs features existantes sous un autre
  nom (champ `features`, par exemple `loan` pour « emprunter » et « rendre »), proposé par `/backlog` et rempli avec ton
  accord. La story apparaît « en partie faite », sa page mène à la feature existante, et `/feature --story` lit d'abord
  ce qui existe pour ne traiter que ce qui manque. La carte de la feature affiche les stories qu'elle couvre.
- **Stories écartées mémorisées** (`ignored`, avec la raison) : un doublon ou une story suspecte écartée à l'import ne
  revient plus à la mise à jour suivante, même dans une nouvelle session ; liste visible dans l'onglet Backlog.
- **Won't → « hors version »** : plus confondu avec une priorité basse ; pas compté « à faire », confirmation demandée
  avant de le démarrer.
- **Notes devenues fausses** après une mise à jour : correction proposée, appliquée seulement avec ton accord.
- **Bilan de `/backlog`** : la commande exacte pour pousser la branche (plus de commande inventée comme `/ship`), la
  branche d'où l'on venait, et une story qui part de zéro conseillée avant une story en partie faite.
- **Hook `UserPromptSubmit`** : la régénération du tableau de bord en arrière-plan est détachée de l'entrée standard du
  hook (sous Git Bash, elle pouvait faire dépasser le délai de 15 s).

## v4.9.0 — Backlog importé, une story = une feature
Mettre à jour le plugin ; rien à faire dans les projets. Le lecteur de backlog demande Node (déjà présent avec Angular).

- **`/backlog <fichier>`** : importe un backlog **Excel, CSV, Word, Markdown ou PDF**. Claude trouve la ligne d'en-tête
  et associe les colonnes (ID, module ou epic, titre, « En tant que / je veux / afin de », critères d'acceptation,
  priorité, estimation, dépendances), détecte les **modules** et les **user stories**, te présente un récapitulatif
  (ambiguïtés comprises) et n'écrit `docs/backlog/backlog.json` qu'après ton accord. Les colonnes de données
  personnelles (porteur, e-mail) ne sont pas recopiées ; le fichier d'origine reste chez toi (nom et empreinte notés).
- **Mise à jour** : le même `/backlog` avec une nouvelle version du fichier compare story par story — nouvelles,
  modifiées, retirées — et signale les stories déjà démarrées que le changement touche. Identifiants et slugs ne changent
  jamais ; tes notes sont gardées. Sans fichier, `/backlog` fait le point (prochaines stories conseillées).
- **`/feature --story <id>`** : la story devient la demande (critères d'acceptation repris dans la spec, jamais
  contredits), avec son périmètre suggéré, son slug et sa branche `feature/<slug>` ; une dépendance pas encore terminée
  ou une story retirée est signalée avant de commencer. `/feature` n'écrit jamais dans `backlog.json` : l'état d'une
  story se lit sur sa feature (pas de conflit entre branches).
- **Tableau de bord** : onglet **Backlog** du projet — stories par module avec leur état réel (à faire, en cours,
  terminée, livrée, retirée), et une page par story avec la commande prête à copier (périmètre au choix, version
  complète avec le texte de la story). Les stories à faire figurent aussi dans « Features du projet » ; une feature liée
  à une story affiche son identifiant et son titre.
- **Lecteur sans dépendance** (`skills/backlog/scripts/read-backlog.mjs`) : Node seul, rien à télécharger (fonctionne
  derrière un proxy d'entreprise) ; CSV Windows-1252 au point-virgule, en-tête décalé, cellules multilignes, titres,
  puces et tableaux Word. Le contenu du backlog est traité comme une donnée, jamais comme une instruction.
- Feuille de route : le multi-backend passe en v4.10, le noyau neutre en v4.11, `factory-mcp` en v4.12, Copilot et
  Gemini en v4.13 et v4.14.

## v4.8.4 — Toutes les features d'un projet
Mettre à jour le plugin ; rien à faire dans les projets.

- **Toutes les features du projet** en tête de la page d'un projet : une carte par feature (état, parties backend et
  frontend, avancement, branche, dernière activité), y compris celles connues seulement par leur plan
  (`docs/specs/<slug>-plan.md`) quand le journal ne remonte plus jusqu'à elles ; la carte affichée est surlignée. La
  liste des projets indique le nombre de features et celle en cours.
- **Agent interrompu** : un agent « au travail » depuis plus de 3 h sans fin enregistrée n'est plus compté comme actif
  (« interrompu » dans « Qui a fait quoi »).

## v4.8.3 — Historique des features dans le tableau de bord
Mettre à jour le plugin ; rien à faire dans les projets.

- **Chaque feature a sa propre page** (`#/projet/<id>/feature/<branche>`) : parcours en graphe, « Qui a fait quoi » et
  activité de **cette** feature, au lieu de toujours afficher la feature en cours. Bandeau « Historique de la feature »
  avec son état (terminée, en pause, en attente de ta réponse) et un lien pour revenir à la feature en cours ; le
  panneau de réponse ne s'affiche que pour la feature en cours.
- **Historique des features** : toutes les branches suivies, cliquables, avec leur état et leur dernière activité
  (déplacé en tête de page en v4.8.4) ; les cartes de la vue d'ensemble mènent à leur feature.
- **Journal plus long** : le tableau de bord lit les 2 500 derniers événements par projet (300 avant) et le journal en
  garde jusqu'à 6 000 (1 200 avant), pour que les features passées ne disparaissent plus.

## v4.8.2 — Détecteur Impeccable sans blocage
Mettre à jour le plugin, puis relancer `/top-factory:init` dans les projets (permissions mises à jour). Conseillé :
`npm install -g impeccable`.

- Détecteur lancé avec `npx --yes impeccable detect` (plus de blocage sur la question de téléchargement) ; installé
  globalement, `impeccable detect` suffit.
- Permissions du kit : le détecteur Impeccable est autorisé sans demande à chaque contrôle.
- Fausses alertes certaines ou exceptions admises : `impeccable hooks ignore-value`, signalées dans le bilan.
- Sur une proposition, le bilan sépare les alertes propres à la proposition de celles héritées de la version validée.

## v4.8.1 — Point d'arrêt design dans /fix-bug, processus arrêtés, scores détaillés
Mettre à jour le plugin ; rien à faire dans les projets.

- **`/fix-bug` : point d'arrêt design** — une correction qui change un choix de design déjà fait (bibliothèque, design
  ou jetons validés, palette d'un thème, structure d'un écran, mode de thème) passe d'abord par une proposition à
  comparer dans l'onglet Design ; le code n'applique que la version choisie. (Constaté sur Bibliothèque : la palette
  sombre avait été ajoutée au design system validé sans proposition.)
- **Processus en arrière-plan** : tout serveur lancé par un agent (`ng serve`, `spring-boot:run`, navigateur de capture…)
  est arrêté avant de rendre la main, port vérifié libre (règle commune et agents). (Constaté : un `ng serve` resté
  actif sur le port 4300.)
- **Contrôle qualité** : quand un audit Impeccable est fait avant et après, le bilan donne le score par dimension avant
  / après, pour voir ce qui a progressé même quand le total bouge peu.

## v4.8.0 — Qualité du frontend : Impeccable, thème clair et sombre
Mettre à jour le plugin. Recommandé : installer Impeccable (`/plugin marketplace add pbakaus/impeccable`, puis
`/plugin install impeccable@impeccable`). Dans un frontend existant : `/top-factory:fix-bug` pour appliquer les règles de
thème et d'accessibilité (voir l'audit Impeccable de l'écran principal).

- **Contrôle qualité avec Impeccable** (skill `design`, « Contrôle qualité (Impeccable) ») : avant chaque proposition de
  design (`/design-screen`, `/design-system`, `/design-improve`, `/design-project`, étape Design de `/feature`) et
  avant la revue des écrans codés. Corrections **ordinaires** appliquées directement et listées ; changements
  **critiques** (bibliothèque ou grille, design ou jetons validés, structure d'un écran, mode de thème) écrits **à côté**
  de l'actuel (`mockups/<écran>.proposition.html`, `proposal` dans `design.json`), jamais en silence. Contexte donné à
  Impeccable : `docs/design/design-system.md` ; les choix `front-ui` restent ceux de l'humain. Installation proposée par
  `/init`, `/add-frontend` et les commandes de design si le plugin manque.
- **Comparer et choisir dans le tableau de bord** : l'actuel et la proposition côte à côte (écran ou design system),
  réponses prêtes à copier « Garder l'actuel » ou « Adopter la proposition » ; écrans marqués « Proposition à comparer ».
- **Thème clair et sombre conçu** (skill `angular-conventions`) : bascule Auto / Clair / Sombre, mode sombre piloté par la
  classe `app-dark` (PrimeNG : `darkModeSelector: '.app-dark'`, jamais `system`), fond et texte sur des jetons qui
  suivent le thème, pas de flash au chargement, contraste AA dans les deux ; design system et maquettes couvrent les
  deux thèmes ; `/add-frontend` crée le service et la bascule.
- **Accessibilité** : focus après disparition d'un élément ou rechargement, `role="alert"` de PrimeNG neutralisé pour un
  bandeau d'information, mouvement réduit, 44 px au toucher sur mobile, croix native du champ de recherche.
- **Erreurs** : jeton `SKIP_ERROR_TOAST` (404, 409, 503…) pour qu'une erreur affichée par l'écran ne soit jamais
  notifiée deux fois.
- **Données simulées** : un seul état partagé (`core/mock/mock-db.ts`), et le mode `mock` démarre connecté avec un
  utilisateur fictif (`?as=<rôle>`) pour les captures et audits visuels.
- **Verdict frontend** : bilan du contrôle qualité et liste de vérifications à faire dans le navigateur (parcours,
  erreurs, clavier, mobile, thèmes, rôles).
- **`/design-improve`** : demandes courantes prêtes (plus sobre, plus affirmé, épurer, typographie, couleurs, mobile, mode
  sombre…) ; **`/design-system`** part du frontend existant s'il n'y a pas encore de design system.
- Reprise d'une partie (`--resume`) : la factory ne choisit jamais seule la branche.
- Tests : 285 scénarios en mode copie, 288 en mode plugin.

## v4.7.1 — Vue d'ensemble simple et générale
Mettre à jour le plugin, puis dans chaque projet : `/top-factory:architecture simplifier la vue d'ensemble selon le
nouveau modèle`.

- **Vue d'ensemble de l'architecture** : un schéma simple, lisible sans connaître le code — zones de gauche à droite
  (Utilisateurs → Applicatif → Backend → Données), services externes à part, une flèche entre zones, le mécanisme de
  sécurité sur la flèche Applicatif ↔ Backend, un emoji par élément, 20 éléments au plus. Modèle Mermaid fourni à
  l'architecte ; le détail (modules, couches, flux) reste dans les sections suivantes.
- **Schémas accordés au tableau de bord** : thème sobre (zones neutres, éléments indigo) en clair comme en sombre ; un
  schéma large se réduit pour tenir dans la page, sans jamais dépasser sa taille naturelle.
- **Téléchargement de l'afficheur derrière un proxy** : dernier essai par PowerShell sous Windows (proxy du système et
  ses identifiants), toujours avec vérification de l'empreinte.

## v4.7.0 — Lisibilité : tableau de bord et schémas
Mettre à jour le plugin, puis `/top-factory:dashboard` (installe l'afficheur de schémas au premier lancement) et, dans
chaque projet, `/top-factory:architecture` pour obtenir le schéma global.

- **Schémas Mermaid** : `/architecture` — l'architecte propose le schéma global du projet (`docs/architecture/overview.md` :
  vue d'ensemble, modules, couches du backend, flux principaux, décisions, historique) à partir des choix de
  l'initialisation ; statut proposé → validé ; mise à jour proposée après `/add-integration`, `/add-mcp-server`,
  `/add-frontend`, ou sur demande. Chaque plan contient une section **« Schémas »** (composants touchés, séquence du cas
  principal). Onglet **Architecture** dans le tableau de bord ; schémas de la feature sur la page du projet.
- **Afficheur Mermaid** (v11.17.2, licence MIT) téléchargé **une seule fois** dans `~/.top-factory/vendor/`, empreinte
  SHA-256 vérifiée, puis utilisé hors ligne ; mode `strict` ; sans lui, les schémas s'affichent en texte.
  `dashboard.sh --vendor` le télécharge à la demande ; `TOP_FACTORY_VENDOR=off` désactive le téléchargement automatique.
- **Parcours en graphe** de chaque feature : tronc commun (branche, spec, plan), voies backend et frontend parallèles,
  qui se rejoignent à l'intégration puis la PR ; état de chaque voie lu dans la section « Avancement » du plan
  (terminé, en cours, à faire, hors périmètre), y compris sur une branche de reprise (`--resume`).
- **Projets actifs et feature en cours** mis en avant (badges, tri, agent au travail et depuis quand).
- **Qui a fait quoi** : pour chaque agent, durée, fichiers modifiés (nouveau hook `PostToolUse` → `events.sh file`,
  chemins seulement) et sa ligne **« Bilan : »**, que chaque agent écrit désormais en fin de réponse — seule partie de
  ses messages gardée (la première ligne des messages n'est plus enregistrée).
- **Documents** : rendu Markdown enrichi (tableaux alignés et à « | » dans le code, blocs de code avec langage, texte
  barré, liens automatiques, schémas) ; contrats d'API (`docs/api/`) et architecture listés ; **PDF** soigné (A4,
  en-tête projet et date, sommaire, numéros de page, sans coupure au milieu d'un tableau, d'un code ou d'un schéma,
  toujours en clair même en thème sombre).
- Documentation : README, page Documentation (« Schémas, parcours et historique »), feuille de route.
- Tests : 283 scénarios en mode copie, 286 en mode plugin.

## v4.6.0 — Sécurité et fiabilité
Mettre à jour le plugin. Dans un projet existant :
- relancer `/top-factory:init` (ou `install.sh`) : `.gitignore` est complété si les `.env` n'y sont pas ignorés, et
  un `.env` encore suivi par Git est signalé ;
- demander à Claude d'installer les tests modèles des secrets (skill `conventions`, socle, section Configuration) ;
- `/top-factory:add-ci`, puis rendre le contrôle obligatoire sur `develop` et `main`.

- **Jamais de `.env` dans Git** : les hooks refusent `git add .env` (seul `.env.example` passe), tout commit qui
  contient un `.env`, et une modification de `.gitignore` après laquelle `.env` n'est plus ignoré. L'installation
  complète `.gitignore` et signale un `.env` déjà suivi.
- **Commit sûr** : `git add -A`, `git add .`, `git add -u` et `git commit -a` sont refusés ; les fichiers s'ajoutent un
  par un et la liste est montrée avant le commit (`/feature`, `/fix-bug`, règle commune).
- **Socle des secrets** : `.env` lu au démarrage par `spring.config.import` (racine recommandée, format
  `.properties`), aucune valeur par défaut pour un secret, `.env.example` sans valeur ; tests modèles
  `ApplicationYamlSecretsTest` (valeurs par défaut de secrets, secrets en clair, identifiants dans une URL, liste
  d'exceptions commentée) et `RepositorySecretsHygieneTest` (aucun `.env` suivi, `.gitignore`, `.env.example` sans
  valeur et complet ; Git requis en CI), installés par `/init-architecture`.
- **`/add-ci`** : CI GitHub Actions ou GitLab CI (backend `./mvnw verify` avec Testcontainers, frontend lint, build,
  tests), variables exigées au démarrage remplies de valeurs de test générées, et la marche à suivre pour la rendre
  obligatoire.
- **Configuration illisible signalée** au démarrage (`settings.json`, `settings.local.json`, `stack.json`) : Claude Code
  ignorerait ses permissions sans rien dire.
- **Commandes proposées à l'humain** : pas de chemin Windows avec `\` après `!` (Git Bash), `Invoke-RestMethod` ou
  `curl.exe` sous PowerShell, `Get-Credential` plutôt qu'un mot de passe en clair ; procédure de test de fin de partie
  cohérente avec la spec ; action GitHub refusée → texte prêt à coller.
- Permissions : lecture de `git ls-files`, `git check-ignore`, de la liste des processus (`tasklist`, `ps`, `jps`).
- Feuille de route : v4.7 lisibilité (tableau de bord et schémas), v4.8 qualité du frontend, v4.9 multi-backend.
- Tests : 275 scénarios en mode copie, 278 en mode plugin.

## v4.5.1 — Cache et MCP seulement là où c'est utile
Mettre à jour le plugin. Dans un projet existant, déclarer les modules concernés dans `.claude/stack.json`, par
exemple `"modules": { "redis": ["catalog"], "mcp": ["catalog"] }` (sans ce champ, rien ne change).

- **Modules concernés** (`modules` dans `stack.json`) : à l'ajout d'une intégration (`/add-integration`) ou du serveur
  MCP (`/add-mcp-server`), la factory liste les modules et te demande lesquels en ont besoin (« aucun pour le moment »
  est valable) ; rien n'est coché par défaut.
- **Hook d'architecture** : une bibliothèque d'intégration (Redis, `@Cacheable`…) ou un outil MCP (`@McpTool`) utilisé
  dans un module absent de la liste est refusé, avec un message qui dit quoi faire ; la configuration globale reste
  autorisée. Chaque session annonce les modules de chaque intégration et du serveur MCP.
- **Pas tout en cache, pas de MCP par principe** : règle commune, spec-writer, architecte et relecteur — un cache se
  justifie dans la spec (lecture fréquente et coûteuse, retard acceptable), un outil MCP aussi ; sinon, question ouverte
  avec recommandation, et c'est toi qui décides. Le relecteur classe un cache ou un outil MCP injustifié en MAJEUR.
- Tests : 258 scénarios en mode copie, 261 en mode plugin.

## v4.5.0 — Design au choix, code par parties
Rien à faire dans un projet existant : mettre à jour le plugin (`/plugin marketplace update top`, puis `/plugin`).
Pour enregistrer l'outil de design du projet : `/top-factory:design-link <url>`.

- **Design facultatif** : après le plan, `/feature` ne lance plus le designer d'office. La factory regarde ce qui
  existe (écrans déjà codés, designs validés, outil du projet), fait une **recommandation** écran par écran, et tu
  choisis : designer de la factory, design externe (Claude Design ou Figma) ou **sans design** (le frontend suit le
  design system et les écrans existants ; source `aucun`, visible dans l'onglet Design).
- **Outil de design enregistré une fois**, dans le bloc `design` de `.claude/stack.json` (`tool`, `link`) :
  `/design-link <url>` l'écrit avec ton accord ; il est annoncé à chaque session et l'onglet Design affiche un bouton
  « Ouvrir dans Claude Design / Figma ». Le lien d'un écran précis reste possible dans `design.json`, facultatif.
  Avec Claude Design ou Figma, l'agent `designer` reporte ton design au lieu d'en proposer un ; le serveur MCP de
  l'outil sert s'il est branché (jamais requis), sinon ton export ou tes captures. Le projet épinglé par `/design-sync`
  (`.design-sync/config.json`) est seulement lu, pour proposer son lien.
- **`/design-project`** : design en début de projet — design system et tout ou partie des écrans prévus, validés lot
  par lot ; l'architecte aligne ensuite chaque contrat d'API sur les écrans validés et signale les écarts.
- **Code par parties** : au plan, tu choisis l'ordre — les deux ensemble, **backend d'abord** (l'API se teste pour de
  vrai avant l'interface) ou **frontend d'abord** (données simulées). Chaque partie va jusqu'à ses tests, sa revue, ton
  verdict et son commit. L'avancement est noté dans `docs/specs/<slug>-plan.md` (section « Avancement ») ;
  `/feature --resume <slug> --front` (ou `--back`) reprend la suite, sur une **nouvelle branche** si la première partie
  est déjà fusionnée — y compris sur le poste d'un autre développeur.
- **Autorisations lisibles** : nouveau hook `PermissionRequest` (journal seulement, aucune décision) ; le tableau de bord
  et la notification disent ce que Claude demande — « modifier le fichier … », « lancer la commande « npm install » » —
  sans jamais le contenu ni les arguments sensibles, et expliquent comment répondre dans la session (1 · oui, 2 · oui et
  ne plus demander, 3 · non). Le tableau de bord ne répond jamais à ta place.
- Documentation : README, règles, page Documentation du tableau de bord (workflow, design, « Backend et frontend
  séparés », autorisations), feuille de route (multi-backend décalé en v4.6).
- Tests : 248 scénarios en mode copie, 251 en mode plugin.

## v4.4.2 — Les validations sont toujours repérées
Rien à faire dans un projet existant : mettre à jour le plugin.

- **Correctif** : le panneau « Ta réponse » et la notification « ta validation est requise » n'apparaissaient que si
  Claude écrivait le symbole « ⏸ » ; il écrivait souvent « je m'arrête en attendant ta validation » sans lui.
  - Règle commune et commandes : à chaque arrêt, le message **se termine par une ligne « ⏸ … »** qui dit ce qui est
    attendu (« ⏸ En attente de ta validation : le design des écrans … ») ; tous les arrêts de `/feature` sont marqués.
  - Le journal reconnaît aussi une demande explicite **à la fin** du message (« en attendant ta validation »,
    « tu valides ? »…) ; le détail reprend la dernière ligne « ⏸ ».
- **Onglet Design** : quand des écrans ou le design system attendent ta validation, le panneau de réponse s'affiche
  en haut de l'onglet et sur la page de chaque écran proposé.
- **« Agent inconnu »** : un agent repris (sans `agent_type` dans le hook) est retrouvé par son identifiant
  (`agent_id`) ; à défaut, libellé neutre « Un agent a terminé ».
- **Panneau de réponse** : l'actualisation automatique se met en pause tant qu'il est affiché (elle effaçait le choix en
  cours) ; l'état « Attend ta validation » de l'en-tête du projet devient un bouton qui mène au panneau.
- Tests : 239 scénarios en mode copie, 242 en mode plugin.

## v4.4.1 — Le tableau de bord tient les gros volumes
Rien à faire dans un projet existant : mettre à jour le plugin ; la page se régénère au prochain événement
(ou `/top-factory:dashboard`).

- **Correctif** : le tableau de bord restait vide dès que les specs, les maquettes ou l'historique devenaient longs.
  Les données passaient par la ligne de commande de `jq`, limitée à 32 000 caractères environ sous Windows (128 Ko par
  argument sous Linux). Elles passent désormais par des fichiers temporaires.
- En cas d'échec, la page précédente est conservée et la cause est écrite dans `~/.top-factory/dashboard.log`
  (un projet illisible est ignoré au lieu de vider toute la page).
- `angular-conventions` : intercepteur simulé en classe (`HTTP_INTERCEPTORS` + `withInterceptorsFromDi()`), placé en
  dernier pour que les erreurs simulées traversent les vrais intercepteurs (retour de Bibliothèque).
- Test de non-régression : spec de 300 Ko et 300 événements.

## v4.4.0 — Design et frontend autonome
**À faire dans un projet existant** : rien d'obligatoire. Pour un frontend déjà créé, demander à Claude d'ajouter le
mode données simulées (section « Données simulées » d'`angular-conventions`) ; pour démarrer le design :
`/top-factory:design-system`.

### Design
- Nouvel agent **`designer`** et skill **`design`** : design system, fiche et **maquette HTML autonome** par écran dans
  `docs/design/`, registre `docs/design/design.json` (statuts **proposé → validé → implémenté → intégré**, source
  `factory`, `claude-design` ou `figma`, lien). Aucun écran n'est implémenté sans design validé.
- Commandes **`/design-system`**, **`/design-screen <écran>`**, **`/design-improve <écran> <demande>`**,
  **`/design-link <url> [écran]`**, chacune avec arrêt « ⏸ » pour ta validation. Claude Design s'utilise par ses
  commandes de Claude Code (`/design`, `/design-sync`) puis `/design-link` ; Figma par lien (et serveur MCP Figma s'il
  est branché).
- `frontend-dev` vérifie avant d'écrire un écran : il existe déjà (intégration de l'API seulement) → design validé
  (implémentation fidèle) → sinon arrêt, le design passe d'abord par `designer`. `reviewer` vérifie la fidélité.

### Frontend sans backend
- L'architecte écrit le **contrat d'API** de la feature dans `docs/api/<slug>.md` (DTO, erreurs, exemples JSON) :
  référence commune des deux équipes.
- **`/feature … --front`** (ou `--back`) : périmètre d'une équipe ; spec et contrat réutilisés par l'autre équipe.
- **Données simulées** Angular : `core/mock/` (intercepteur, `mockProviders`), jeux de données `src/mocks/<feature>/`,
  configuration **`mock`** avec `fileReplacements` — aucun code simulé dans les builds normal et de production
  (`/add-frontend` le met en place). `guard-frontend` refuse un import de données simulées hors de `core/mock/`.
- **`/integrate <feature>`** : branche les écrans sur la vraie API, vérifie le contrat, revue et verdict avant commit.

### Tableau de bord
- Onglet **Design** par projet : design system, écrans par feature avec statut, source et **aperçu de la maquette**
  (affichée isolée, sans script : un script dans une maquette ne s'exécute pas), page de chaque écran (maquette, fiche,
  lien Figma ou Claude Design, Imprimer / PDF).
- Process des features : étapes **Design** (agent `designer`, ta validation) et **Intégration API** (`/integrate`) ;
  réponse prête pour valider le design. Le journal reconnaît les commandes de la factory (nom et périmètre seulement,
  jamais le texte de la demande).
- Documentation : sections **Design des écrans** et **Frontend sans backend**.
- Tests : 233 scénarios en mode copie, 236 en mode plugin.

## v4.3.2 — Documents et réponses dans le tableau de bord
**À faire dans un projet existant** : `/top-factory:init` (mise à jour) pour la nouvelle règle de lecture des `.env`
dans `.claude/settings.json`.

- **Documents dans la page** : les 20 specs et plans les plus récents de `docs/specs/` et le `CLAUDE.md` du projet
  s'affichent mis en forme (titres, listes, tableaux, code, sommaire), avec **Imprimer / PDF** (mise en page
  d'impression dédiée) et **Ouvrir le fichier**. Tout le texte est échappé : aucun HTML d'un document ne s'exécute.
- **Répondre à une validation** : sur la page du projet, réponses prêtes selon l'étape (spec, plan, verdict de la
  revue) — « Valider et continuer », « Valider avec remarques », « Demander des corrections » —, champ pour les
  remarques, aperçu et bouton **Copier la réponse** à coller dans la session Claude ; lien direct vers le document à
  relire. La page ne parle jamais à Claude : rien ne part sans toi. Pas d'actualisation pendant la saisie.
- Documentation : section **Répondre à une validation**, dont **Remote Control** (`/remote-control`, `claude --rc`)
  pour répondre depuis le téléphone.
- **`/fix-bug`** : arrêt « ⏸ verdict » après la revue, comme `/feature` : aucun commit sans ton accord.
- **`.env.example` lisible** : la règle de permission `Read(./.env.*)` est remplacée par une liste précise (`.env`,
  `.env.local`, `.env.*.local`, `.env.dev`, `.env.development`, `.env.test`, `.env.prod`, `.env.production`,
  `.env.staging`) et `guard-files` refuse désormais aussi la **lecture** de tout autre `.env.*`, sauf `.env.example`.
- Tests : 225 scénarios en mode copie, 228 en mode plugin.

## v4.3.1 — Notifications utiles, thème au choix, leçons de l'authentification
**À faire dans un projet existant** : rien. Ceux qui ont déjà un `~/.top-factory/config.json` peuvent remplacer
`"turn_end"` par `"task_done", "handoff"` dans `notifications.events` (l'ancien nom reste compris).

- **Notifications seulement quand c'est utile** : `validation` (ta décision est nécessaire), `permission`,
  `task_done` (Claude a vraiment fini : **aucun agent encore au travail** et tâche d'au moins `minTaskSeconds`, 30 s
  par défaut) et `handoff` (un agent passe la main à un autre ; pas de doublon si le même agent repart dans les
  2 minutes). Avant, chaque fin de tour notifiait, même quand des agents travaillaient encore en arrière-plan.
- **Messages explicites** : titre « <projet> · ta validation est requise / autorisation demandée / travail terminé /
  relais entre agents », et une phrase qui dit quoi faire et sur quelle feature (« Ta décision est nécessaire : relis
  le plan technique de « authentication », puis réponds pour que Claude continue. »). Toujours sans texte de Claude.
- Nouveau hook `UserPromptSubmit` : enregistre qu'une demande a été faite (jamais son texte), pour mesurer la durée
  d'une tâche et savoir qu'une validation a été donnée.
- **Tableau de bord** : choix du thème **Auto / Clair / Sombre**, mémorisé ; « Claude travaille » quand une demande est
  en cours ou que des agents travaillent encore ; une validation donnée sort de l'état « ta validation ».
- **Option `auth-token`** (`cookie-httponly`) : pièges vérifiés sur Bibliothèque ajoutés à la fiche — contournement
  CSRF par un en-tête non `Bearer`, cookie `XSRF-TOKEN` écrasé à la connexion, `Secure`/`SameSite` sur ce cookie,
  `WWW-Authenticate` sur tout 401, `permitAll` limité à la bonne méthode, limite du compte désactivé.
- Tests : 216 scénarios en mode copie, 219 en mode plugin.

## v4.3.0 — Tableau de bord et notifications
**À faire dans un projet existant** : rien (les hooks viennent du plugin). Facultatif : régler les notifications avec
`/top-factory:dashboard notifications`.

- **Journal d'activité** (`hooks/scripts/events.sh`), alimenté par les hooks `SessionStart`, `SessionEnd`,
  `SubagentStart`, `SubagentStop`, `Stop`, `Notification` et par les `git commit` / `git push` : un fichier
  `~/.top-factory/events/<projet>.jsonl` par projet (1 000 derniers événements) et un registre `projects.json`.
  Un arrêt « ⏸ » d'une commande devient une **validation requise** ; une demande d'autorisation, une **autorisation
  demandée** ; une fin de tour, **à toi de jouer**. Les projets sans factory ne sont pas suivis.
- **Tableau de bord** (`hooks/scripts/dashboard.sh`, commande `/dashboard`) : page HTML locale et autonome (aucun
  serveur, aucune ressource externe, icônes Lucide intégrées), thème clair et sombre, trois vues :
  - **Vue d'ensemble** : accueil personnalisé, indicateurs, « Ça t'attend » (phrases explicites : « Claude attend que
    tu valides le plan technique de authentication »), features en cours avec leur progression, activité récente ;
  - **Projets** puis **page d'un projet** : le **process de la feature** (Branche → Spec → Plan → Code → Tests → Revue →
    Commit → Pull Request ; process court pour une branche `fix/`), déduit de l'activité des agents, avec l'étape en
    cours, les validations attendues et les étapes non utilisées ; activité, specs, informations, autres branches ;
  - **Documentation** : principe, workflow, démarrage, **commandes et agents lus dans le kit installé** (toujours à
    jour), garde-fous, fichiers du projet, notifications, dépannage.
  Actualisation toutes les 15 s (sauf sur la documentation), en pause à la demande, position de lecture conservée.
  `--prune` retire les projets disparus.
- **Notifications** : système (Windows, macOS, `notify-send`) et **ntfy** (téléphone, serveur public ou personnel,
  jeton dans `TOP_FACTORY_NTFY_TOKEN`) ; événements notifiés réglables dans `~/.top-factory/config.json`
  (défaut : validation, autorisation, fin de tour). Le texte se limite au projet, à l'étape et à la branche.
- Les hooks du journal ne bloquent jamais Claude et n'écrivent rien sur la sortie standard.
- Tests : 209 scénarios en mode copie, 212 en mode plugin.

## v4.2.2 — JWT en cookie HttpOnly par défaut
**À faire dans un projet existant** : rien si l'authentification n'est pas encore écrite (le profil `top` choisit
désormais `cookie-httponly`). Un projet qui garde le jeton dans `sessionStorage` déclare
`"conventions": { "auth-token": "session-storage" }` dans `.claude/stack.json`.

- Nouvelle option **`auth-token`** (backend et frontend) : `cookie-httponly` — cookie `HttpOnly; Secure;
  SameSite=Strict; Path=/api`, CSRF (`XSRF-TOKEN` / `X-XSRF-TOKEN`, dispense pour les requêtes `Authorization: Bearer`),
  `auth/me` et `auth/logout`, aucun jeton côté JavaScript — ou `session-storage`. Profil `top` : `cookie-httponly`.
- `angular-conventions` (Authentification), socle backend et grille du `reviewer` renvoient à l'option.
- `guard-frontend` : un seul message pour `HttpClient` dans une page (règle « composant ») ; `/add-frontend` désactive
  les analytics du CLI.

## v4.2.1 — Retours du premier essai de `/add-frontend`
Rien d'obligatoire dans un projet existant : mettre à jour le plugin. Facultatif : ranger une page placée hors de `pages/`
(ex. `features/home/home.ts` → `features/home/pages/home.ts`).

- `guard-frontend` : `HttpClient` refusé dans **tout composant, directive ou pipe** (décorateur trouvé dans le fichier),
  quel que soit son dossier ; avant, la règle ne visait que `pages/`, `ui/` et `shared/` (une page d'accueil rangée
  dans `features/home/` passait).
- `/add-frontend` : page d'accueil rangée dans `features/home/pages/` ; seuil d'avertissement du bundle initial relevé
  à 800 kB avec PrimeNG (le thème dépasse les 500 kB par défaut).
- `rules.conf` du frontend : en-tête corrigé (lu par `guard-frontend.sh`).

## v4.2.0 — Le frontend Angular
**À faire dans un projet existant** : rien d'obligatoire. Pour créer le frontend d'un projet qui n'en a pas :
`/top-factory:add-frontend`. Les nouvelles permissions (`npx ng build/test/lint`, `npm view`) arrivent avec
`/top-factory:init` (mise à jour), qui réécrit `.claude/settings.json`.

### `/add-frontend`
- Crée l'application Angular : **dossier, nom et version d'Angular au choix** (`latest` ou une version majeure, avec
  contrôle de la version de Node), bibliothèque d'interface de `front-ui`, `angular-eslint`, proxy de développement,
  structure `core/` (intercepteur d'erreurs, en-tête) · `shared/` · `features/` ; build, lint et tests vérifiés ;
  déclaration du dossier dans `factory.json` par `install.sh --frontend`.
- L'authentification et les écrans métier passent par `/feature` (validation complète des agents).

### Conventions frontend
- `angular-conventions` réécrit (socle) : structure par feature, règles de dépendance, composants (signals, `@if`/`@for`,
  `inject()`, OnPush), services HTTP (URL relatives), **authentification JWT** (signal + `sessionStorage`, jamais
  `localStorage` ; intercepteur limité à `/api` ; 401 → déconnexion ; message de connexion générique), erreurs
  `ProblemDetail`, tests (Vitest ou Karma selon le projet), vérifications avant de rendre la main.
- Nouvelles options : **`front-ui`** (`primeng-bootstrap` — PrimeNG + grille et utilitaires Bootstrap, `material`,
  `aucune`) et **`front-forms`** (`reactive`, `signal`). Profil `top` : `primeng-bootstrap`, `reactive`.

### Garde-fous
- Nouveau hook **`guard-frontend`** : règles de `angular-conventions/references/rules.conf` (pas de `HttpClient` dans
  `pages/`, `ui/`, `shared/` ; `ui/` sans service de données ; `shared/` et `core/` indépendants des features ; jeton
  jamais dans `localStorage` ; aucune URL d'API absolue) et interdiction d'importer une autre feature (chemins résolus).
- `post-edit-check` : **vérification des types** (`tsc --noEmit`) après chaque `.ts` du frontend, bloquante en cas d'erreur.
- `check-references.sh` repère aussi `cd frontend` / `cd backend` écrits en dur ; vérifie `rules.conf` du frontend.

### Agents
- `frontend-dev` réécrit (`<frontend>`, options `front-*`, ordre d'implémentation, `ng build` + lint) ;
  `architect`, `test-writer` et `reviewer` chargent `angular-conventions` et couvrent le frontend ;
  `/feature` s'arrête si une feature a une interface sans frontend.

### Tests
- `test-hooks.sh` : 183 scénarios en mode copie, 186 en mode plugin.

## v4.1.2 — Le dossier `.claude/` ne se supprime plus en bloc
Rien à faire dans un projet existant : mettre à jour le plugin.

- `guard-bash` bloque la suppression du dossier `.claude/` entier ou de ses fichiers par motif (`git rm -r .claude`,
  `rm -rf .claude`, `Remove-Item -Recurse .claude`, `git rm .claude/*.json`…) : `factory.json`, `stack.json` et
  `settings.json` disparaissaient avec lui sans que la règle de verrou, qui cherche le nom `factory.json`, ne le voie.
  Supprimer un fichier précis reste possible (avec l'accord de l'humain).
- Constat sur Bibliothèque : les trois fichiers du projet supprimés et indexés deux fois, cause encore inconnue.

## v4.1.1 — Retours du premier essai de `/top-factory:init`
**À faire dans un projet existant** : si `.claude/factory.json` indique `"frontend": "frontend"` alors que le projet
n'a pas de frontend, remplacer à la main par `"frontend": null` (Claude ne modifie pas ce fichier).

- **Frontend absent** : sans frontend détecté ni demandé, `factory.json` indique `"frontend": null` au lieu d'une valeur
  par défaut silencieuse ; le démarrage annonce « aucun frontend ». `--frontend` accepte un dossier encore à créer et
  peut renseigner plus tard un frontend `null` (le backend, lui, doit exister).
- **Projet déjà initialisé** : `--detect` signale l'`ArchitectureTest` existant ; `/top-factory:init` ne propose alors pas
  `/init-architecture`, qui refuse en outre un module déjà présent (un module existant évolue par `/feature`).
- **Clôture d'init** : commit dans une branche partie de la branche d'intégration à jour, fichiers ajoutés explicitement,
  jamais `settings.local.json` ; Claude signale un index déjà chargé.
- Tests : 162 scénarios en mode copie, 165 en mode plugin.

## v4.1.0 — Top Factory : nouveau nom, commande init, dossiers configurables
**À faire dans un projet existant** (dans une branche dédiée, par exemple `chore/top-factory-v4.1.0`) :
1. Dans Claude Code, remplacer l'ancien plugin : `/plugin uninstall factory@factory-dev`, `/plugin marketplace remove factory-dev`,
   puis `/plugin marketplace add babatop2313/top-factory` et `/plugin install top-factory@top`. Relancer Claude.
2. `/top-factory:init` (mise à jour : aucune question sur l'architecture) : réécrit `.claude/settings.json`
   pour activer `top-factory@top` à la place de `factory@factory-dev`.
3. Rien à faire pour les dossiers si le backend s'appelle `backend/` et le frontend `frontend/` (valeurs par défaut).
   Sinon : `bash <kit>/tools/install.sh . --mode plugin --backend <dossier> [--frontend <dossier>]` ajoute les champs.

### Nouveau nom
- Plugin **`top-factory`**, marketplace **`top`**, dépôt `babatop2313/top-factory` (GitHub redirige l'ancienne adresse).
- Commandes : `/top-factory:feature`… ; annonces des hooks : `TOP FACTORY`.

### `/top-factory:init`
- Initialise un projet **depuis Claude** : détection, questions (architecture, branche, intégrations, dossiers),
  récapitulatif et accord, puis appel de `install.sh`. Toute l'écriture reste dans le script (réutilisable par d'autres outils).
- Sur un projet initialisé : mise à jour, sans question sur l'architecture.
- Mode plugin seulement : en mode copie, la commande s'appellerait `/init`, comme la commande intégrée de Claude Code.

### Dossiers backend et frontend configurables
- Nouveaux champs `backend` et `frontend` dans `.claude/factory.json` (défaut `backend`, `frontend` ; `.` = racine).
- `install.sh` les détecte (`pom.xml` Spring Boot, `angular.json`, profondeur 2, parent d'un multi-modules) ;
  options `--backend`, `--frontend`, `--detect`, `--integrations` ; refuse un chemin absolu ou avec `..`, et refuse
  de changer un dossier déjà déclaré. Les vérifications ont lieu avant toute écriture.
- `session-start` annonce `<backend>` et `<frontend>` et signale un backend introuvable ou invalide ; agents, commandes
  et règles utilisent `<backend>`/`<frontend>` ; les hooks lisent les valeurs via `lib.sh`.
- `post-edit-check` ne se désactive plus en silence : un backend introuvable est signalé.
- `check-references.sh` refuse `backend/` ou `frontend/` écrits en dur dans le kit.
- Limite : un seul backend par projet (plusieurs backends : évolution suivante).

### Projets sans factory
- Le plugin est activé pour tous les projets : sans `factory.json`, `session-start` affiche un message court
  (proposer `/top-factory:init`, sinon ignorer) au lieu d'imposer les règles ; la compilation automatique et le rappel
  `clean` ne s'appliquent pas. Les protections (`guard-bash`, `guard-files`, `guard-mcp-sql`) restent actives partout.

### Tests
- `test-hooks.sh` : 157 scénarios en mode copie, 160 en mode plugin (dossiers, backend à la racine, multi-modules,
  plusieurs backends, refus avant écriture, projet non initialisé, mode copie sans `init`).

## v4.0.0 — La factory devient un plugin Claude Code
**À faire dans un projet existant** (dans une branche dédiée) :
- **Passer au plugin (recommandé)** : dans Claude Code, `/plugin marketplace add babatop2313/factory-dev` puis
  `/plugin install factory@factory-dev` ; ensuite `bash factory-dev/tools/install.sh <projet> --mode plugin`.
  Le script retire de `.claude/` les fichiers copiés du kit, garde ceux propres au projet, et réécrit `settings.json`
  (permissions + activation du plugin, sans hooks). Commandes : `/factory:feature`, ou `/feature` sans conflit de nom.
- **Rester en mode copie** : `bash factory-dev/tools/install.sh <projet>` comme avant ; rien d'autre à faire.

### Plugin
- Le dépôt est un **plugin** (`.claude-plugin/plugin.json`, nom `factory`) et sa propre **marketplace**
  (`.claude-plugin/marketplace.json`, nom `factory-dev`).
- Nouvelle structure : `agents/`, `commands/`, `skills/`, `hooks/hooks.json` + `hooks/scripts/`, `rules/factory.md`,
  `templates/` (fichiers créés dans les projets). Il n'y a plus de dossier `.claude/` dans le dépôt du kit.
- **Version unique** dans `plugin.json` (`.claude/factory-version` n'est plus écrit qu'en mode copie).
- Un plugin ne peut fournir ni règles de permission ni fichier `rules/` : les permissions sont écrites dans le
  `.claude/settings.json` du projet par `install.sh`, et `session-start` injecte `rules/factory.md` en mode plugin.

### Indépendance vis-à-vis de l'emplacement du kit
- Les hooks trouvent le kit à partir de leur propre emplacement (`kit_root`, `kit_path`, `kit_mode`, `kit_version`
  dans `lib.sh`) : même code en mode copie et en mode plugin.
- Agents, commandes, skills et règles désignent le kit par `<kit>`, dont `session-start` annonce le chemin ;
  l'orchestrateur le transmet aux agents (qui ne reçoivent pas le message de début de session).

### Outils
- `tools/install.sh --mode plugin|copy` (défaut : `copy`), `--marketplace <owner/repo>` ; migration copie → plugin.
- `tools/check-references.sh` vérifie aussi le plugin : manifestes, nom cohérent avec la marketplace, version sémantique,
  scripts déclarés dans `hooks.json`.
- `tools/test-hooks.sh copy|plugin` : 127 scénarios en mode copie, 129 en mode plugin ; la CI joue les deux modes et la migration.

## v3.4.1 — Redis validé, retours de la première intégration
Rien d'obligatoire dans un projet existant : mise à jour recommandée avec `tools/install.sh`.
Si le projet utilise `mail` ou `redis` : retirer la valeur par défaut des mots de passe dans `application.yml`
et mettre `password: ""` dans `application-local.yml` (voir les références).

- **`redis` passe en « testée »** (Bibliothèque : `/add-integration redis`, cache de la liste des livres disponibles,
  test réel avec Redis coupé). La référence intègre ce qui a été validé : mot de passe sans valeur par défaut et profil
  `local`, `repositories.enabled: false`, `REJECT_COMMANDS` par `LettuceClientOptionsBuilderCustomizer`, codec JSON
  strict sans nom de classe, une seule clé pour une liste paramétrée, invalidation après commit, lecture à trois issues
  (pas d'écriture quand Redis est injoignable), contrôle des bornes du domaine dans le codec, configurations de test
  séparées, health check et bruit des reconnexions de Lettuce, commandes `redis-cli` utiles.
- **`mail`** : mot de passe sans valeur par défaut (même incohérence avec le socle que `redis`).
- **`/feature`** : nouvel **arrêt après la revue** — le verdict est présenté à l'humain, qui décide avant tout commit.
- **`factory.md`** : les fichiers se lisent avec l'outil Read, jamais avec `cat`/`head`/`Get-Content`
  (moins de demandes d'autorisation, respect direct des règles de permission).
- **`session-start`** annonce les **options effectives** (valeur du projet, sinon celle du profil).
- **Profil `top`** : Docker aussi pour les services sans installation native (Redis sous Windows, Mailpit, MinIO).
- **README** : piège de la commande `bash` dans PowerShell (lance WSL au lieu de Git Bash).
- `tools/test-hooks.sh` : 125 scénarios.

## v3.4.0 — Conventions et intégrations
**À faire dans un projet existant** :
1. Mettre à jour avec `tools/install.sh`, dans une branche dédiée. Le script crée `.claude/stack.json`
   (profil `top`, intégration `postgresql`) et supprime l'ancien skill `spring-boot-conventions`.
   **Relire `stack.json`** : ajouter les intégrations déjà utilisées par le projet, et les options qui s'écartent du profil.
2. Architecture `couche` uniquement : `/update-architecture-test` (couches `Listener` et `Infra` ajoutées).

### Conventions
- Le skill `spring-boot-conventions` est remplacé par le skill **`conventions`** : un **socle** non négociable,
  des **profils** (premier profil : `top`, construit à partir de ce qui a été validé sur Bibliothèque) et des **options**
  (`mapping` : manuel / mapstruct ; `lombok` : interdit / hors-domaine ; `errors` : problem-detail ; `ids` : uuid / sequence).
- Priorités : architecture > socle > options du projet > profil.

### Intégrations
- Nouveau skill **`integrations`** : une référence par technologie, avec un contrat de 12 sections, un statut
  (`testée` / `non testée`) et un `rules.conf`. Premières références : **postgresql** (testée), **redis**, **mail**,
  **stockage-objet**, **rabbitmq**, **kafka** (non testées), plus `_template`.
- **Rôles techniques** : vocabulaire unique (`skills/integrations/roles.conf`) ; chaque architecture déclare où va chaque
  rôle (`roles.conf` + sous-section « Rôles techniques »). Couche : nouvelles couches `Listener` et `Infra` dans `ArchitectureTest`.
- **`.claude/stack.json`** : profil, options, intégrations actives ; modifiable uniquement avec l'accord de l'humain (règle `ask`).
- **Commande `/add-integration <techno>`** : dépendances, configuration par variables d'environnement, Testcontainers,
  santé, déclaration dans `stack.json`.

### Hooks et outils
- `guard-architecture.sh` applique aussi le `rules.conf` de chaque intégration active : une bibliothèque d'intégration
  n'est acceptée que dans les packages de ses rôles ou dans `config`.
- `session-start.sh` annonce la stack : profil, options, intégrations actives avec leur statut et leur résumé.
- `tools/install.sh` conserve `stack.json`, le crée s'il manque, et supprime les fichiers retirés du kit
  (`tools/removed-files.txt`).
- `tools/check-references.sh` vérifie aussi les rôles des architectures, les intégrations, les conventions et le `stack.json`.
- `tools/test-hooks.sh` : 123 scénarios.
- Agents : `architect`, `backend-dev`, `test-writer` et `reviewer` chargent `conventions` et `integrations`.

## v3.3.1 — Retours du niveau 2 MCP (Bibliothèque)
Documentation uniquement : rien à faire dans un projet existant (mise à jour facultative avec `tools/install.sh`).
- `extras/mcp/postgres-readonly-role.sql` : se connecter à la base du projet (pas à `postgres`), **trouver** le propriétaire
  des tables au lieu de le supposer, pièges de pgAdmin (transaction unique, seul le dernier résultat affiché), vérifications.
- `extras/mcp/README.md` : piège des variables d'environnement sous Windows (Windows Terminal, IDE), choix de l'option
  d'approbation d'un serveur, vérification de l'utilisateur réellement connecté.
- `docs/ROADMAP-MCP.md` : leçons du niveau 2, validé sur Bibliothèque (forcer l'appel pour tester le hook, écriture cachée dans une CTE).

## v3.3.0 — Tous les systèmes, et MCP
**À faire dans un projet existant** :
1. Mettre à jour avec le nouveau script, dans une branche dédiée : `bash ../factory-dev/tools/install.sh .`
   (sous Windows, avec le bash de Git for Windows). Il migre `factory.json` : `factoryVersion` retiré, `baseBranch` ajouté
   (`develop` par défaut ; vérifiez que c'est bien votre branche d'intégration).
2. Installer **jq** s'il manque (voir le README) : sans lui, les hooks de protection bloquent désormais par sécurité.
3. Architecture `couche` uniquement : lancer `/update-architecture-test` (nouvelle couche `Mcp` dans `ArchitectureTest`).
4. Si le projet avait des règles MCP dans `.claude/settings.local.json`, les retirer : elles sont maintenant dans `settings.json`.

### Portabilité (Linux, macOS, Windows)
- **Hooks lancés par `bash …`** dans `settings.json` : plus besoin du droit d'exécution (perdu lors d'une copie depuis Windows ou d'un zip).
- **jq vérifié** : un hook de protection sans jq bloque au lieu de tout laisser passer ; `session-start` l'annonce avec
  la commande d'installation pour chaque système.
- **`tools/install.sh`** : installation et mise à jour du kit (refuse un changement d'architecture, conserve `factory.json`,
  signale sans les supprimer les fichiers devenus inutiles, complète `.gitattributes`). Remplace les copies manuelles.
- **CI GitHub Actions** (`.github/workflows/factory-ci.yml`) sur Ubuntu, macOS (bash 3.2) et Windows (Git Bash) :
  fins de ligne, syntaxe, contrat des références, tests des hooks, installation puis mise à jour.
- Commandes Maven formulées de façon neutre (« `./mvnw …` depuis `backend/` ») ; README avec les deux variantes
  (bash et PowerShell) ; règles de portabilité dans `factory.md` et dans le `CLAUDE.md` du kit.

### Version et point de départ
- **La version du kit sort de `factory.json`** (issue #5) : elle est dans `.claude/factory-version`, remplacée à chaque mise à jour.
  `factory.json` ne contient plus que les choix du projet : `architecture` et **`baseBranch`**. `session-start` affiche
  la version et la branche d'intégration, et signale l'ancien champ.
- **`/feature` vérifie le point de départ** avant la spec : aucune modification non commitée, branche courante = `baseBranch`,
  `baseBranch` à jour par rapport au dépôt distant. Sinon elle s'arrête et explique ; elle ne corrige jamais seule.

### MCP
- **`extras/mcp/`** (optionnel) : blocs `.mcp.json` pour GitHub et PostgreSQL (Docker ou pipx), rôle SQL `claude_ro`
  en lecture seule, guide par système. Aucun secret : uniquement des variables d'environnement.
- **Garde-fous dans `settings.json`** : `deny` sur la fusion de PR (outil MCP, `gh pr merge`, `glab mr merge`),
  `ask` sur la création d'issue, de PR, de commentaire et de fichier. `guard-bash` bloque aussi les fusions par le shell.
- **Hook `guard-mcp-sql.sh`** (PreToolUse sur `mcp__postgres__.*`) : une seule instruction de lecture, aucun mot-clé
  d'écriture (y compris dans une CTE, un `SELECT … INTO` ou un `EXPLAIN ANALYZE`), aucun commentaire, aucun `$$`,
  aucune fonction à effet de bord.
- **Nouvelle commande `/add-mcp-server`** : installe l'infrastructure validée sur Bibliothèque (Spring AI, Streamable HTTP,
  profil `mcp-local` limité à 127.0.0.1, filtres Origin et Host, refus de démarrer avec `prod` ou une adresse non locale,
  tests 401/403). Ne crée aucun outil : ils passent par `/feature`.
- **Références** : emplacement des outils MCP (`adapter.in.mcp` en hexagonal, `<feature>/mcp` en couche), exemple de code,
  tests et points de revue. Couche : nouvelle couche `Mcp` dans `ArchitectureTest` et règle `mcp` dans `rules.conf`.
- **`factory.md`** : section « Serveurs MCP » ; règle sur les données de développement (`docs/dev/`, jamais `db/migration/`).

### Tests et documentation
- `tools/test-hooks.sh` : 100 scénarios (SQL, fusions, version, `baseBranch`, absence de jq) ; hooks lancés sans droit d'exécution.
- Nouveaux documents : `docs/ROADMAP-MCP.md`, `docs/ROADMAP-v4.md`.

## v3.2.0 — Mise à jour sûre d'ArchitectureTest
**À faire dans un projet existant** : mettre à jour `.claude/` (README, « Mettre à jour un projet existant »), puis lancer
`/update-architecture-test`. Aucune retouche du `CLAUDE.md` du projet.

- **Nouvelle commande `/update-architecture-test`** : recopie `ArchitectureTest.java` depuis la référence active, remplace
  toutes les occurrences de `__BASE_PACKAGE__`, refuse si le projet a été initialisé avec une autre architecture,
  présente les règles ajoutées ou modifiées, et ne corrige jamais seule une nouvelle violation.
- **`session-start`** : signale un `ArchitectureTest` qui contient encore `__BASE_PACKAGE__` (ses règles passeraient au vert sans rien vérifier).
- **Classes compilées obsolètes** : ArchUnit analyse `target/classes` ; après la suppression ou le renommage d'une classe,
  un `.class` resté dans `target/` fausse le résultat. Désormais :
  - nouveau hook `post-bash-check.sh` (PostToolUse sur Bash/PowerShell) : rappel non bloquant d'utiliser `clean`
    après un `rm`, `mv`, `git rm`, `git mv`, `Remove-Item`… sur un fichier ou dossier Java ;
  - `backend-dev`, `test-writer` et `reviewer` lancent `./mvnw clean test` ; règle ajoutée dans `.claude/rules/factory.md`.
- `tools/test-hooks.sh` : 67 scénarios.

## v3.1.0 — Retours du premier test complet (Bibliothèque)
**À faire dans un projet existant** : mettre à jour `.claude/` (voir README, « Mettre à jour un projet existant »),
puis **retirer du `CLAUDE.md` du projet** les sections désormais fournies par `.claude/rules/factory.md` :
« Architecture backend », « Règles non négociables », « Workflow attendu ».

- **CLAUDE.md découpé** : règles communes dans `.claude/rules/factory.md` (chargé automatiquement, remplacé à chaque mise à jour),
  modèle de projet `CLAUDE.template.md`, et un `CLAUDE.md` propre au dépôt du kit.
- **Communication entre modules** :
  - hexagonal : contrat public `<module>.api` (JDK uniquement), implémenté par `<module>.adapter.in.module`,
    appelé depuis un adapter sortant de l'autre module ; nouvelles règles ArchUnit `modules_talk_only_through_their_api`
    et `module_api_is_self_contained`, règle `api` dans `rules.conf` ;
  - couche : appel du service, des DTO et des exceptions d'une autre feature uniquement ; règle ArchUnit
    `features_talk_only_through_service_and_dto`.
- **Tests** : `test-writer` écrit tous les tests dans `/feature` ; `backend-dev` implémente et compile (fin de la contradiction
  avec la référence, qui le précise désormais).
- **/feature** : attend explicitement la fin de chaque agent (y compris en arrière-plan), enregistre la spec avec les décisions
  et le plan validé dans `docs/specs/` (plus de dossier temporaire), lit `factory.json` avec Read.
- **Hooks** :
  - `guard-bash` : la lecture de `factory.json` n'est plus bloquée (seules les écritures vers ce fichier le sont) ;
    seuls les `.sql` de `db/migration` sont protégés (un `.gitkeep` peut être supprimé) ; `git push … feature/maintenance`
    n'est plus confondu avec `main` ; push `+branche` (forcé) bloqué ; s'applique aussi à l'outil PowerShell ;
  - `post-edit-check` : utilise `mvn` si `mvnw` est absent ; distingue une erreur de compilation (bloquante) d'un Maven
    qui ne démarre pas (avertissement non bloquant, au plus une fois par heure) au lieu de se taire ;
  - `guard-files` : `.env.example` n'est plus bloqué ;
  - fonctions communes dans `lib.sh` ; chemins `C:\…`, `C:/…` et `/c/…` (Git Bash) normalisés partout.
- **Règle de travail** : les fichiers source se créent avec Write/Edit, jamais par le shell (les hooks ne voient que ces outils).
- **Nouveau** : `tools/test-hooks.sh` (61 scénarios).

## v3.0.0 — Architecture au choix
- **Abstraction de l'architecture** : nouveau skill aiguilleur `architecture` et références interchangeables
  dans `.claude/skills/architecture/references/` (`couche`, `hexagonal`, `_template`).
- **Choix en dur** dans `.claude/factory.json`, verrouillé (hooks `guard-files` et `guard-bash`, règle `deny`).
- **Contrat des références** : 9 sections obligatoires dans `REFERENCE.md`, plus `ArchitectureTest.java`,
  `rules.conf` et `scaffold.md` ; vérification par `tools/check-references.sh`.
- **Agents génériques** (`architect`, `backend-dev`, `test-writer`, `reviewer`) : ordre d'implémentation, règles,
  tests, grille de revue et format de réponse lus dans la référence active ; skills préchargés via `skills:`.
- **CLAUDE.md générique** ; nouveau hook `SessionStart` qui injecte le résumé de l'architecture active
  et détecte un `ArchitectureTest` généré pour une autre architecture.
- **Hook `guard-architecture.sh`** : moteur générique qui applique le `rules.conf` de la référence active.
  `post-edit-check.sh` ne fait plus que la compilation et Prettier.
- `/init-hexagonal` remplacé par **`/init-architecture`**.
- `spring-boot-conventions` débarrassé de toute règle propre à une architecture.
- **Correctif Windows** : les hooks normalisent les chemins (`\` → `/`) et ignorent les `\r` de `jq`.
  En v2, le contrôle d'architecture ne se déclenchait pas sous Windows à cause des séparateurs `\`.

## v2.0 — Factory hexagonale
- Architecture hexagonale imposée, roadmap détaillée, CI optionnelle (`extras/ci/`).
