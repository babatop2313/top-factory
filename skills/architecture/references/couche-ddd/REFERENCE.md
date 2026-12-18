# Référence d'architecture — En couches + DDD pragmatique (couche puis module)

## Résumé
- **Architecture active : en couches + DDD pragmatique.** Découpage **par couche d'abord, puis par module**
  (bounded context) : `controller/<module>`, `service/<module>`, `domain/<module>`, `repository/<module>`…
- **Règle de dépendance : `controller → service → repository → domain`, jamais l'inverse ni en sautant une couche.**
- DDD pragmatique : les **entités JPA sont les agrégats** et protègent leurs invariants (pas de setter public) ;
  les value objects sont des `@Embeddable` ; les services orchestrent les cas d'usage et portent les transactions.
- Un contrôleur n'appelle que des services et ne manipule que des DTO : jamais de repository, jamais d'entité.
- Un repository n'est appelé que par un service du **même module**. Le domaine ne dépend d'aucune autre couche.
- Entre modules : uniquement par la façade `<Module>Api` de `service/<module>`, et ses DTO. Les agrégats de
  modules différents se référencent **par identifiant**, jamais par une relation JPA.
- Les services ne connaissent pas HTTP (pas de `ResponseEntity`, pas de `HttpServletRequest`).
- Ordre d'implémentation : migration → domaine → repository → DTO + mapper → service (+ `Api`) → contrôleur.
- `ArchitectureTest` (ArchUnit) doit toujours passer.

## Structure des packages
```
com.example.<app>/
  controller/<module>/    contrôleurs REST (@RestController) du module       ex. controller/catalog/BookController
  controller/             @RestControllerAdvice global (traduction des exceptions en ProblemDetail)
  mcp/<module>/           outils MCP (@McpTool) — optionnel, voir /add-mcp-server
  dto/<module>/           records request / response                          ex. dto/catalog/BookResponse
  mapper/<module>/        conversions domaine ↔ DTO                            ex. mapper/catalog/BookMapper
  service/<module>/       cas d'usage, transactions, orchestration            ex. service/catalog/BookService
                          + façade publique <Module>Api (seule porte d'entrée pour les autres modules)
  domain/<module>/        agrégats (@Entity), value objects (@Embeddable), enums, exceptions et événements métier
                                                                              ex. domain/catalog/Book, domain/catalog/Isbn
  repository/<module>/    interfaces Spring Data, une par agrégat             ex. repository/catalog/BookRepository
  config/                 configuration globale (sécurité, Clock, intégrations…)
  common/                 types transverses : BusinessException (avec code), pagination, utilitaires
```
- Le module est **toujours** le deuxième segment : `controller/catalog`, `service/catalog`, `domain/catalog`.
  Un même module porte le même nom dans toutes les couches.
- Pas de package par fonctionnalité contenant ses propres couches (`catalog/controller`) : c'est l'inverse ici.
- Un point d'entrée transverse (façade FHIR, export…) se découpe aussi par module : `controller/<module>/fhir/`
  appelle les services de son module. Pas de `controller/fhir/` qui appellerait les services de tous les modules.
- Un agrégat = une entité racine (`Book`), avec éventuellement des entités internes et des value objects.
  On ne charge ni ne modifie une entité interne sans passer par sa racine.

### Rôles techniques
Où va chaque rôle technique d'une intégration (skill `integrations`). Source machine : `roles.conf`.
Comme les autres couches, chaque package est découpé par module : `<rôle>/<module>/`.

| Rôle | Package | Règle |
|---|---|---|
| `entrant-http` | `controller/<module>` | appelle le service du module |
| `entrant-messagerie` | `listener/<module>` | consommateur : appelle le service du module, comme un contrôleur |
| `entrant-mcp` | `mcp/<module>` | appelle le service du module |
| `sortant-persistance` | `repository/<module>`, `domain/<module>` | repositories appelés uniquement par le service du module |
| `sortant-cache` | `cache/<module>` | appelé uniquement par le service |
| `sortant-messagerie` | `publisher/<module>` | appelé uniquement par le service |
| `sortant-fichiers` | `storage/<module>` | appelé uniquement par le service |
| `sortant-notification` | `notification/<module>` | appelé uniquement par le service |
| `sortant-http` | `client/<module>` | appelé uniquement par le service |

La configuration technique d'une intégration va dans `config/`. `ArchitectureTest` place `listener` au niveau des
contrôleurs et `cache`, `publisher`, `storage`, `notification`, `client` dans une couche « Infra » accessible au seul service.

## Règle de dépendance
```
controller ──► service ──► repository ──► domain
    │            │  │                        ▲
    │            │  └──────► mapper ─────────┤
    ▼            ▼             │             │
   dto ◄──────── dto ◄─────────┘   service ──┘  (le service manipule les agrégats)

service/<module A> ──► service/<module B>/<B>Api   (seul passage entre modules)
```

| Couche | Peut dépendre de | Ne doit jamais dépendre de |
|---|---|---|
| `controller`, `mcp`, `listener` | `service`, `dto`, `common` | `repository`, `domain`, `mapper` |
| `service` | `repository`, `domain`, `dto`, `mapper`, infra (`cache`…), `common`, `<Autre>Api` d'un autre module | `controller`, Spring Web (`org.springframework.web`, `ResponseEntity`), repository ou domaine d'un autre module |
| `mapper` | `domain`, `dto`, `common` | `controller`, `service`, `repository` |
| `repository` | `domain` | `service`, `controller`, `dto`, `mapper` |
| `domain` | JDK, JPA (`jakarta.persistence`), `common` | toutes les autres couches, Spring Web, le domaine d'un autre module |
| `dto` | JDK, Bean Validation, `common` | toutes les autres couches |
| `config` | tout | — |

### Communication entre modules
- Un module n'en appelle un autre que par la classe **`service/<autre>/<Autre>Api`** et ses **DTO**
  (`dto/<autre>`). Jamais son repository, son domaine, son mapper, son contrôleur ni ses autres services.
- `<Autre>Api` est une classe `@Service` publique et stable : méthodes métier explicites, DTO en entrée et en sortie.
  Elle n'est appelée que par des **services** d'autres modules (les contrôleurs du module utilisent ses services habituels).
- Elle n'est créée que lorsqu'un autre module en a besoin.
- Chaque module garde ses propres tables. Une référence vers un autre module est un identifiant (`UUID bookId`),
  jamais un `@ManyToOne` vers une entité d'un autre module.
- Les exceptions métier d'un module peuvent être attrapées par un autre ; à défaut, on attrape `BusinessException`.
- Un appel à `<Autre>Api` participe à la transaction de l'appelant. Si deux modules doivent écrire dans la même
  transaction, c'est une décision à noter dans `docs/decisions.md` ; sinon, préférer un événement publié après commit.

## Ordre d'implémentation
Du stockage vers l'exposition. Compiler (`./mvnw -q compile`) après chaque étape.
Les tests indiqués après chaque flèche (→) sont ceux que la couche doit avoir. Dans `/feature`, ils sont écrits par
l'agent `test-writer` après l'implémentation ; en travail direct (hors `/feature`), écris-les juste après l'étape.
1. **Migration Flyway** : `V<n+1>__<description>.sql`.
2. **Domaine** (`domain/<module>`) : agrégat (`@Entity`), value objects (`@Embeddable`), méthodes métier qui protègent
   les invariants, exceptions métier → tests unitaires purs de l'agrégat et des value objects.
3. **Repository** (`repository/<module>`) : interface Spring Data par agrégat → test `@DataJpaTest` + Testcontainers
   si une requête n'est pas triviale.
4. **DTO + mapper** (`dto/<module>`, `mapper/<module>`) : records request/response, conversions.
5. **Service** (`service/<module>`) : cas d'usage, transactions, appels à d'autres modules par leur `Api`
   → tests unitaires (Mockito ou fakes). Façade `<Module>Api` si un autre module en a besoin.
6. **Contrôleur** (`controller/<module>`) : endpoints, validation `@Valid`, sécurité `@PreAuthorize` → `@WebMvcTest`.
7. **Fin** : `./mvnw test`, `ArchitectureTest` compris.

## Règles du développeur
- **Agrégats riches** : pas de setter public sur une entité ; l'état change par des méthodes métier nommées
  (`book.borrowCopy()`, `patient.archive()`) qui vérifient les invariants. Constructeur `protected` sans argument pour JPA.
  Lombok : `@Getter` autorisé, jamais `@Setter` ni `@Data` sur une entité.
- **Value objects** : `@Embeddable` immuables, validés à la construction (`new Isbn("978...")` refuse un format invalide).
- Une règle qui ne concerne qu'un agrégat et ses champs va **dans l'agrégat** ; une règle qui coordonne plusieurs
  agrégats, un repository ou un autre module va **dans le service**.
- Le contrôleur ne contient **aucune** logique métier : il valide le format, appelle un service, renvoie un DTO.
- Jamais d'entité dans une signature de contrôleur (paramètre ou retour) : toujours un DTO.
- Le service reçoit et renvoie des DTO (ou des types simples) ; la conversion se fait dans le service via le mapper.
- Un repository par agrégat racine, jamais pour une entité interne ; il n'est appelé que par un service du même module.
- Entre modules : `<Autre>Api` et ses DTO uniquement ; référence par identifiant.
- Injection par constructeur uniquement ; `@Transactional(readOnly = true)` au niveau de la classe de service,
  `@Transactional` sur les méthodes d'écriture.
- Le service ne connaît pas HTTP : il lève des exceptions métier (qui étendent `common.BusinessException`, avec un
  `code`), traduites en `ProblemDetail` par le `@RestControllerAdvice` global de `controller/`.
- La date courante vient d'un `Clock` injecté (service, ou passé en paramètre à la méthode de l'agrégat).
- Pagination obligatoire sur les listes (`Pageable`), `fetch = LAZY` par défaut sur les relations, attention aux N+1.
- Si `ArchitectureTest` échoue : corriger le code, ne jamais modifier les règles ArchUnit.

## Exemples de code

### Agrégat et value object
```java
package com.example.library.domain.catalog;

@Embeddable
public record Isbn(@Column(name = "isbn", length = 13, nullable = false) String value) {
    public Isbn {
        if (value == null || !value.matches("\\d{13}")) throw new InvalidIsbnException(value);
    }
}
```
```java
package com.example.library.domain.catalog;

@Entity
@Table(name = "book")
public class Book {
    @Id
    private UUID id;
    @Embedded
    private Isbn isbn;
    @Column(nullable = false)
    private String title;
    @Column(name = "available_copies", nullable = false)
    private int availableCopies;

    protected Book() {}   // pour JPA

    public static Book register(Isbn isbn, String title, int copies) {
        if (copies < 1) throw new InvalidCopiesException(copies);
        Book book = new Book();
        book.id = UUID.randomUUID();
        book.isbn = isbn;
        book.title = title;
        book.availableCopies = copies;
        return book;
    }

    /** Invariant de l'agrégat (RM-04). */
    public void borrowCopy() {
        if (availableCopies == 0) throw new NoCopyAvailableException(isbn.value());
        availableCopies--;
    }

    public UUID getId() { return id; }
    public Isbn getIsbn() { return isbn; }
    public String getTitle() { return title; }
    public int getAvailableCopies() { return availableCopies; }
}
```
```java
package com.example.library.domain.catalog;

public class NoCopyAvailableException extends BusinessException {   // common.BusinessException
    public NoCopyAvailableException(String isbn) {
        super("NO_COPY_AVAILABLE", "Aucun exemplaire disponible pour " + isbn);
    }
}
```

### Repository
```java
package com.example.library.repository.catalog;

public interface BookRepository extends JpaRepository<Book, UUID> {
    boolean existsByIsbn(Isbn isbn);
}
```

### DTO et mapper
```java
package com.example.library.dto.catalog;

public record BookCreateRequest(
    @NotBlank @Pattern(regexp = "\\d{13}") String isbn,
    @NotBlank @Size(max = 200) String title,
    @Min(1) int copies) {}

public record BookResponse(UUID id, String isbn, String title, int availableCopies) {}
```
```java
package com.example.library.mapper.catalog;

@Component
public class BookMapper {
    public BookResponse toResponse(Book book) {
        return new BookResponse(book.getId(), book.getIsbn().value(), book.getTitle(), book.getAvailableCopies());
    }
}
```

### Service et façade du module
```java
package com.example.library.service.catalog;

@Service
@Transactional(readOnly = true)
public class BookService {
    private final BookRepository bookRepository;
    private final BookMapper bookMapper;

    public BookService(BookRepository bookRepository, BookMapper bookMapper) {
        this.bookRepository = bookRepository;
        this.bookMapper = bookMapper;
    }

    @Transactional
    public BookResponse register(BookCreateRequest request) {
        Isbn isbn = new Isbn(request.isbn());
        if (bookRepository.existsByIsbn(isbn)) throw new IsbnAlreadyUsedException(isbn.value());   // RM-07
        return bookMapper.toResponse(bookRepository.save(Book.register(isbn, request.title(), request.copies())));
    }
}
```
```java
package com.example.library.service.catalog;

/** Seule porte d'entrée du module catalog pour les autres modules. */
@Service
@Transactional(readOnly = true)
public class CatalogApi {
    private final BookRepository bookRepository;

    public CatalogApi(BookRepository bookRepository) { this.bookRepository = bookRepository; }

    @Transactional
    public void borrowCopy(UUID bookId) {
        bookRepository.findById(bookId).orElseThrow(() -> new BookNotFoundException(bookId)).borrowCopy();
    }
}
```
```java
package com.example.library.service.loan;

@Service
@Transactional(readOnly = true)
public class LoanService {
    private final CatalogApi catalogApi;           // jamais BookRepository ni Book
    private final LoanRepository loanRepository;
    private final Clock clock;
    // constructeur …

    @Transactional
    public LoanResponse borrow(UUID bookId, UUID memberId) {
        catalogApi.borrowCopy(bookId);
        Loan loan = loanRepository.save(Loan.open(bookId, memberId, LocalDate.now(clock)));   // référence par identifiant
        return loanMapper.toResponse(loan);
    }
}
```

### Contrôleur
```java
package com.example.library.controller.catalog;

@RestController
@RequestMapping("/api/v1/books")
public class BookController {
    private final BookService bookService;

    public BookController(BookService bookService) { this.bookService = bookService; }

    @PostMapping
    @PreAuthorize("hasRole('LIBRARIAN')")
    public ResponseEntity<BookResponse> register(@Valid @RequestBody BookCreateRequest request) {
        BookResponse created = bookService.register(request);
        return ResponseEntity.created(URI.create("/api/v1/books/" + created.id())).body(created);
    }
}
```
Un `@RestControllerAdvice` global dans `controller/` traduit `BusinessException` en `ProblemDetail` (champ `code`) :
`XxxNotFoundException` → 404, conflit → 409, règle métier violée → 422.

### Outil MCP
Optionnel (`/add-mcp-server`). Un outil MCP joue le même rôle qu'un contrôleur : il appelle le **service** du module,
renvoie des **DTO** et ne touche jamais au repository ni au domaine.
```java
package com.example.library.mcp.catalog;

@Component
public class CatalogMcpTools {
    private final BookService bookService;

    public CatalogMcpTools(BookService bookService) { this.bookService = bookService; }

    @McpTool(name = "get_book",
             description = "Renvoie la fiche d'un livre du catalogue à partir de son ISBN-13. Erreur si le livre n'existe pas.")
    public BookResponse getBook(@McpToolParam(description = "ISBN-13, 13 chiffres", required = true) String isbn) {
        return bookService.getByIsbn(isbn);
    }
}
```
Lecture seule par défaut ; un outil d'écriture exige un JWT et `@PreAuthorize`. Erreurs : message clair, jamais de stack trace.

## Tests par couche
| Couche | Type de test | Outils | Exemple |
|---|---|---|---|
| `domain` | unitaire pur | JUnit 5, AssertJ | `borrowCopy()` refuse sans exemplaire ; `new Isbn("12")` refusé |
| `service` | unitaire | JUnit 5 + Mockito (repository et `<Autre>Api` mockés) ou fakes, `Clock.fixed(...)` | ISBN déjà utilisé → `IsbnAlreadyUsedException` |
| `repository` | intégration | `@DataJpaTest` + Testcontainers PostgreSQL | requête dérivée ou `@Query` non triviale, mapping des `@Embeddable` |
| `controller` | slice web | `@WebMvcTest`, MockMvc, service en `@MockitoBean` | 201 + Location ; 400 si ISBN invalide ; 403 sans rôle ; 409 si doublon |
| `mcp` | unitaire + sécurité | JUnit 5 + service mocké ; MockMvc pour `/mcp` | `isError` si livre absent ; `/mcp` → 401 sans JWT hors profil `mcp-local` |
| architecture | règles | ArchUnit (`ArchitectureTest`) | toujours vert |

- Un invariant d'agrégat se teste **dans le domaine** ; une règle de coordination se teste **dans le service**.
- Le test de contrôleur vérifie le contrat HTTP (codes, validation, sécurité, format `ProblemDetail`), pas la règle métier.

## Grille de revue
Toute violation de la règle de dépendance est **BLOQUANT**.
- Contrôleur qui injecte un repository ou manipule une entité du domaine (paramètre, retour, variable).
- Logique métier dans un contrôleur, ou invariant d'agrégat écrit dans le service (`if (book.getAvailableCopies() == 0)`)
  au lieu d'une méthode de l'agrégat.
- Setter public, `@Setter` ou `@Data` sur une entité ; value object mutable ou non validé.
- Service qui importe `org.springframework.web` ou renvoie une `ResponseEntity`.
- Repository appelé hors d'un service du même module ; repository pour une entité interne d'un agrégat.
- Module qui utilise le repository, le domaine, le mapper, le contrôleur ou un service autre que `<Autre>Api` d'un autre module.
- Relation JPA (`@ManyToOne`, `@OneToMany`…) vers une entité d'un autre module.
- Package par fonctionnalité contenant ses couches (`catalog/controller`) au lieu de `controller/catalog`.
- Liste non paginée, relation `EAGER`, N+1.
- `LocalDate.now()` sans `Clock`.
- Outil MCP qui utilise un repository ou renvoie une entité ; outil d'écriture sans JWT ni `@PreAuthorize`.
- `ArchitectureTest` absent, modifié ou rouge.

## Format de réponse finale
```
Architecture appliquée : couche-ddd

Fichiers créés / modifiés
- migrations  : …
- domain      : …
- repository  : …
- dto / mapper: …
- service     : … (Api : …)
- controller  : …
- config      : …

Vérifications
- Compilation        : OK / KO
- Tests              : <n> passés, <n> échoués
- ArchitectureTest   : OK / KO

Règles métier couvertes : RM-xx → agrégat / service
Appels entre modules : <module> → <Autre>Api.<méthode> (ou aucun)
Points d'attention : …
```
