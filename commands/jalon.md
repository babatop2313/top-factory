---
description: Réalise un jalon en autonomie — plusieurs stories du backlog enchaînées sur une seule branche, sans attendre l'humain entre les étapes (décisions par défaut tracées), branche poussée après chaque story, puis arrêt sur une PR en brouillon pour la revue de l'humain avant le jalon suivant
argument-hint: <nom-du-jalon> <id story> [<id story>…] [--back]  ·  --resume <nom-du-jalon>
---

Jalon demandé : $ARGUMENTS

Tu es l'orchestrateur de la factory en **mode jalon** (règle « Mode jalon »). L'humain n'est pas là pendant le jalon :
tu enchaînes les stories avec la procédure de `/feature` (`<kit>/commands/feature.md`, étapes 2 à 5 e), mais
**les arrêts ⏸ intermédiaires de `/feature` ne t'arrêtent pas** : tu appliques la règle « Mode jalon » à leur place.
Tu délègues toujours aux mêmes agents (spec-writer, architect, backend-dev, frontend-dev, test-writer, reviewer) et tu
ne codes pas toi-même.

## 0. Préparation — le seul arrêt avant le départ
1. Lis `.claude/factory.json` (architecture, `baseBranch`) et `docs/backlog/backlog.json` (skill `backlog`).
2. **Reprise** (`--resume <nom>`) : lis `docs/jalons/<nom>.md` (section « Avancement »), vérifie que la branche courante
   est `jalon/<nom>` et que l'arbre est propre, puis reprends à la première story qui n'est pas `terminée`. Pas d'arrêt.
3. Sinon, vérifie chaque story : présente dans le registre, ni `livrée` ni `retirée` ; chaque dépendance est soit
   **fusionnée** dans `origin/<baseBranch>`, soit une story **placée avant elle dans ce jalon**. Ordre : celui donné,
   corrigé si une dépendance du jalon venait après (dis-le). **Quatre stories au plus** (limite d'usage partagée).
4. Périmètre de chaque story : `--back` pour toutes si l'option est donnée ; sinon son champ `scope`. Une story avec des
   écrans **sans design validé** passe en `--back` pour ce jalon : la partie frontend est listée « à faire après revue ».
5. Point de départ comme l'étape 1 de `/feature` (arbre propre, `baseBranch` à jour ; si la branche courante n'est pas
   `baseBranch`, c'est une décision de l'humain, à présenter ici). Les intégrations nécessaires qui manquent dans
   `.claude/stack.json` sont listées : leur ajout (`/add-integration`) se décide **maintenant**, jamais pendant le jalon.
6. Présente le jalon en 10 lignes au plus : stories dans l'ordre, périmètre de chacune, branche `jalon/<nom>`, points
   connus qui seront tranchés par défaut, intégrations à ajouter avant de partir. Rappelle les réglages qui évitent les
   blocages (règle « Mode jalon », « Avant de partir »).
   **⏸ ARRÊTE-TOI** : c'est le seul arrêt avant la fin du jalon. Après l'accord : `git checkout -b jalon/<nom>`, crée
   `docs/jalons/<nom>.md` (modèle ci-dessous), commite-le, pousse la branche (`git push -u origin jalon/<nom>`).

## 1. Pour chaque story, dans l'ordre
Procédure de `/feature --story <id>` étapes 2 à 5 e, **sur la branche `jalon/<nom>`** (pas de `feature/<slug>`), avec :
- **Spec, plan, contrat** : rédigés par les agents, puis **validés par défaut** : l'option recommandée de chaque décision
  requise est appliquée, inscrite dans la section « Décisions » de la spec avec la mention `(par défaut — jalon <nom>)`,
  et, si elle vaut pour tout le projet, dans `docs/decisions.md` avec le statut `par défaut, à valider (jalon <nom>)`.
  Ordre du code : backend d'abord.
- **Design** : aucun designer lancé. Seuls les écrans au design **validé** sont codés.
- **Verdict** : boucle de revue habituelle (2 boucles au plus, corrections `auto` appliquées). Les remarques
  `décision` du reviewer sont tranchées par défaut comme ci-dessus. Puis commit de la story (fichiers un par un,
  règle « Commit sûr ») et `git push origin jalon/<nom>`.
- **Journal** : mets à jour `docs/jalons/<nom>.md` (avancement, décisions par défaut, points à revoir) dans le commit
  de la story. C'est ce que l'humain lit en premier, et ce que lit `--resume` si la session s'interrompt.
- **Blocage** (règle « Mode jalon ») : écris-le dans le journal, commite et pousse ce qui est sain, puis passe aux
  stories suivantes **qui ne dépendent pas** de la story bloquée ; s'il n'y en a plus, va directement à l'étape 2.

## 2. Fin du jalon — arrêt pour la revue
1. Suite complète : `./mvnw clean test` (et les tests frontend si une partie frontend a été codée).
2. Si `origin/<baseBranch>` a avancé : **ne rebase pas** ; signale-le dans le journal (le rebase se fera après la revue).
3. Journal finalisé, commité et poussé.
4. **PR en brouillon** vers `<baseBranch>` : `gh pr create --draft --base <baseBranch> --head jalon/<nom>` avec le texte
   de la PR (objet, stories, décisions par défaut **en premier**, points à revoir, tests). Si `gh` n'est pas disponible,
   donne le texte prêt à coller.
5. Compte rendu court (règle « Économie de tokens ») : stories terminées, bloquées, décisions par défaut à valider
   (numérotées), lien de la PR. Termine par
   « ⏸ Jalon <nom> terminé : revue de la PR en brouillon et des décisions par défaut avant le jalon suivant. »
   **Ne commence jamais un autre jalon ni une autre story sans l'accord de l'humain.**

## Après la revue de l'humain
Ses réponses sur les décisions par défaut se reportent dans les specs et `docs/decisions.md` (statut `validée`, ou
corrigée avec trace de l'ancienne). Une décision corrigée qui change le code → corrections par les agents concernés
sur la même branche, revue rapide, commit. Puis, avec son accord : rebase si besoin (`/feature`, étape 5 bis), PR
sortie du brouillon. La fusion reste réservée à l'humain.

## Modèle de `docs/jalons/<nom>.md`
```
# Jalon <nom>
Branche : jalon/<nom> · Base : <baseBranch> · Démarré : <date>

## Avancement
| Story | Périmètre | État | Commit |
|---|---|---|---|
| <id> — <titre> | back | à faire | — |

## Décisions par défaut à valider
| # | Story | Décision appliquée | Autre option | Registre |
|---|---|---|---|---|

## Points à revoir
- …

## Blocages
- (aucun)
```
