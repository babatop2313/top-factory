# Intégration — Multi-tenant par schéma PostgreSQL
> Statut : testée

## Résumé
Application SaaS servant plusieurs clients (tenants) : un schéma PostgreSQL par tenant, choisi à chaque requête
d'après le JWT, avec Hibernate multi-tenant et Flyway sur chaque schéma. Rôles : `sortant-persistance` et `entrant-http`.
Validée sur le projet 100T (Spring Boot 4.2, Hibernate 7.4, Flyway 12, PostgreSQL 16) : tests d'isolement, de filtre et de migration.

## Cas d'usage
- SaaS où chaque client (établissement, entreprise) doit avoir ses données **isolées** et pouvoir être sauvegardé,
  restauré, exporté ou supprimé seul.
- Quelques dizaines à quelques centaines de tenants. Au-delà de quelques milliers, les migrations au démarrage et le
  nombre d'objets du catalogue deviennent lourds : préférer une colonne `tenant_id` avec Row Level Security.
- **Ne pas** l'utiliser pour une application mono-client : l'intégration `postgresql` seule suffit.
- **Prérequis** : l'intégration `postgresql` est active (cette référence la complète, elle ne la remplace pas).

## Dépendances
Aucune dépendance de plus que l'intégration `postgresql` : Hibernate (via `spring-boot-starter-data-jpa`) fournit les
interfaces multi-tenant, Flyway (`spring-boot-starter-flyway`, `flyway-database-postgresql`) est piloté par le code.

## Connexion et configuration
```yaml
spring:
  flyway:
    enabled: false                 # Flyway est lancé par le code : schéma plateforme, puis chaque tenant
  jpa:
    hibernate:
      ddl-auto: none               # remplace le « validate » de l'intégration postgresql (voir plus bas)
app:
  tenancy:
    platform-schema: platform      # catalogue des tenants, comptes plateforme
    schema-prefix: t_              # schémas des tenants : t_<code>
    jwt-claim: tenant              # claim du JWT qui porte le code du tenant
```
- **Deux jeux de migrations** : `db/migration/platform` (table `tenant` : code, nom, schéma, `status`,
  `schema_state`, date de création) et `db/migration/tenant` (tables métier, appliquées à **chaque** schéma de tenant).
- **Deux champs d'état, jamais un seul** (vérifié sur 100T : un champ unique faisait repasser « actif » une clinique
  suspendue après une migration réussie) :
  - `status` (`ACTIVE`, `SUSPENDED`) : statut commercial, écrit **seulement** par les cas d'usage de la plateforme ;
  - `schema_state` (`CREATING`, `READY`, `FAILED`) : état du schéma, écrit **seulement** par le lanceur de migrations,
    en compare-and-set (mise à jour seulement si l'état n'a pas changé entre-temps).
  Accès accordé seulement si `ACTIVE` **et** `READY` ; la règle de combinaison est écrite à **un seul endroit** (test
  ArchUnit : aucune autre classe n'utilise les constantes des deux enums).
- Contrainte en base sur le format du schéma, indépendante du préfixe configurable :
  `CHECK (schema_name ~ '^[a-z][a-z0-9_]{0,62}$')`, en plus de la vérification dans le code.
- **Démarrage** : migrer le schéma plateforme, puis, pour chaque tenant `ACTIVE` **ou** `SUSPENDED` (un tenant suspendu
  ne doit pas garder un schéma en retard le jour de sa réactivation),
  `Flyway.configure().dataSource(ds).schemas(schema).locations("classpath:db/migration/tenant").load().migrate()`.
  Un tenant `FAILED` n'est **pas** relancé automatiquement (l'échec se rejouerait à chaque démarrage) : sa relance est
  une action explicite du super-admin, et la procédure est écrite dans la doc du module plateforme.
- **Création d'un tenant** (use case de la plateforme) : enregistrer le tenant (`schema_state = CREATING`), créer son
  schéma, lancer ses migrations ; en cas d'échec, `FAILED`, jamais `READY`. La lecture et la validation de la ligne se
  font **dans** le bloc qui gère les échecs : une ligne incohérente passe à `FAILED`, elle ne reste pas `CREATING`.
- **Hibernate** (6.x et 7.x) : un `HibernatePropertiesCustomizer` (configuration) déclare
  `MultiTenancySettings.MULTI_TENANT_CONNECTION_PROVIDER` et `MultiTenancySettings.MULTI_TENANT_IDENTIFIER_RESOLVER`
  (`org.hibernate.cfg.MultiTenancySettings` ; ces constantes ne sont plus dans `AvailableSettings` en Hibernate 7).
  Spring Boot 4 : `HibernatePropertiesCustomizer` est dans `org.springframework.boot.hibernate.autoconfigure`
  (Spring Boot 3 : `org.springframework.boot.autoconfigure.orm.jpa`).
  - `CurrentTenantIdentifierResolver<String>` : lit le tenant courant (`TenantContext`) ; hors requête (démarrage,
    tâches de la plateforme), renvoie le schéma plateforme ;
  - `MultiTenantConnectionProvider<String>` : prend une connexion du pool unique et fixe son schéma
    (`connection.setSchema(schema)`) ; **la remet sur le schéma plateforme** quand elle est rendue au pool.
- Un **seul pool** de connexions (Hikari) partagé par tous les tenants ; sa taille se dimensionne sur la charge totale.
- **Ordre de démarrage** : Flyway automatique étant coupé, l'`EntityManagerFactory` n'attend plus les migrations.
  La déclarer dépendante du lanceur de migrations (bean `EntityManagerFactoryDependsOnPostProcessor`, ou `@DependsOn`
  sur la configuration JPA) : sinon Hibernate démarre sur un schéma plateforme pas encore créé.
- **Ordre du filtre** : après la chaîne Spring Security, qui doit avoir authentifié le jeton
  (`SecurityFilterProperties.DEFAULT_FILTER_ORDER + 1` en Spring Boot 4).
- **`ddl-auto: none`, pas `validate`** : Hibernate validerait le mapping sur le schéma par défaut (plateforme), où les
  tables des tenants n'existent pas, et le démarrage échouerait dès la première table métier. Flyway reste la seule
  source du schéma ; un écart de mapping est détecté par les tests de persistance, qui tournent sur un schéma de tenant
  migré (voir « Tests »).

## Rôle dans l'architecture
- `entrant-http` : un filtre de la configuration (après l'authentification Spring Security) lit le claim du JWT,
  **résout** le code dans la table `tenant` (schéma, `status`, `schema_state` ; jamais le claim utilisé comme nom de
  schéma), applique la règle d'accès, place le schéma dans `TenantContext` et **le vide dans un `finally`**.
  Contrôleurs, use cases et domaine n'en savent rien.
- `sortant-persistance` : la persistance ne change pas (entités, repositories, adapters habituels) ; Hibernate route
  chaque session vers le bon schéma. Aucune entité ne porte de colonne `tenant_id`.
- `TenantContext`, le résolveur, le fournisseur de connexions et le lanceur Flyway vivent dans la configuration
  globale (`config/tenancy`). **Le domaine et la couche application n'en dépendent jamais** : l'isolement est une
  affaire d'infrastructure.
- Fonctions de la plateforme (création d'un tenant, liste des tenants, suspension) : un module dédié (ex. `platform`)
  dont la persistance vise le schéma plateforme.

## Conventions
- Schéma d'un tenant : `t_<code>`, code en minuscules, chiffres et `_` (`^t_[a-z0-9_]{1,40}$`). Le code est attribué
  par la plateforme, jamais saisi librement par un utilisateur.
- Les migrations `tenant` sont **identiques pour tous** : jamais de migration propre à un tenant. Une personnalisation
  par client passe par des données de paramétrage, pas par le schéma.
- Une migration doit rester rapide et sans verrou long : elle est rejouée sur chaque tenant au démarrage.
- Clés de cache (Redis), noms de fichiers stockés, sujets de messages : **préfixés par le code du tenant**.
- Tâches planifiées et traitements asynchrones : ils n'ont pas de requête HTTP, donc pas de tenant implicite. Ils
  bouclent sur les tenants actifs et fixent `TenantContext` explicitement pour chacun (et le vident après).

## Résilience
- Une migration qui échoue sur un tenant ne doit pas empêcher les autres de démarrer : son `schema_state` passe à
  `FAILED`, ses requêtes sont refusées (503 avec un message clair), une alerte est levée.
- Refus, jamais d'exécution sur le schéma plateforme ni sur un schéma par défaut (codes du `ProblemDetail`) :
  | Cas | HTTP | `code` |
  |---|---|---|
  | jeton absent, invalide ou expiré | 401 | — (Spring Security) |
  | jeton valide sans claim tenant (y compris super-admin sur une route de tenant) | 403 | `TENANT_MISSING` |
  | code de tenant inconnu | 403 | `TENANT_UNKNOWN` |
  | tenant `SUSPENDED` (prioritaire sur l'état du schéma) | 403 | `TENANT_SUSPENDED` |
  | schéma pas `READY` | 503 | `TENANT_UNAVAILABLE` |
- Connexion rendue au pool **toujours** remise sur le schéma plateforme, même après une exception : sinon la requête
  suivante d'un autre tenant pourrait viser le mauvais schéma.

## Sécurité
- Le tenant vient **uniquement du JWT signé** (cookie HttpOnly), jamais d'un en-tête, d'un paramètre ou du corps de
  la requête fourni par le client.
- Le nom de schéma est **validé** (expression ci-dessus et présence dans la table `tenant`) avant tout usage : il n'est
  jamais construit par concaténation à partir d'une donnée de la requête (injection SQL).
- Utilisateur applicatif propriétaire des schémas, sans droit `SUPERUSER`. Comptes de la plateforme (super-admin)
  séparés des comptes des tenants, avec leurs propres rôles.
- Un utilisateur appartient à un tenant : un JWT d'un tenant ne permet jamais d'agir sur un autre (test obligatoire).
- Sauvegardes par tenant (`pg_dump -n t_<code>`) ; suppression d'un tenant = suppression de son schéma, après export.

## Observabilité
- Indicateur de santé `tenancy` (Actuator) : `DOWN` si le schéma plateforme n'est pas migré, détail du nombre de
  tenants prêts et `FAILED` (jamais leurs noms dans une réponse publique ; détails non publics : `show-details: never`).
- Le code du tenant est ajouté au contexte des logs (MDC `tenant`) par le filtre, et retiré ensuite.
- Métriques étiquetées par tenant seulement pour un petit nombre de tenants (sinon cardinalité trop élevée).
- Au démarrage : un log par tenant migré (version Flyway atteinte) ; alerte si un tenant est « en erreur ».

## Développement local
- La base PostgreSQL de l'intégration `postgresql` suffit (service local ou conteneur `postgres:16-alpine`).
- Le jeu d'essai crée **au moins deux tenants** (`t_demo_a`, `t_demo_b`) pour voir l'isolement à l'œuvre.

## Tests
- Testcontainers PostgreSQL (configuration de l'intégration `postgresql`) ; le test crée deux tenants et leurs schémas.
- **Test d'isolement obligatoire** : une donnée créée dans le tenant A est introuvable depuis le tenant B (lecture,
  recherche, mise à jour par identifiant → 404).
- Test du filtre : JWT sans claim tenant → 403 `TENANT_MISSING` ; tenant inconnu → 403 `TENANT_UNKNOWN`, y compris un
  code forgé (`public`, `x; drop`) ; tenant suspendu → 403 ; schéma `FAILED` → 503 ; `TenantContext` vide après la requête,
  y compris quand elle se termine par une exception.
- Test du fournisseur de connexions : la connexion rendue est revenue sur le schéma plateforme.
- Test de création d'un tenant : schéma créé, migrations appliquées, `schema_state = READY` ; échec réel (pas une
  simulation) → `FAILED`. Une migration réussie ne change jamais `status`.
- Test de la règle d'accès : toutes les combinaisons de `status` et `schema_state`.
- Le test d'isolement passe par une **migration de test** (`src/test/resources/db/migration/tenant`), par le même
  mécanisme Flyway, jamais par des tables créées en JDBC.
- Tests de persistance des modules (`@DataJpaTest` ou `@SpringBootTest`) : ils fixent un tenant de test migré dans
  `TenantContext` avant chaque test et le vident après ; ils vérifient au passage que le mapping JPA correspond au schéma.
- Un en-tête ou un paramètre de tenant envoyé par le client est ignoré (test du filtre).
## Grille de revue
- Aucune référence au tenant (`TenantContext`, nom de schéma) dans le domaine ni dans la couche application.
- Tenant tiré du JWT uniquement, résolu dans la table `tenant` ; schéma validé (code et contrainte en base) ; aucune
  concaténation SQL avec le code du tenant.
- `status` et `schema_state` séparés ; la migration n'écrit jamais `status` ; règle d'accès à un seul endroit.
- `TenantContext` vidé dans un `finally` (filtre, tâches planifiées, traitements asynchrones).
- Connexion remise sur le schéma plateforme à sa restitution.
- Migrations `tenant` communes à tous, rapides ; `spring.flyway.enabled: false` et migration pilotée par le code.
- `ddl-auto: none` ; `EntityManagerFactory` démarrée après les migrations ; filtre placé après Spring Security.
- Clés de cache, fichiers et messages préfixés par le tenant.
- Test d'isolement entre deux tenants présent et vert.
