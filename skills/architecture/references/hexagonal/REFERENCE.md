# Référence d'architecture — Hexagonale (ports & adapters) + clean architecture + DDD tactique

## Résumé
- **Architecture active : hexagonale (ports & adapters).** Le métier est au centre et ne dépend de rien.
- Packages par bounded context : `domain/` (Java pur), `application/` (`port/in`, `port/out`, `usecase`),
  `adapter/` (`in/web`, `out/persistence`, `out/<autre>`), `config/`.
- **Règle de dépendance : `adapter → application → domain`, jamais l'inverse.**
- `domain` n'importe ni Spring, ni JPA, ni Jakarta Validation, ni Lombok.
- `application` n'importe ni `adapter`, ni `config`, ni JPA, ni Spring Web/Data.
- Un contrôleur n'appelle qu'un port d'entrée (interface de use case) ; un adapter sortant implémente un port de sortie.
- Entité JPA et objet du domaine sont deux classes distinctes, reliées par un mapper dans l'adapter.
- Les règles métier vivent dans le domaine (agrégats, value objects, services de domaine).
- Un fait métier qui intéresse d'autres modules est un **événement de domaine** levé par l'agrégat et publié après la sauvegarde.
- Les relations entre bounded contexts sont décrites dans la carte des contextes (`docs/architecture/context-map.md`).
- Entre modules : un module n'appelle un autre module que par son contrat public `<module>.api`, jamais par ses classes internes.
- Ordre d'implémentation : domaine → application → adapter sortant → adapter entrant → config.
- `ArchitectureTest` (ArchUnit) doit toujours passer.

## Structure des packages
```
com.example.<app>.<boundedContext>/
  domain/
    model/            agrégats, entités du domaine, value objects (LoanId, Isbn…)
    event/            événements de domaine, au passé (LoanOpened) — implémentent DomainEvent
    exception/        exceptions métier (héritent de DomainException)
    service/          règles métier portant sur plusieurs agrégats (LoanPolicy)
  application/
    port/in/          interfaces des use cases + Command / Query (BorrowBookUseCase, BorrowBookCommand)
    port/out/         besoins vers l'extérieur, nommés d'après le besoin (LoadActiveLoansPort, SaveLoanPort)
    usecase/          implémentations des use cases, annotées @UseCase (BorrowBookService)
  adapter/
    in/web/           contrôleurs REST, DTO request/response, mapper web, @RestControllerAdvice
    in/mcp/           outils MCP (@McpTool) pour les assistants IA, DTO de sortie, mapper — optionnel, voir /add-mcp-server
    out/persistence/  XxxJpaEntity, repository Spring Data, mapper, XxxPersistenceAdapter
    out/event/        publication des événements de domaine (traduits en événements publics du module)
    out/<autre>/      Redis, SMS, API externes…
  config/             beans spécifiques au contexte si besoin
  api/                contrat public du module, pour les AUTRES modules uniquement (voir « Communication entre modules »)
  api/event/          événements publics du module (records JDK) que les autres modules peuvent écouter
  adapter/in/module/  implémentation de ce contrat : comme un contrôleur, elle n'appelle que les ports d'entrée du module
com.example.<app>.shared/       @UseCase, types transverses (aucune logique métier)
com.example.<app>.config/       configuration globale (sécurité, Clock…)
```


### Rôles techniques
Où va chaque rôle technique d'une intégration (skill `integrations`). Source machine : `roles.conf`.

| Rôle | Package (dans le module) | Règle |
|---|---|---|
| `entrant-http` | `adapter/in/web` | appelle un port d'entrée |
| `entrant-messagerie` | `adapter/in/messaging` | consommateur : appelle un port d'entrée, comme un contrôleur |
| `entrant-mcp` | `adapter/in/mcp` | appelle un port d'entrée |
| `sortant-persistance` | `adapter/out/persistence` | implémente un port de sortie |
| `sortant-cache` | `adapter/out/cache` | implémente un port de sortie (ou décore l'adapter de persistance) |
| `sortant-messagerie` | `adapter/out/messaging` | implémente un port de sortie de publication |
| `sortant-fichiers` | `adapter/out/storage` | implémente un port de sortie |
| `sortant-notification` | `adapter/out/notification` | implémente un port de sortie |
| `sortant-http` | `adapter/out/http` | implémente un port de sortie vers l'API externe |

La configuration technique d'une intégration (`@Configuration`, beans clients) va dans `<module>/config` ou dans la
configuration globale. Le domaine et l'application n'importent **jamais** une bibliothèque d'intégration.

## Règle de dépendance
Les dépendances pointent **toujours vers l'intérieur**.

```
adapter.in.web ──► application.port.in ◄── application.usecase ──► application.port.out ◄── adapter.out.persistence
                                                   │
                                                   ▼
                                                domain
```

| Couche | Peut dépendre de | Ne doit jamais dépendre de |
|---|---|---|
| `domain` | JDK uniquement | Spring, JPA, Jakarta Validation, Lombok, `application`, `adapter`, `config` |
| `application` | `domain`, `shared` | `adapter`, `config`, JPA, Spring Web, Spring Data |
| `adapter.in` | `application.port.in`, `domain` (types) | `adapter.out`, `application.usecase`, `application.port.out` |
| `adapter.out` | `application.port.out`, `domain` | `adapter.in`, `application.usecase`, `application.port.in` |
| `config` | tout | — |

Les adapters ne se parlent jamais directement : ils passent par un port.

### Communication entre modules (bounded contexts)
Un module ne connaît **jamais** les classes internes d'un autre module (`domain`, `application`, `adapter`).
Il passe par le **contrat public** de l'autre module, son package `<module>.api` :

```
loan.application.usecase.BorrowBookService
   └─► loan.application.port.out.ReserveCopyPort          (besoin de loan, nommé dans le langage de loan)
          ▲ implémenté par
       loan.adapter.out.catalog.CatalogReservationAdapter
          └─► catalog.api.CatalogApi                       (contrat public de catalog)
                 ▲ implémenté par
              catalog.adapter.in.module.CatalogApiFacade
                 └─► catalog.application.port.in.ReserveCopyUseCase
```

| Élément | Règle |
|---|---|
| `<module>.api` | Interfaces et records uniquement, en types simples (`UUID`, `String`, `int`, records du package `api`). JDK seulement : ni Spring, ni JPA, ni types du domaine du module. |
| `<module>.adapter.in.module` | Implémente le contrat `api` en appelant les ports d'entrée du module. Traduit les types `api` ↔ Command/types du domaine. |
| Module appelant | Appelle l'autre module depuis un **adapter sortant** (`adapter/out/<autre module>`) qui implémente un de ses propres ports de sortie. Jamais depuis le domaine ni depuis un use case. |
| Données | Chaque module garde ses propres tables. Pas de jointure ni de clé étrangère SQL vers les tables d'un autre module : on stocke l'identifiant (`bookId`). |

On ne crée le package `api` d'un module que lorsqu'un autre module en a besoin.

### Événements de domaine
Quand un fait métier d'un module doit déclencher quelque chose ailleurs (« la consultation est clôturée » → la
facturation crée la facture), on n'appelle pas l'autre module : on **publie un événement**.

```
consultation.domain.model.Consultation.close(...)        l'agrégat enregistre ConsultationClosed (domain.event)
consultation.application.usecase.CloseConsultationService
   └─► save(consultation) puis PublishDomainEventsPort.publish(consultation.pullEvents())
          ▲ implémenté par
       consultation.adapter.out.event.DomainEventPublisherAdapter   traduit en consultation.api.event.ConsultationClosedEvent
                                                                     et publie (ApplicationEventPublisher)
billing.adapter.in.module.ConsultationEventsListener                 écoute l'événement public, après le commit
   └─► billing.application.port.in.CreateInvoiceUseCase              port d'entrée de billing
```

| Élément | Règle |
|---|---|
| `domain/event` | Records immuables nommés au passé (`ConsultationClosed`), implémentant `DomainEvent` (interface sans logique de `shared`). Java pur. |
| Agrégat | Enregistre ses événements dans une liste interne (`registerEvent`) ; `pullEvents()` les renvoie et vide la liste. Jamais d'événement levé par `restore(...)`. |
| Use case | Sauvegarde **puis** publie par un port de sortie (`PublishDomainEventsPort`) ; il ne connaît pas les abonnés. |
| `adapter/out/event` | Traduit l'événement du domaine en événement public `<module>.api.event` (types simples) et le publie. |
| Abonné | Dans le module qui écoute, un listener de `adapter/in/module` reçoit l'événement public **après le commit** (`@TransactionalEventListener(phase = AFTER_COMMIT)`) et appelle un port d'entrée, dans une nouvelle transaction (`REQUIRES_NEW`). |
| Fiabilité | Publication en mémoire, après le commit : un événement peut être perdu si l'application s'arrête entre les deux. Pour un fait qui ne doit jamais être perdu (facturation, envoi vers un tiers), table *outbox* dans la même transaction, relue par une tâche planifiée — décision à noter dans la spec. |

Un événement public est un **contrat** : on ne retire ni ne renomme un champ sans versionner l'événement.

### Carte des contextes
Les bounded contexts et leurs relations sont décrits dans `docs/architecture/context-map.md`, tenu à jour par
l'architecte à chaque nouveau module ou nouvelle dépendance entre modules : un tableau
« module → modules dont il dépend, type de relation, moyen (appel `api` ou événement) », et un schéma Mermaid.
Types de relation utilisés : **client-fournisseur** (le module appelant exprime son besoin, le fournisseur expose son
`api`), **conformiste** (le module reprend tel quel le modèle de l'autre), **couche anti-corruption** (l'adapter sortant
traduit le modèle de l'autre module ou d'un système externe dans le langage du module — cas par défaut ici).
Chaque module garde son **langage omniprésent** : un même mot (« patient », « acte ») peut avoir un sens et des champs
différents d'un module à l'autre ; c'est normal, la traduction se fait dans les adapters.

## Ordre d'implémentation
De l'intérieur vers l'extérieur. Compiler (`./mvnw -q compile`) après chaque étape.
Les tests indiqués après chaque flèche (→) sont ceux que la couche doit avoir. Dans `/feature`, ils sont écrits par
l'agent `test-writer` après l'implémentation ; en travail direct (hors `/feature`), écris-les juste après l'étape.
1. **Domaine** : value objects, agrégats, services de domaine, exceptions → tests unitaires purs, lancés tout de suite.
2. **Application** : Command/Query, interfaces `port/in` et `port/out`, use cases `@UseCase` → tests avec des fakes des ports.
3. **Adapter sortant** (`adapter/out/persistence`) : migration Flyway, `XxxJpaEntity`, repository Spring Data,
   mapper, adapter qui implémente les ports de sortie → test `@DataJpaTest` + Testcontainers.
4. **Adapter entrant** (`adapter/in/web`) : DTO, contrôleur branché sur le port d'entrée, gestionnaire d'exceptions → `@WebMvcTest`.
5. **Config** : uniquement si un bean doit être déclaré à la main.
6. **Fin** : `./mvnw test`, `ArchitectureTest` compris.

## Règles du développeur
- Aucun import `org.springframework`, `jakarta.persistence`, `jakarta.validation` ou `lombok` dans `domain/`.
- Aucun import d'`adapter` ou de `config` dans `application/`.
- Agrégats sans setters publics : création par une méthode de fabrique métier (`Loan.open(...)`),
  reconstitution depuis la base par `restore(...)` (aucune règle rejouée).
- Identifiants métier = value objects (`record BookId(UUID value)`), jamais un `UUID` nu dans le domaine.
- Une règle métier n'est jamais dans un use case, un contrôleur, un adapter ou un mapper : le use case **orchestre**
  (charger → décider via le domaine → sauvegarder), le domaine **décide**.
- Un use case n'en appelle jamais un autre : extraire la logique commune dans le domaine.
- Un agrégat est la frontière de cohérence : une transaction ne modifie qu'**un** agrégat ; une conséquence sur un
  autre agrégat ou un autre module passe par un événement de domaine.
- Entre agrégats, référence par identifiant (`PatientId`), jamais par objet.
- Événements de domaine au passé, levés par l'agrégat, publiés par le use case **après** la sauvegarde via un port.
- Ports de sortie nommés d'après le besoin (`LoadActiveLoansPort`), jamais d'après la technique (`LoanJpaPort`).
- Le contrôleur injecte l'**interface** du use case, jamais l'implémentation ni un repository.
- La date courante vient d'un `Clock` injecté, jamais de `LocalDate.now()` sans argument.
- Les classes des adapters sont package-private quand c'est possible : seul le port est visible.
- Transactions portées par `@UseCase` (méta-annoté `@Transactional`) ; jamais dans le domaine ni sur un contrôleur.
- Si `ArchitectureTest` échoue : corriger le code, ne jamais modifier les règles ArchUnit.

## Exemples de code

### Domaine
```java
package com.example.library.loan.domain.model;

public record LoanId(UUID value) {
    public LoanId { Objects.requireNonNull(value); }
    public static LoanId newId() { return new LoanId(UUID.randomUUID()); }
}

public final class Loan {
    public static final int LOAN_DURATION_DAYS = 14;

    private final LoanId id;
    private final MemberId memberId;
    private final BookId bookId;
    private final LocalDate borrowedOn;
    private final LocalDate dueOn;
    private LocalDate returnedOn;

    private Loan(LoanId id, MemberId memberId, BookId bookId,
                 LocalDate borrowedOn, LocalDate dueOn, LocalDate returnedOn) {
        this.id = Objects.requireNonNull(id);
        this.memberId = Objects.requireNonNull(memberId);
        this.bookId = Objects.requireNonNull(bookId);
        this.borrowedOn = Objects.requireNonNull(borrowedOn);
        this.dueOn = Objects.requireNonNull(dueOn);
        this.returnedOn = returnedOn;
    }

    /** Création d'un nouvel emprunt (règle métier RM-03 : 14 jours). */
    public static Loan open(MemberId memberId, BookId bookId, LocalDate today) {
        return new Loan(LoanId.newId(), memberId, bookId, today, today.plusDays(LOAN_DURATION_DAYS), null);
    }

    /** Reconstitution depuis la persistance : aucune règle rejouée. */
    public static Loan restore(LoanId id, MemberId memberId, BookId bookId,
                               LocalDate borrowedOn, LocalDate dueOn, LocalDate returnedOn) {
        return new Loan(id, memberId, bookId, borrowedOn, dueOn, returnedOn);
    }

    public void giveBack(LocalDate today) {
        if (returnedOn != null) throw new LoanAlreadyReturnedException(id);
        this.returnedOn = today;
    }

    public boolean isOverdue(LocalDate today) { return returnedOn == null && today.isAfter(dueOn); }
    public boolean isActive() { return returnedOn == null; }
    // getters, aucun setter
}
```

```java
package com.example.library.loan.domain.service;

/** Règle portant sur plusieurs emprunts : service de domaine, sans état, sans framework. */
public final class LoanPolicy {
    public static final int MAX_ACTIVE_LOANS = 3;

    public void checkCanBorrow(List<Loan> activeLoans, LocalDate today) {
        if (activeLoans.stream().anyMatch(l -> l.isOverdue(today))) throw new MemberHasOverdueLoanException();
        if (activeLoans.size() >= MAX_ACTIVE_LOANS) throw new LoanLimitReachedException(MAX_ACTIVE_LOANS);
    }
}
```
Les exceptions métier héritent d'une `DomainException(String code)` du domaine, sans aucune notion de HTTP.

### Application
```java
// port/in
public interface BorrowBookUseCase {
    LoanId borrow(BorrowBookCommand command);
}

public record BorrowBookCommand(MemberId memberId, BookId bookId) {
    public BorrowBookCommand {
        Objects.requireNonNull(memberId, "memberId");
        Objects.requireNonNull(bookId, "bookId");
    }
}

// port/out — nommés d'après le besoin du use case
public interface LoadActiveLoansPort { List<Loan> loadActiveLoansOf(MemberId memberId); }
public interface SaveLoanPort        { void save(Loan loan); }
public interface LoadBookPort        { boolean isAvailable(BookId bookId); }
```

```java
// usecase
@UseCase
public class BorrowBookService implements BorrowBookUseCase {

    private final LoadActiveLoansPort loadActiveLoansPort;
    private final LoadBookPort loadBookPort;
    private final SaveLoanPort saveLoanPort;
    private final Clock clock;
    private final LoanPolicy loanPolicy = new LoanPolicy();

    public BorrowBookService(LoadActiveLoansPort loadActiveLoansPort, LoadBookPort loadBookPort,
                             SaveLoanPort saveLoanPort, Clock clock) {
        this.loadActiveLoansPort = loadActiveLoansPort;
        this.loadBookPort = loadBookPort;
        this.saveLoanPort = saveLoanPort;
        this.clock = clock;
    }

    @Override
    public LoanId borrow(BorrowBookCommand command) {
        LocalDate today = LocalDate.now(clock);
        if (!loadBookPort.isAvailable(command.bookId())) throw new BookNotAvailableException(command.bookId());
        loanPolicy.checkCanBorrow(loadActiveLoansPort.loadActiveLoansOf(command.memberId()), today);
        Loan loan = Loan.open(command.memberId(), command.bookId(), today);
        saveLoanPort.save(loan);
        return loan.getId();
    }
}
```

Annotation `@UseCase` (compromis assumé : les classes `application` n'importent qu'elle, aucune dépendance Spring directe) :
```java
package com.example.library.shared;

@Target(ElementType.TYPE)
@Retention(RetentionPolicy.RUNTIME)
@Documented
@Component
@Transactional
public @interface UseCase {}
```

### Adapter entrant (web)
```java
@RestController
@RequestMapping("/api/v1/loans")
class LoanController {
    private final BorrowBookUseCase borrowBookUseCase;   // l'interface, jamais BorrowBookService

    LoanController(BorrowBookUseCase borrowBookUseCase) { this.borrowBookUseCase = borrowBookUseCase; }

    @PostMapping
    @PreAuthorize("hasRole('MEMBER')")
    ResponseEntity<LoanResponse> borrow(@Valid @RequestBody BorrowBookRequest request,
                                        @AuthenticationPrincipal Jwt jwt) {
        var command = new BorrowBookCommand(new MemberId(UUID.fromString(jwt.getSubject())),
                                            new BookId(request.bookId()));
        LoanId id = borrowBookUseCase.borrow(command);
        return ResponseEntity.created(URI.create("/api/v1/loans/" + id.value()))
                             .body(new LoanResponse(id.value()));
    }
}

record BorrowBookRequest(@NotNull UUID bookId) {}
record LoanResponse(UUID id) {}
```
Un `@RestControllerAdvice` du même package traduit `DomainException` en `ProblemDetail` (409/422) et les « not found » en 404.

### Adapter entrant (MCP)
Optionnel (`/add-mcp-server`). Un outil MCP est un **adapter entrant comme un contrôleur** : il n'appelle que des ports
d'entrée et ne voit jamais le domaine directement. La description de l'outil et de ses paramètres est lue par le modèle
pour choisir l'outil : c'est un contrat, aussi précis qu'une documentation d'API.
```java
package com.example.library.catalog.adapter.in.mcp;

@Component
public class CatalogMcpTools {                      // public : le SDK MCP appelle la méthode par réflexion
    private final GetBookByIsbnUseCase getBookByIsbn;

    public CatalogMcpTools(GetBookByIsbnUseCase getBookByIsbn) { this.getBookByIsbn = getBookByIsbn; }

    @McpTool(name = "get_book",
             description = "Renvoie la fiche d'un livre du catalogue à partir de son ISBN-13 : titre, auteur, "
                         + "exemplaires disponibles et total. Erreur si aucun livre ne porte cet ISBN.")
    public BookView getBook(@McpToolParam(description = "ISBN-13, 13 chiffres (tirets et espaces acceptés)",
                                          required = true) String isbn) {
        return BookView.from(getBookByIsbn.get(new GetBookByIsbnQuery(isbn)));   // exception métier → isError = true
    }
}

public record BookView(String isbn, String title, String author, int availableCopies, int totalCopies) { … }   // pas d'id technique
```
- **Lecture seule par défaut.** Un outil qui modifie des données exige un JWT et `@PreAuthorize`, comme un endpoint REST.
- Les erreurs métier deviennent un résultat `isError = true` avec un message clair, jamais une stack trace.
- Les paramètres sont typés (le schéma JSON exposé au modèle en découle) et bornés (`limit` de 1 à 20, par exemple).

### Adapter sortant (persistance)
```java
@Entity @Table(name = "loan")
class LoanJpaEntity { @Id UUID id; UUID memberId; UUID bookId; LocalDate borrowedOn; LocalDate dueOn; LocalDate returnedOn; }

interface LoanJpaRepository extends JpaRepository<LoanJpaEntity, UUID> {
    List<LoanJpaEntity> findByMemberIdAndReturnedOnIsNull(UUID memberId);
}

@Component
class LoanPersistenceAdapter implements LoadActiveLoansPort, SaveLoanPort {
    private final LoanJpaRepository repository;
    private final LoanPersistenceMapper mapper;   // utilise Loan.restore(...)
    // constructeur

    @Override public List<Loan> loadActiveLoansOf(MemberId memberId) {
        return repository.findByMemberIdAndReturnedOnIsNull(memberId.value()).stream().map(mapper::toDomain).toList();
    }
    @Override public void save(Loan loan) { repository.save(mapper.toJpa(loan)); }
}
```

### Événement de domaine
```java
package com.example.library.shared;

public interface DomainEvent { Instant occurredOn(); }      // type transverse sans logique, commun aux modules
```
```java
package com.example.library.loan.domain.event;

public record LoanOpened(LoanId loanId, BookId bookId, Instant occurredOn) implements DomainEvent {}
```
```java
// Dans l'agrégat
private final List<DomainEvent> events = new ArrayList<>();

public static Loan open(MemberId memberId, BookId bookId, LocalDate today, Instant now) {
    Loan loan = new Loan(LoanId.newId(), memberId, bookId, today, today.plusDays(LOAN_DURATION_DAYS), null);
    loan.events.add(new LoanOpened(loan.id, bookId, now));
    return loan;
}

public List<DomainEvent> pullEvents() {
    List<DomainEvent> pulled = List.copyOf(events);
    events.clear();
    return pulled;
}
```
```java
// Use case : sauvegarde puis publication
saveLoanPort.save(loan);
publishDomainEventsPort.publish(loan.pullEvents());
```
```java
package com.example.library.loan.adapter.out.event;

@Component
class DomainEventPublisherAdapter implements PublishDomainEventsPort {
    private final ApplicationEventPublisher publisher;
    // constructeur

    @Override
    public void publish(List<DomainEvent> events) {
        events.forEach(e -> publisher.publishEvent(toPublic(e)));   // LoanOpened → loan.api.event.LoanOpenedEvent
    }
}
```
```java
package com.example.library.catalog.adapter.in.module;

@Component
class LoanEventsListener {
    private final MarkCopyBorrowedUseCase markCopyBorrowed;          // port d'entrée de catalog
    // constructeur

    @TransactionalEventListener(phase = TransactionPhase.AFTER_COMMIT)
    @Transactional(propagation = Propagation.REQUIRES_NEW)
    void on(LoanOpenedEvent event) {                                 // record de loan.api.event
        markCopyBorrowed.mark(new MarkCopyBorrowedCommand(new BookId(event.bookId())));
    }
}
```
Après le commit, la transaction d'origine est terminée : sans `REQUIRES_NEW` sur le listener, les écritures du use
case appelé ne seraient jamais validées. Le listener ouvre donc toujours une **nouvelle** transaction.

### Contrat entre modules
```java
package com.example.library.catalog.api;

/** Contrat public de catalog pour les autres modules. JDK uniquement. */
public interface CatalogApi {
    ReservationResult reserveCopy(UUID bookId);
    void releaseCopy(UUID bookId);
}

public record ReservationResult(boolean reserved, String reason) {}
```
```java
package com.example.library.catalog.adapter.in.module;

@Component
class CatalogApiFacade implements CatalogApi {
    private final ReserveCopyUseCase reserveCopyUseCase;      // port d'entrée de catalog
    private final ReleaseCopyUseCase releaseCopyUseCase;
    // constructeur

    @Override
    public ReservationResult reserveCopy(UUID bookId) {
        try {
            reserveCopyUseCase.reserve(new ReserveCopyCommand(new BookId(bookId)));
            return new ReservationResult(true, null);
        } catch (NoCopyAvailableException e) {
            return new ReservationResult(false, e.getCode());
        }
    }

    @Override
    public void releaseCopy(UUID bookId) { releaseCopyUseCase.release(new ReleaseCopyCommand(new BookId(bookId))); }
}
```
```java
package com.example.library.loan.adapter.out.catalog;

@Component
class CatalogReservationAdapter implements ReserveCopyPort {    // port de sortie de loan
    private final CatalogApi catalogApi;
    // constructeur

    @Override
    public boolean reserveCopy(BookId bookId) {                  // BookId de loan, pas celui de catalog
        return catalogApi.reserveCopy(bookId.value()).reserved();
    }
}
```

## Tests par couche
| Couche | Type de test | Outils | Exemple |
|---|---|---|---|
| `domain` | unitaire pur, rapide | JUnit 5, AssertJ — ni Spring, ni Mockito | `Loan.open` fixe l'échéance à J+14 |
| `application` | unitaire, ports simulés | JUnit 5 + **fakes en mémoire** des ports, `Clock.fixed(...)` | refus du 4ᵉ emprunt actif |
| `adapter.in.web` | slice web | `@WebMvcTest`, MockMvc, use case en `@MockitoBean` | 201 + Location ; 403 sans rôle ; 409 si limite |
| `adapter.out.persistence` | intégration | `@DataJpaTest` + Testcontainers PostgreSQL | l'adapter relit ce qu'il a sauvé |
| `adapter.in.mcp` | unitaire + sécurité | JUnit 5 + use cases mockés ; MockMvc pour `/mcp` | message `isError` si livre absent ; `/mcp` → 401 sans JWT hors profil `mcp-local` |
| `adapter.in.module` | unitaire | JUnit 5 + use cases mockés | `reserveCopy` renvoie `reserved=false` si plus d'exemplaire |
| `adapter.out.<autre module>` | unitaire | JUnit 5 + `<Module>Api` mocké | traduction des types `api` vers ceux du module |
| événements (`domain`) | unitaire pur | JUnit 5, AssertJ | `Loan.open` enregistre `LoanOpened` ; `pullEvents()` vide la liste ; `restore` n'en lève aucun |
| `adapter.in.module` (listener) | unitaire | JUnit 5 + use case mocké | l'événement public appelle le bon port d'entrée |
| architecture | règles | ArchUnit (`ArchitectureTest`) | toujours vert |

- Une règle métier se teste **d'abord dans le domaine** ; le test de use case vérifie l'orchestration.
- Fakes réutilisables dans `src/test/java/.../<context>/application/fake/`
  (`InMemoryLoanRepository implements LoadActiveLoansPort, SaveLoanPort`).

## Grille de revue
Toute violation de la règle de dépendance est **BLOQUANT**.
- `@Entity`, `@Column` ou tout import Spring/JPA/Lombok dans `domain` → créer une `XxxJpaEntity` dans l'adapter.
- Contrôleur qui injecte un `JpaRepository`, une classe `usecase` concrète ou un port de sortie.
- Règle métier (`if (activeLoans.size() >= 3)`) dans un use case, un contrôleur, un adapter ou un mapper.
- Port de sortie nommé d'après la technique (`LoanJpaPort`).
- Use case qui en appelle un autre.
- Setters publics sur un agrégat ; identifiant métier en `UUID` nu dans le domaine.
- `LocalDate.now()` sans `Clock`.
- Use case qui renvoie une `XxxJpaEntity` ou un DTO web.
- Un module qui importe une classe d'un autre module hors de son package `api` (`catalog.domain…`, `catalog.application…`).
- Un package `api` qui expose des types du domaine, des entités JPA ou des annotations Spring.
- Un appel à un autre module depuis le domaine ou un use case, au lieu d'un adapter sortant.
- Une clé étrangère SQL ou une jointure vers les tables d'un autre module.
- Outil MCP qui appelle un port de sortie, un use case concret ou un repository ; outil qui renvoie un objet du domaine,
  une entité JPA ou un id technique ; outil d'écriture sans JWT ni `@PreAuthorize` ; description vague ou paramètre non borné.
- Une transaction qui modifie plusieurs agrégats, ou un use case qui appelle un autre module pour une conséquence
  qui devrait passer par un événement.
- Événement publié avant la sauvegarde, ou levé ailleurs que dans l'agrégat ; événement du domaine exposé tel quel
  aux autres modules (au lieu d'un événement public `api.event`) ; listener qui écoute avant le commit.
- Nouveau module ou nouvelle dépendance entre modules sans mise à jour de `docs/architecture/context-map.md`.
- `ArchitectureTest` absent, modifié ou rouge.

## Format de réponse finale
```
Architecture appliquée : hexagonal

Fichiers créés / modifiés
- domain        : …
- application   : …
- adapter.out   : …
- adapter.in    : …
- config        : …
- migrations    : …

Vérifications
- Compilation        : OK / KO
- Tests              : <n> passés, <n> échoués
- ArchitectureTest   : OK / KO

Règles métier couvertes : RM-xx → classe(s) du domaine
Points d'attention : …
```
