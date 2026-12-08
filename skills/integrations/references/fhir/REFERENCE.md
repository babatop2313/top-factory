# Intégration — FHIR (HL7 FHIR R4, HAPI FHIR)
> Statut : non testée

## Résumé
Façade d'interopérabilité santé : le domaine garde son propre modèle, et des mappers l'exposent en ressources FHIR R4
(serveur HAPI FHIR sous `/fhir`). Rôles : `entrant-http` (serveur FHIR) et `sortant-http` (envoi vers un système tiers).
Infrastructure validée sur 100T (HAPI FHIR 9.0.0, Spring Boot 4.2) ; les fournisseurs de ressources restent à valider.

## Cas d'usage
- Exposer les données cliniques (patients, rendez-vous, consultations, prescriptions…) dans un format standard, lisible
  par un autre logiciel de santé, un dossier patient national ou un partenaire (laboratoire, assureur).
- Envoyer ou récupérer des ressources auprès d'un serveur FHIR tiers.
- **Ne pas** en faire le modèle du domaine : les règles métier (facturation, tiers payant, caisse…) restent dans des
  agrégats propres au projet. FHIR est un **format d'échange**, traduit dans les adapters.
- **Ne pas** l'utiliser pour l'API interne du frontend du projet : l'API REST habituelle (`/api/v1/...`) reste plus
  simple et mieux adaptée aux écrans. La façade FHIR sert aux systèmes extérieurs.
- Si le projet devait stocker nativement des ressources FHIR (entrepôt clinique), c'est un autre choix (serveur
  HAPI FHIR JPA) : à trancher par l'humain, pas à introduire en passant.

## Dépendances
HAPI FHIR n'est **pas** géré par le BOM Spring Boot : déclarer une propriété de version unique dans le `pom.xml`
(`<hapi-fhir.version>`). **9.0.0** est vérifiée avec Spring Boot 4.x (Spring 7, Jakarta Servlet 6.1) ; prendre la
dernière stable et vérifier sa compatibilité. Le cœur HL7 (`org.hl7.fhir.*`) peut demander une version plus ancienne
de `hapi-fhir-base` : la résolution vers la version déclarée est normale chez HAPI.
- `ca.uhn.hapi.fhir:hapi-fhir-base`
- `ca.uhn.hapi.fhir:hapi-fhir-structures-r4` (modèle R4 : `org.hl7.fhir.r4.model.*`)
- `ca.uhn.hapi.fhir:hapi-fhir-server` (serveur `RestfulServer`, fournisseurs de ressources)
- Si le projet appelle un serveur tiers : `ca.uhn.hapi.fhir:hapi-fhir-client`
- Validation des ressources produites (scope `test`, sauf besoin à l'exécution) : `ca.uhn.hapi.fhir:hapi-fhir-validation`,
  `ca.uhn.hapi.fhir:hapi-fhir-validation-resources-r4` et `ca.uhn.hapi.fhir:hapi-fhir-caching-caffeine`
  (sans implémentation de cache, le validateur échoue : erreur HAPI-2200)
- Tests : JUnit 5, AssertJ ; le parseur HAPI suffit pour les mappers (voir « Tests » pour les tests de bout en bout)

## Connexion et configuration
```yaml
fhir:
  server:
    base-path: /fhir                       # servlet RestfulServer
    page-size: 20                          # pagination des recherches (borne maximale : 100)
  # Seulement si le projet appelle un serveur FHIR tiers :
  client:
    base-url: ${FHIR_REMOTE_BASE_URL}
    connect-timeout: 5s
    socket-timeout: 15s
```
- **Un seul `FhirContext.forR4()`** pour toute l'application (objet coûteux, thread-safe) : bean de la configuration.
- Le `RestfulServer` est enregistré par un `ServletRegistrationBean` sur `/fhir/*` dans la configuration, avec
  `setLoadOnStartup(1)` : une erreur de configuration HAPI apparaît au démarrage, pas à la première requête. Ses
  fournisseurs de ressources (`IResourceProvider`) sont des beans des modules, injectés dans le serveur.
- Pagination : `setDefaultPageSize` et `setMaximumPageSize` du serveur (pagination par décalage), alimentés par
  `fhir.server.page-size` et sa borne. **Pas de `FifoMemoryPagingProvider`** dans une application multi-tenant : il
  garde les résultats de recherche en mémoire, partagés entre tenants.
- Les filtres Spring Security s'appliquent aussi à ce servlet : `/fhir/**` exige un JWT (voir « Sécurité »).
- Déclarer une `SecurityFilterChain` dédiée à `/fhir/**` **désactive la chaîne par défaut de Spring Boot** pour tout
  le reste : si le projet n'a pas encore sa propre configuration de sécurité, ajouter une chaîne de repli équivalente
  (toutes les requêtes authentifiées), à remplacer par celle de la feature d'authentification.
- Format par défaut : JSON (`application/fhir+json`) ; XML seulement si un partenaire l'exige.
- Client tiers : timeouts explicites (`connect-timeout`, `socket-timeout`), URL et identifiants en variables d'environnement.

## Rôle dans l'architecture
- `entrant-http` : la façade FHIR est un **adapter entrant**, comme un contrôleur. Elle vit dans un sous-package `fhir`
  du package de ce rôle (en hexagonale : `adapter/in/web/fhir`). Elle contient :
  - `XxxFhirProvider` (implémente `IResourceProvider`) : méthodes `@Read`, `@Search`, éventuellement `@Create` ;
    elle **n'appelle que des ports d'entrée** (use cases), jamais un repository ni un port de sortie ;
  - `XxxFhirMapper` : traduit le résultat du use case (objet du domaine ou vue) en ressource FHIR, et une ressource
    reçue en Command. Aucune règle métier dans le mapper.
- `sortant-http` : l'envoi vers un serveur tiers (ex. dossier patient national) est un **adapter sortant** qui
  implémente un port de sortie nommé d'après le besoin (`ShareEncounterPort`), dans le package de ce rôle
  (en hexagonale : `adapter/out/http`, sous-package `fhir`).
- La configuration (`FhirContext`, `RestfulServer`, intercepteurs) va dans la configuration globale (`config/fhir`).
- Le domaine et la couche application n'importent **jamais** `ca.uhn.fhir` ni `org.hl7.fhir` (règle vérifiée).

## Conventions
- **Version FHIR : R4** (4.0.1). Ne pas mélanger R4 et R5 dans un même projet.
- **Correspondance documentée** : un tableau « objet du domaine → ressource FHIR » tenu à jour dans `CLAUDE.md` ou
  `docs/architecture/fhir-mapping.md`. Correspondances usuelles dans un établissement de soins :

  | Domaine | Ressource FHIR R4 |
  |---|---|
  | Patient | `Patient` |
  | Personnel soignant, son rôle | `Practitioner`, `PractitionerRole` |
  | Établissement | `Organization` |
  | Chambre, lit (et son occupation) | `Location` (`physicalType` = `bd` pour un lit, `operationalStatus` pour occupé / libre) |
  | Rendez-vous | `Appointment` (et `Slot` / `Schedule` pour les créneaux) |
  | Consultation, séjour | `Encounter` |
  | Constantes (tension, poids, température…) | `Observation` (codes LOINC) |
  | Diagnostic, antécédent | `Condition` |
  | Allergie | `AllergyIntolerance` |
  | Ligne d'ordonnance | `MedicationRequest` |
  | Document scanné, compte rendu | `DocumentReference` (contenu dans le stockage de fichiers) |
  | Couverture d'assurance | `Coverage` |
  | Acte facturable, facture | `ChargeItem`, `Invoice` (et `Claim` pour une demande de prise en charge) |
- **Identifiants** : l'`id` logique FHIR est l'identifiant technique (`UUID`) ; les identifiants métier (numéro de
  dossier, numéro d'assuré) vont dans `identifier` avec un `system` stable propre au projet
  (ex. `urn:<projet>:dossier`), documenté dans la correspondance.
- **Codes** : utiliser les terminologies standard quand elles existent (LOINC pour les observations, CIM-10 pour les
  diagnostics, UCUM pour les unités) ; un code local a son propre `system` documenté.
- **Recherche** : seulement les paramètres utiles et documentés (`identifier`, `name`, `birthdate`, `date`, `patient`…),
  pagination obligatoire, jamais de recherche sans critère qui renverrait toute la base.
- Une ressource produite doit **passer la validation** du profil de base R4 (test automatisé, voir « Tests »).

## Résilience
- Serveur : une erreur métier devient une `OperationOutcome` avec le bon code HTTP (404 ressource absente,
  422 ressource invalide, 409 conflit), jamais une stack trace.
- Client tiers : timeouts explicites ; l'envoi ne se fait **jamais dans la transaction** de la base. Envoi après le
  commit (événement de domaine ou tâche planifiée), avec reprise et idempotence (identifiant de requête stable,
  `PUT` conditionnel ou `If-None-Exist`).
- Un serveur tiers indisponible ne bloque jamais l'activité de l'établissement : l'envoi est mis en attente et repris.

## Sécurité
- Ce sont des **données de santé** : `/fhir/**` exige un JWT et des droits par ressource (`@PreAuthorize` ou un
  intercepteur d'autorisation HAPI branché sur le contexte Spring Security). Aucun accès anonyme, même en lecture.
- Lecture seule par défaut ; une opération d'écriture (`@Create`, `@Update`) n'est ajoutée que sur décision explicite.
- Réponse 401 par `BearerTokenAuthenticationEntryPoint` (en-tête `WWW-Authenticate: Bearer`). La chaîne
  `oauth2ResourceServer` doit pouvoir être déclarée avant que l'authentification du projet existe (aucun `JwtDecoder`
  encore) : dans ce cas, `/fhir/**` répond toujours 401, ce qui est voulu.
- Projet multi-établissement : la façade ne renvoie que les données de l'établissement du JWT (voir l'intégration
  `multitenant-schema` si elle est active).
- Le `CapabilityStatement` (`/fhir/metadata`) ne révèle que les ressources réellement exposées.
- Jamais de ressource FHIR complète dans les logs (elle contient des données personnelles) : identifiant et type seulement.
- Chaque lecture d'une ressource clinique est tracée (journal d'accès : qui, quand, quelle ressource).

## Observabilité
- Métriques HTTP standard sur `/fhir/**` (Micrometer) ; compteur des envois vers un tiers (succès, échecs, en attente).
- Logs : type de ressource, identifiant, opération, durée ; jamais le contenu.

## Développement local
- Aucun service à installer pour la façade : elle démarre avec l'application (`/fhir/metadata` pour vérifier,
  avec un jeton valide ; tant que l'authentification du projet n'existe pas, la réponse est 401).
- Pour tester un client tiers en local : conteneur `hapiproject/hapi` (serveur FHIR public de démonstration, données
  fictives uniquement), sur Windows, macOS et Linux avec Docker.

## Tests
- **Mapper** : test unitaire par ressource (objet du domaine → ressource attendue), puis **validation** de la ressource
  avec le `FhirValidator` de HAPI : aucune erreur de niveau `ERROR`.
- **Provider** : test unitaire avec les use cases simulés (lecture, recherche, ressource absente → 404).
- **Sécurité** : `/fhir/Patient/<id>` sans JWT → 401 ; jeton mal signé → 401 ; un établissement ne lit jamais la
  ressource d'un autre.
- **Bout en bout** : MockMvc ne passe pas par le servlet `RestfulServer` ; utiliser `@SpringBootTest(webEnvironment =
  RANDOM_PORT)` et un vrai client HTTP. Si l'authentification du projet n'existe pas encore, un `JwtDecoder` de test
  (clé de test) signe les jetons. Avec `multitenant-schema` actif, le filtre de tenant exige PostgreSQL : le test de bout
  en bout utilise Testcontainers. Vérifier `/fhir/metadata` (200 avec jeton, `CapabilityStatement` valide R4).
- **Client tiers** : test avec un serveur simulé (WireMock) : timeout, erreur 5xx → envoi remis en attente.

## Grille de revue
- Aucun import `ca.uhn.fhir` ou `org.hl7.fhir` hors du rôle `entrant-http` (sous-package `fhir`), du rôle
  `sortant-http` ou de la configuration.
- Le provider n'appelle que des ports d'entrée ; aucune règle métier dans le provider ni dans le mapper.
- Un seul `FhirContext` ; version R4 partout ; servlet chargé au démarrage ; pas de `FifoMemoryPagingProvider` en multi-tenant.
- `/fhir/**` protégé par JWT ; droits par ressource ; isolement par établissement vérifié par un test.
- Identifiants métier dans `identifier` avec un `system` documenté ; codes standard quand ils existent.
- Recherches paginées et bornées ; pas de recherche sans critère.
- Ressources produites validées par un test ; correspondance domaine → FHIR à jour.
- Envoi vers un tiers hors transaction, avec reprise et idempotence ; aucun contenu clinique dans les logs.
