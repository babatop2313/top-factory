# Squelette — architecture en couches + DDD pragmatique (couche puis module)

Exécuté par `/init-architecture <module>`. Ne crée aucune classe métier.
Si le projet est déjà initialisé (un `ArchitectureTest` `couche-ddd` existe), n'exécute que l'étape 4 pour le nouveau module.

1. Crée un `@Bean Clock` (`Clock.systemDefaultZone()`) dans la configuration globale `<basePackage>/config/` s'il n'existe pas.
2. Crée `<basePackage>/common/BusinessException.java` s'il n'existe pas : classe abstraite qui étend `RuntimeException`,
   avec un champ `code` (String) métier, passé au constructeur avec le message.
3. Crée `<basePackage>/controller/GlobalExceptionHandler.java` s'il n'existe pas : `@RestControllerAdvice` qui traduit
   `BusinessException` en `ProblemDetail` (422 par défaut, propriété `code`) — sans encore d'exception concrète.
   S'il existe déjà un gestionnaire d'erreurs défini par les conventions du projet (option `errors`), respecte-le.
4. Crée l'arborescence du module, avec un `package-info.java` par package
   (une ligne de Javadoc qui dit ce que le package contient pour ce module) :
   ```
   <basePackage>/controller/<module>
   <basePackage>/dto/<module>
   <basePackage>/mapper/<module>
   <basePackage>/service/<module>
   <basePackage>/domain/<module>
   <basePackage>/repository/<module>
   ```
5. Ne crée **pas** `<Module>Api` : la façade n'est créée que lorsqu'un autre module doit appeler celui-ci
   (voir « Communication entre modules » dans la référence). Ne crée les packages d'intégration
   (`cache/<module>`, `publisher/<module>`…) qu'au moment où une feature en a besoin.
