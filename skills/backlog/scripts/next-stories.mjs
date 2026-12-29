#!/usr/bin/env node
// Stories à prendre maintenant, stories parallélisables et ordre recommandé du backlog d'un projet.
//   node <kit>/skills/backlog/scripts/next-stories.mjs [dossier du projet]
// Lit docs/backlog/backlog.json, .claude/factory.json (baseBranch), les plans locaux (docs/specs/<slug>-plan.md,
// section « Avancement »), les branches feature/* et les plans présents dans origin/<baseBranch> (= fusionnés, selon le
// dernier fetch). N'écrit rien, ne contacte aucun serveur. Node seul, aucune dépendance npm.
// La règle d'ordre est dans recommend.cjs, partagée avec le tableau de bord.
import { readFileSync, readdirSync, existsSync } from 'node:fs';
import { join } from 'node:path';
import { execFileSync } from 'node:child_process';
import { createRequire } from 'node:module';

const require = createRequire(import.meta.url);
const { tfRecommend } = require('./recommend.cjs');

const root = process.argv[2] || process.cwd();
const readJson = f => { try { return JSON.parse(readFileSync(f, 'utf8')); } catch { return null; } };
const backlog = readJson(join(root, 'docs/backlog/backlog.json'));
if (!backlog || !Array.isArray(backlog.stories)) {
  console.log('Pas de backlog lisible (docs/backlog/backlog.json) : importe-le avec /backlog <fichier>.');
  process.exit(0);
}
const factory = readJson(join(root, '.claude/factory.json')) || {};
let base = String(factory.baseBranch || 'develop');
if (!/^[A-Za-z0-9._/-]+$/.test(base)) base = 'develop';

const git = args => {
  try { return execFileSync('git', ['-C', root, ...args], { encoding: 'utf8', stdio: ['ignore', 'pipe', 'ignore'] }); }
  catch { return null; }
};
// Plans fusionnés : présents dans origin/<base> (sinon <base> local).
let ref = null, merged = null;
for (const r of ['origin/' + base, base]) { if (git(['rev-parse', '--verify', '-q', r + '^{commit}']) !== null) { ref = r; break; } }
if (ref) {
  const out = git(['ls-tree', '--name-only', ref, 'docs/specs/']) || '';
  merged = out.split(/\r?\n/).map(l => (l.match(/^docs\/specs\/(.+)-plan\.md$/) || [])[1]).filter(Boolean);
}
// Plans locaux : avancement de chaque partie.
const plans = {};
const specDir = join(root, 'docs/specs');
if (existsSync(specDir)) {
  for (const f of readdirSync(specDir)) {
    const m = f.match(/^(.+)-plan\.md$/i);
    if (!m) continue;
    const txt = readFileSync(join(specDir, f), 'utf8');
    const sec = (txt.split(/^##\s+Avancement\s*$/m)[1] || '').split(/^##\s/m)[0];
    // Une partie peut tenir sur plusieurs lignes (« Backend 02a », « Frontend `auth-login` », « Backend, version … ») :
    // toutes doivent être finies.
    const parts = [...sec.matchAll(/^\|\s*(Backend|Frontend)\b[^|]*\|\s*([^|]*)\|/gim)].map(x => x[2].trim().toLowerCase());
    // Partie finie : « terminé — <date> » (vocabulaire de /feature), mais aussi « livré », « fusionné », ou partie
    // sans objet (« hors périmètre », « non prévu », « — ») ; accents et majuscules ignorés.
    const finished = v => /^(termin|livr|fusionn|hors perim|non prevu|sans objet|n\/a|[-—–]+$)/
      .test(v.normalize('NFD').replace(/[\u0300-\u036f]/g, ''));
    plans[m[1].toLowerCase()] = parts.length ? parts.every(finished) : false;
  }
}
const branches = (git(['for-each-ref', '--format=%(refname:short)', 'refs/heads/feature', 'refs/remotes/origin/feature']) || '')
  .split(/\r?\n/).filter(Boolean).map(b => b.replace(/^origin\//, '').replace(/^feature\//, '').toLowerCase());

const matches = (s, slug) => {
  slug = String(slug || '').toLowerCase();
  if (!slug) return false;
  const sid = String(s.id).toLowerCase().replace(/[^a-z0-9]+/g, '-');
  return (s.slug && slug === String(s.slug).toLowerCase()) || slug === sid || slug.startsWith(sid + '-')
    || slug.startsWith(sid + '-front') || slug.startsWith(sid + '-back');
};
const isLater = s => /^(hors version|won)/i.test(s.priority || '');
const stateOf = s => {
  const status = String(s.status || '').toLowerCase();
  if (/^retir/.test(status)) return 'removed';
  const isMerged = /^livr/.test(status) || (merged ? merged.some(sl => matches(s, sl)) : false);
  const planKey = Object.keys(plans).find(k => matches(s, k));
  if (planKey !== undefined) {
    if (!plans[planKey]) return 'started';
    return isMerged || !merged ? 'merged' : 'done';
  }
  if (isMerged) return 'merged';
  if (branches.some(b => matches(s, b))) return 'started';
  if ((s.features || []).length) return 'partial';
  if (isLater(s)) return 'later';
  return 'todo';
};

const stories = backlog.stories.filter(s => s && s.id);
const r = tfRecommend(stories, stateOf);
const line = x => `${x.story.id} — ${x.story.title || '(sans titre)'} · ${x.story.module || 'sans module'}`
  + `${x.story.priority ? ' · ' + x.story.priority : ''}${x.unlocks ? ' · débloque ' + x.unlocks : ''}`;
const why = x => x.readiness.key === 'blocked' ? `bloquée par ${x.readiness.ids.join(', ')}`
  : x.readiness.key === 'after-merge' ? `prête dès la fusion de ${x.readiness.ids.join(', ')}` : 'prête';

console.log(`Référence des fusions : ${ref ? ref + ' (selon le dernier fetch)' : 'aucune branche ' + base + ' trouvée — fusions inconnues'}`);
console.log('\nÀ prendre maintenant :');
if (r.now.length) r.now.forEach(x => console.log(`  ${line(x)}\n    /feature --story ${x.story.id}`));
else console.log('  aucune story prête (voir l\'ordre ci-dessous)');
if (r.together.length) {
  console.log('\nEn parallèle (une session par worktree, modules différents) :');
  r.together.forEach(x => console.log(`  /feature --story ${x.story.id} --worktree   (${x.story.module || 'sans module'})`));
}
const started = stories.filter(s => ['started', 'done'].includes(stateOf(s)));
if (started.length) {
  console.log('\nEn cours ou à fusionner :');
  started.forEach(s => console.log(`  ${s.id} — ${s.title || ''} · ${stateOf(s) === 'done' ? 'terminée, PR à fusionner' : 'en cours'}`));
}
console.log(`\nOrdre recommandé (${r.order.length} à faire) :`);
r.order.forEach(x => console.log(`  ${String(x.rank).padStart(2)}. ${line(x)} — ${x.stuck ? 'dépendance circulaire, introuvable ou hors version' : why(x)}`));
