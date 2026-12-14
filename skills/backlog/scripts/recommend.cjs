// Ordre recommandé des stories du backlog — règle UNIQUE, partagée par le tableau de bord (recopiée telle quelle dans
// la page) et par /backlog (scripts/next-stories.mjs). Aucune dépendance, aucun accès au disque ni au réseau.
//
// tfRecommend(stories, stateOf) — stateOf(story) renvoie l'état réel d'une story :
//   'merged'  fusionnée dans la branche d'intégration (ou « livrée » hors factory)
//   'done'    terminée et commitée, PAS encore fusionnée
//   'started' en cours (branche ou plan, une partie peut rester)
//   'partial' faite en partie avant l'arrivée du backlog (champ features) : reste à compléter
//   'todo'    à faire · 'later' hors version · 'removed' retirée
// Une dépendance n'est satisfaite que si elle est 'merged' : une story qui part d'une branche à jour doit trouver le
// code de sa dépendance dans la branche d'intégration.
// Ordre : priorité, puis nombre de stories qu'elle débloque (chemin critique), puis plus petite estimation, puis ordre
// du backlog.
function tfRecommend(stories, stateOf) {
  stories = (stories || []).filter(function (s) { return s && s.id; });
  var byId = {}, children = {};
  stories.forEach(function (s, i) { byId[s.id] = { s: s, i: i }; });
  stories.forEach(function (s) {
    (s.dependsOn || []).forEach(function (d) { (children[d] = children[d] || []).push(s.id); });
  });
  var st = function (id) { return byId[id] ? stateOf(byId[id].s) : 'unknown'; };
  var isOpen = function (s) { var k = stateOf(s); return k === 'todo' || k === 'partial'; };
  var prio = function (p) {
    p = String(p || '');
    if (/^(haute|high|must|p0|p1|critique)/i.test(p)) return 0;
    if (/^(moyenne|medium|should|p2)/i.test(p)) return 1;
    if (/^(basse|low|could|p3)/i.test(p)) return 2;
    return 3;
  };
  var est = function (e) { var n = parseFloat(String(e == null ? '' : e).replace(',', '.')); return isFinite(n) ? n : 1e9; };
  var unlockMemo = {};
  var unlocks = function (id) {
    if (unlockMemo[id] != null) return unlockMemo[id];
    var seen = {}, stack = (children[id] || []).slice(), n = 0;
    while (stack.length) {
      var x = stack.pop();
      if (seen[x] || x === id) continue;
      seen[x] = true;
      var k = st(x);
      if (byId[x] && k !== 'merged' && k !== 'done' && k !== 'removed') n++;
      (children[x] || []).forEach(function (y) { stack.push(y); });
    }
    return (unlockMemo[id] = n);
  };
  var readiness = function (s) {
    var block = [], wait = [];
    (s.dependsOn || []).forEach(function (d) {
      var k = st(d);
      if (k === 'merged') return;
      if (k === 'done') wait.push(d); else block.push(d);
    });
    if (block.length) return { key: 'blocked', ids: block };
    if (wait.length) return { key: 'after-merge', ids: wait };
    return { key: 'ready', ids: [] };
  };
  var cmp = function (a, b) {
    return prio(a.story.priority) - prio(b.story.priority) || b.unlocks - a.unlocks
      || est(a.story.estimate) - est(b.story.estimate) || byId[a.story.id].i - byId[b.story.id].i;
  };
  var items = stories.filter(isOpen).map(function (s) {
    return { story: s, state: stateOf(s), readiness: readiness(s), unlocks: unlocks(s.id) };
  });
  var ready = items.filter(function (x) { return x.readiness.key === 'ready'; }).sort(cmp);
  // En parallèle : stories prêtes de modules différents (une session par worktree), 3 au plus, seulement à partir de 2.
  var together = [], mods = {};
  ready.forEach(function (x) {
    var m = x.story.module || '';
    if (together.length < 3 && !mods[m]) { mods[m] = true; together.push(x); }
  });
  // Ordre complet : tri topologique ; une dépendance en cours ou terminée compte comme « avant ».
  var order = [], placed = {}, pool = items.slice();
  var satisfied = function (d) {
    var k = st(d);
    return placed[d] || k === 'merged' || k === 'done' || k === 'started';
  };
  while (pool.length) {
    var cand = pool.filter(function (x) { return (x.story.dependsOn || []).every(satisfied); });
    if (!cand.length) {
      // Dépendance circulaire, introuvable, retirée ou hors version : en fin de liste, signalée.
      pool.sort(cmp).forEach(function (x) { x.stuck = true; order.push(x); });
      break;
    }
    cand.sort(cmp);
    var best = cand[0];
    order.push(best);
    placed[best.story.id] = true;
    pool.splice(pool.indexOf(best), 1);
  }
  order.forEach(function (x, i) { x.rank = i + 1; });
  return { now: ready.slice(0, 3), ready: ready, together: together.length >= 2 ? together : [], order: order };
}
if (typeof module !== 'undefined' && module.exports) module.exports = { tfRecommend: tfRecommend };
