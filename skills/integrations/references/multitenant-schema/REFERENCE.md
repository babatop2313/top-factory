# Intégration — Multi-tenant par schéma PostgreSQL
> Statut : non testée

## Résumé
Application SaaS servant plusieurs clients (tenants) : un schéma PostgreSQL par tenant, choisi à chaque requête
d'après le JWT, avec Hibernate multi-tenant et Flyway sur chaque schéma. Rôles : `sortant-persistance` et `entrant-http`.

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
app:
  tenancy:
    platform-schema: platform      # catalogue des tenants, comptes plateforme
    schema-prefix: t_              # schémas des tenants : t_<code>
    jwt-claim: tenant              # claim du JWT qui porte le code du tenant
```
- **Deux jeux de migrations** : `db/migration/platform` (table `tenant` : code, nom, schéma, statut, date de création)
  et `db/migration/tenant` (tables métier, appliquées à **chaque** schéma de tenant).
- **Démarrage** : migrer le schéma plateforme, puis, pour chaque tenant actif,
  `Flyway.configure().dataSource(ds).schemas(schema).locations("classpath:db/migration/tenant").load().migrate()`.
- **Création d'un tenant** (use case de la plateforme) : enregistrer le tenant, créer son schéma, lancer ses
  migrations ; en cas d'échec, le tenant reste au statut « en erreur », jamais « actif ».
- **Hibernate** : un `HibernatePropertiesCustomizer` (configuration) déclare
  `AvailableSettings.MULTI_TENANT_CONNECTION_PROVIDER` et `AvailableSettings.MULTI_TENANT_IDENTIFIER_RESOLVER` :
  - `CurrentTenantIdentifierResolver<String>` : lit le tenant courant (`TenantContext`) ; hors requête (démarrage,
    tâches de la plateforme), renvoie le schéma plateforme ;
  - `MultiTenantConnectionProvider<String>` : prend une connexion du pool unique et fixe son schéma
    (`connection.setSchema(schema)`) ; **la remet sur le schéma plateforme** quand elle est rendue au pool.
- Un **seul pool** de connexions (Hikari) partagé par tous les tenants ; sa taille se dimensionne sur la charge totale.

## Rôle dans l'architecture
- `entrant-http` : un filtre de la configuration (après l'authentification Spring Security) lit le claim du JWT,
  vérifie que le tenant existe et est actif, le place dans `TenantContext` et **le vide dans un `finally`**.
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
- Une migration qui échoue sur un tenant ne doit pas empêcher les autres de démarrer : le tenant passe « en erreur »,
  ses requêtes sont refusées (503 avec un message clair), une alerte est levée.
- Tenant inconnu, suspendu ou absent du JWT → requête refusée (401 ou 403), jamais d'exécution sur le schéma plateforme
  ni sur un schéma par défaut.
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
- Test du filtre : JWT sans claim tenant → 401 ; tenant suspendu → 403 ; `TenantContext` vide après la requête,
  y compris quand elle se termine par une exception.
- Test du fournisseur de connexions : la connexion rendue est revenue sur le schéma plateforme.
- Test de création d'un tenant : schéma créé, migrations appliquées, statut « actif ».

## Grille de revue
- Aucune référence au tenant (`TenantContext`, nom de schéma) dans le domaine ni dans la couche application.
- Tenant tiré du JWT uniquement ; schéma validé ; aucune concaténation SQL avec le code du tenant.
- `TenantContext` vidé dans un `finally` (filtre, tâches planifiées, traitements asynchrones).
- Connexion remise sur le schéma plateforme à sa restitution.
- Migrations `tenant` communes à tous, rapides ; `spring.flyway.enabled: false` et migration pilotée par le code.
- Clés de cache, fichiers et messages préfixés par le tenant.
- Test d'isolement entre deux tenants présent et vert.
