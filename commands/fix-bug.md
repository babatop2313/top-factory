---
description: Corrige un bug selon la méthode « reproduire d'abord » (test rouge → correction → test vert → revue)
argument-hint: <description du bug, stacktrace ou numéro de ticket>
---

Bug signalé : $ARGUMENTS

0. **Architecture** : lis `.claude/factory.json` ; la correction doit respecter la référence d'architecture active.
1. **Comprendre** : localise le code concerné (Grep/Glob, stacktrace). Formule l'hypothèse de cause racine en 2 lignes,
   en précisant dans quelle couche de l'architecture elle se trouve.
1 bis. **Design — point d'arrêt** : si la correction touche le frontend, vérifie si elle change un **choix de design
   déjà fait** (skill `design`, « Contrôle qualité » : bibliothèque ou grille, design ou jetons validés — palette d'un
   thème comprise —, structure d'un écran, mode de thème). Si oui, **ne code pas ce changement** : agent `designer`
   pour une proposition à côté de l'actuel (`mockups/<écran>.proposition.html` ou proposition du design system,
   `proposal` dans `design.json`), contrôle qualité Impeccable s'il est installé, puis **⏸ ARRÊTE-TOI** : je compare
   dans `/dashboard` (onglet Design) et je choisis. Le code n'applique que la version choisie. Le reste de la
   correction (ordinaire) continue normalement.
2. **Reproduire** : délègue à l'agent `test-writer` l'écriture d'un test qui échoue et prouve le bug. Lance-le : il doit être rouge.
3. **Corriger** : délègue à `backend-dev` ou `frontend-dev` la correction minimale de la cause racine (pas un contournement).
4. **Vérifier** : le test de reproduction passe au vert, la suite complète du module aussi.
5. **Revue** : agent `reviewer` sur le diff. Points bloquants ou majeurs : renvoie-les à l'agent concerné, puis revue
   rapide.
6. **Verdict** : présente-moi le verdict (bloquant, majeur, mineur, points restants) et les résultats des tests ; pour
   le frontend, le bilan du contrôle qualité (score par dimension avant / après) et les vérifications à faire dans le
   navigateur. Aucun processus lancé pendant la correction ne doit encore tourner (règle « Processus en arrière-plan »).
   **⏸ ARRÊT : attends ma décision avant tout commit.**
7. **Clôture** (après mon accord) : fichiers ajoutés un par un, jamais de `.env`, liste des fichiers indexés montrée
   (règle « Commit sûr »), commit `fix(<module>): <description>` et résumé : cause, correction, test ajouté.
   Ne pousse pas sans mon accord.

En déléguant à un agent, indique-lui le chemin de `<kit>` (annoncé au début de la session) et celui de la référence
d'architecture active.

À chaque arrêt « ⏸ », termine ton message par une ligne qui commence par « ⏸ » et dit ce que tu attends de moi.
