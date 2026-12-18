// architecture: couche-ddd
// Généré par la Top Factory (/init-architecture). Ne pas modifier les règles : corriger le code.
package __BASE_PACKAGE__;

import com.tngtech.archunit.base.DescribedPredicate;
import com.tngtech.archunit.core.domain.JavaClass;
import com.tngtech.archunit.core.importer.ImportOption;
import com.tngtech.archunit.junit.AnalyzeClasses;
import com.tngtech.archunit.junit.ArchTest;
import com.tngtech.archunit.lang.ArchRule;

import static com.tngtech.archunit.base.DescribedPredicate.alwaysTrue;
import static com.tngtech.archunit.core.domain.JavaClass.Predicates.resideInAPackage;
import static com.tngtech.archunit.core.domain.JavaClass.Predicates.resideInAnyPackage;
import static com.tngtech.archunit.core.domain.JavaClass.Predicates.simpleNameEndingWith;
import static com.tngtech.archunit.lang.syntax.ArchRuleDefinition.classes;
import static com.tngtech.archunit.lang.syntax.ArchRuleDefinition.methods;
import static com.tngtech.archunit.lang.syntax.ArchRuleDefinition.noClasses;
import static com.tngtech.archunit.library.Architectures.layeredArchitecture;
import static com.tngtech.archunit.library.dependencies.SlicesRuleDefinition.slices;

/**
 * Architecture en couches + DDD pragmatique, découpage couche puis module :
 * __BASE_PACKAGE__.<couche>.<module>.<Classe>. Les couches sont ancrées sur le package racine
 * (pour ne pas confondre org.springframework.data.domain ou .repository avec nos couches).
 */
@AnalyzeClasses(packages = "__BASE_PACKAGE__", importOptions = ImportOption.DoNotIncludeTests.class)
class ArchitectureTest {

    private static final String BASE = "__BASE_PACKAGE__";

    /** Façade publique d'un module : service/<module>/<Module>Api. */
    private static final DescribedPredicate<JavaClass> MODULE_API =
        resideInAPackage(BASE + ".service..").and(simpleNameEndingWith("Api"));

    /** Exceptions métier d'un module, qu'un autre module peut attraper. */
    private static final DescribedPredicate<JavaClass> BUSINESS_EXCEPTION =
        resideInAPackage(BASE + ".domain..").and(simpleNameEndingWith("Exception"));

    @ArchTest
    static final ArchRule layers_are_respected = layeredArchitecture()
        .consideringOnlyDependenciesInLayers()
        .withOptionalLayers(true)   // Mcp, Listener, Infra… n'existent qu'avec leur première classe
        .layer("Controller").definedBy(BASE + ".controller..")
        .layer("Mcp").definedBy(BASE + ".mcp..")
        .layer("Listener").definedBy(BASE + ".listener..")
        .layer("Infra").definedBy(BASE + ".cache..", BASE + ".publisher..", BASE + ".storage..",
                                  BASE + ".notification..", BASE + ".client..")
        .layer("Service").definedBy(BASE + ".service..")
        .layer("Mapper").definedBy(BASE + ".mapper..")
        .layer("Repository").definedBy(BASE + ".repository..")
        .layer("Domain").definedBy(BASE + ".domain..")
        .layer("Dto").definedBy(BASE + ".dto..")
        .whereLayer("Controller").mayNotBeAccessedByAnyLayer()
        .whereLayer("Mcp").mayNotBeAccessedByAnyLayer()
        .whereLayer("Listener").mayNotBeAccessedByAnyLayer()
        .whereLayer("Service").mayOnlyBeAccessedByLayers("Controller", "Mcp", "Listener", "Service")
        .whereLayer("Infra").mayOnlyBeAccessedByLayers("Service")
        .whereLayer("Mapper").mayOnlyBeAccessedByLayers("Service")
        .whereLayer("Repository").mayOnlyBeAccessedByLayers("Service")
        .whereLayer("Domain").mayOnlyBeAccessedByLayers("Repository", "Service", "Mapper", "Infra")
        .whereLayer("Dto").mayOnlyBeAccessedByLayers("Controller", "Mcp", "Listener", "Service", "Mapper", "Infra")
        .because("point d'entrée (contrôleur, outil MCP, consommateur) → service → repository / infra → domaine, sans saut de couche");

    @ArchTest
    static final ArchRule services_do_not_know_http = noClasses().that().resideInAPackage(BASE + ".service..")
        .should().dependOnClassesThat().resideInAnyPackage("org.springframework.web..", "jakarta.servlet..")
        .orShould().dependOnClassesThat().haveFullyQualifiedName("org.springframework.http.ResponseEntity")
        .because("un service ne connaît pas HTTP : il lève des exceptions métier");

    @ArchTest
    static final ArchRule domain_is_independent = noClasses().that().resideInAPackage(BASE + ".domain..")
        .should().dependOnClassesThat().resideInAnyPackage(
            BASE + ".controller..", BASE + ".mcp..", BASE + ".listener..", BASE + ".service..",
            BASE + ".repository..", BASE + ".dto..", BASE + ".mapper..",
            BASE + ".cache..", BASE + ".publisher..", BASE + ".storage..", BASE + ".notification..", BASE + ".client..",
            "org.springframework.web..")
        .because("le domaine ne dépend d'aucune autre couche");

    @ArchTest
    static final ArchRule entities_live_in_domain = classes().that().areAnnotatedWith("jakarta.persistence.Entity")
        .or().areAnnotatedWith("jakarta.persistence.Embeddable")
        .should().resideInAPackage(BASE + ".domain..")
        .because("les agrégats et les value objects JPA appartiennent au domaine");

    @ArchTest
    static final ArchRule entities_have_no_public_setters = methods()
        .that().areDeclaredInClassesThat().areAnnotatedWith("jakarta.persistence.Entity")
        .and().haveNameStartingWith("set")
        .should().notBePublic()
        .because("un agrégat change d'état par des méthodes métier qui protègent ses invariants, pas par des setters");

    @ArchTest
    static final ArchRule modules_talk_only_through_their_api = slices().matching(BASE + ".*.(*)..")
        .should().notDependOnEachOther()
        .ignoreDependency(resideInAnyPackage(BASE + ".config..", BASE + ".common.."), alwaysTrue())
        .ignoreDependency(alwaysTrue(), resideInAnyPackage(BASE + ".config..", BASE + ".common..", BASE + ".dto.."))
        .ignoreDependency(alwaysTrue(), MODULE_API)
        .ignoreDependency(alwaysTrue(), BUSINESS_EXCEPTION)
        .because("un module n'utilise un autre module que par sa façade <Module>Api, ses DTO et ses exceptions métier "
               + "(jamais son repository, son domaine ni ses autres services : référence par identifiant)");

    @ArchTest
    static final ArchRule module_api_is_called_by_services_only = classes().that(MODULE_API)
        .should().onlyBeAccessed().byAnyPackage(BASE + ".service..")
        .because("la façade <Module>Api est réservée aux services des autres modules");

    @ArchTest
    static final ArchRule common_is_independent = noClasses().that().resideInAPackage(BASE + ".common..")
        .should().dependOnClassesThat().resideInAnyPackage(
            BASE + ".controller..", BASE + ".mcp..", BASE + ".listener..", BASE + ".service..",
            BASE + ".repository..", BASE + ".domain..", BASE + ".dto..", BASE + ".mapper..")
        .because("common ne contient que des types transverses, sans dépendance vers les modules");
}
