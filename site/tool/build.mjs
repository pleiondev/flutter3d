// Builds the static site: content/*.md -> dist/*.html.
//
// No framework and no client-side router. Every page is a file, which is what
// makes the whole thing serveable by nginx with `try_files` and nothing else,
// and what makes a broken page a broken page rather than a blank screen.
import { readFileSync, writeFileSync, mkdirSync, cpSync, existsSync, rmSync, readdirSync } from 'node:fs';
import { dirname, join, relative } from 'node:path';
import { fileURLToPath } from 'node:url';
import { createHash } from 'node:crypto';

import MarkdownIt from 'markdown-it';
import anchor from 'markdown-it-anchor';
import attrs from 'markdown-it-attrs';
import hljs from 'highlight.js';

import {
  buildShowcasePages,
  changelogLeads,
  changelogMarkdown,
  indexMarkdown,
  readBundle,
} from './showcase.mjs';

const here = dirname(fileURLToPath(import.meta.url));
const root = join(here, '..');
const contentDir = join(root, 'content');
const distDir = join(root, 'dist');

// Counted, not written down. The topbar chip said "23 packages" while the page
// it links to said twenty-four, on the same screen — because it was the one
// number on this site with no scan behind it, and it would have drifted again
// the next time a package was added. Reading the directory costs one `readdir`
// at build time and cannot be wrong.
const packageCount = readdirSync(join(root, '../packages'), {
  withFileTypes: true,
}).filter((entry) => entry.isDirectory()).length;

// `/assets/site.js?v=<hash>` rather than a bare path: this file changed six
// times in one sitting while chasing a scroll-position bug, and every browser
// that had already loaded the bare path kept answering from cache — so a
// rebuilt, genuinely fixed script could sit on disk while every open tab went
// on running the one from before the fix. The hash is of the file's own
// bytes, not a build timestamp, so a rebuild that changes nothing else does
// not bust a cache that had nothing wrong with it.
function assetVersion(relativePath) {
  const bytes = readFileSync(join(root, 'assets', relativePath));
  return createHash('sha1').update(bytes).digest('hex').slice(0, 10);
}
const siteJsVersion = assetVersion('site.js');
const siteCssVersion = assetVersion('site.css');

// Pictures come from the golden sets, not from a screenshots folder. A golden
// is re-recorded with the feature it pins, so a picture drawn from one is
// exactly what the code beside it renders today, and never a stale capture.
// Impeller's set is the picture of record; the other two are for the testing
// page, where the three backends' agreement is the point.
const goldenSets = {
  impeller: join(root, '../packages/flutter3d/test/goldens'),
  cpu: join(root, '../packages/flutter3d_cpu/test/goldens'),
  webgl: join(root, '../packages/flutter3d_webgl/test/goldens'),
};

// `{{golden shadow-teapot | The teapot's shadow}}` becomes a figure of the
// Impeller reference; `{{golden3 shadow-teapot | ...}}` shows all three sets
// side by side. A name no set has stops the build: a picture that is not
// there is worse than no picture, and this is where it would go unnoticed.
function goldenFigures(body, file) {
  return body.replace(
    /\{\{(golden3?)\s+([\w-]+)\s*(?:\|\s*([^}]*?))?\s*\}\}/g,
    (match, kind, name, caption) => {
      for (const [set, dir] of Object.entries(goldenSets)) {
        if (kind === 'golden' && set !== 'impeller') continue;
        if (!existsSync(join(dir, `${name}.png`))) {
          throw new Error(`${file}: no golden "${name}" in the ${set} set`);
        }
      }
      // The caption lands in a raw HTML block, which markdown-it passes through
      // untouched, so a caption marks code with <code> rather than backticks;
      // the alt text is the same words with the tags taken off.
      const alt = (caption || name).replace(/<[^>]+>/g, '').replace(/"/g, '&quot;');
      const image = (set) =>
        `<img src="/goldens/${set}/${name}.png" alt="${alt}" width="480" height="360" loading="lazy">`;
      const pictures = kind === 'golden'
        ? image('impeller')
        : ['impeller', 'cpu', 'webgl']
            .map((set) => `<span class="golden-set"><span class="golden-set-name">${set}</span>${image(set)}</span>`)
            .join('');
      const legend = caption
        ? `<figcaption>${caption} <span class="golden-name">${name}</span></figcaption>`
        : `<figcaption><span class="golden-name">${name}</span></figcaption>`;
      return `<figure class="golden ${kind}">${pictures}${legend}</figure>`;
    },
  );
}

// Stated once. The footer, the topbar and the architecture link all point at the
// same place, and three copies of a URL is three chances to update two of them.
const GITHUB = 'https://github.com/pleiondev/flutter3d';
const LINKEDIN = 'https://www.linkedin.com/in/dmitrii-zolotov';
const EMAIL = 'dmitrii.zolotov@gmail.com';

// Where the built site answers. Pages address each other by absolute path and
// never need it, but `llms.txt` is read by something that has no idea which
// host it came from, so every link in it has to carry the origin.
const SITE = 'https://flutter3d.pleion.dev';

// The raw file, not the page around it. A `github.com/.../blob/main/README.md`
// link answers with a screenful of application HTML and the file somewhere
// inside it; `raw.githubusercontent.com` answers with the Markdown, which is
// the whole point of naming these files to a reader that only reads text.
const RAW = `${GITHUB.replace('github.com', 'raw.githubusercontent.com')}/main`;

// width/height set on the <svg> itself, not just in CSS: a stale cached
// stylesheet must not leave these at the browser's ~150px replaced-element
// default while a redeploy propagates.
const ICONS = {
  mail: '<svg width="16" height="16" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="1.8" stroke-linecap="round" stroke-linejoin="round" aria-hidden="true"><path d="M22 6a2 2 0 0 0-2-2H4a2 2 0 0 0-2 2v12a2 2 0 0 0 2 2h16a2 2 0 0 0 2-2Z"/><path d="m22 6-10 7L2 6"/></svg>',
  feedback: '<svg width="16" height="16" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="1.8" stroke-linecap="round" stroke-linejoin="round" aria-hidden="true"><path d="M21 15a2 2 0 0 1-2 2H7l-4 4V5a2 2 0 0 1 2-2h14a2 2 0 0 1 2 2z"/></svg>',
  linkedin: '<svg width="16" height="16" viewBox="0 0 24 24" fill="currentColor" aria-hidden="true"><path d="M20.447 20.452h-3.554v-5.569c0-1.328-.027-3.037-1.852-3.037-1.853 0-2.136 1.445-2.136 2.939v5.667H9.351V9h3.414v1.561h.046c.477-.9 1.637-1.85 3.37-1.85 3.601 0 4.267 2.37 4.267 5.455v6.286zM5.337 7.433c-1.144 0-2.063-.926-2.063-2.065 0-1.138.92-2.063 2.063-2.063 1.14 0 2.064.925 2.064 2.063 0 1.139-.925 2.065-2.064 2.065zm1.782 13.019H3.555V9h3.564v11.452zM22.225 0H1.771C.792 0 0 .774 0 1.729v20.542C0 23.227.792 24 1.771 24h20.451C23.2 24 24 23.227 24 22.271V1.729C24 .774 23.2 0 22.222 0h.003z"/></svg>',
  github: '<svg width="16" height="16" viewBox="0 0 24 24" fill="currentColor" aria-hidden="true"><path d="M12 .297c-6.63 0-12 5.373-12 12 0 5.303 3.438 9.8 8.205 11.385.6.113.82-.258.82-.577 0-.285-.01-1.04-.015-2.04-3.338.724-4.042-1.61-4.042-1.61C4.422 18.07 3.633 17.7 3.633 17.7c-1.087-.744.084-.729.084-.729 1.205.084 1.838 1.236 1.838 1.236 1.07 1.835 2.809 1.305 3.495.998.108-.776.417-1.305.76-1.605-2.665-.3-5.466-1.332-5.466-5.93 0-1.31.465-2.38 1.235-3.22-.135-.303-.54-1.523.105-3.176 0 0 1.005-.322 3.3 1.23.96-.267 1.98-.399 3-.405 1.02.006 2.04.138 3 .405 2.28-1.552 3.285-1.23 3.285-1.23.645 1.653.24 2.873.12 3.176.765.84 1.23 1.91 1.23 3.22 0 4.61-2.805 5.625-5.475 5.92.42.36.81 1.096.81 2.22 0 1.606-.015 2.896-.015 3.286 0 .315.21.69.825.57C20.565 22.092 24 17.592 24 12.297c0-6.627-5.373-12-12-12"/></svg>',
};

// One row, in the topbar only: it already carries the GitHub link, and a
// second copy in the footer just repeated it further down the page.
function iconLinks() {
  const items = [
    { key: 'mail', href: `mailto:${EMAIL}?subject=${encodeURIComponent('Question about flutter3d')}`, label: 'Email a question' },
    { key: 'feedback', href: `mailto:${EMAIL}?subject=${encodeURIComponent('Feedback on flutter3d')}`, label: 'Send feedback' },
    { key: 'linkedin', href: LINKEDIN, label: 'LinkedIn' },
    { key: 'github', href: GITHUB, label: 'GitHub' },
  ];
  return `<div class="icon-links">${items.map((item) =>
    `<a class="icon-link" href="${item.href}" rel="noopener" aria-label="${item.label}" title="${item.label}">${ICONS[item.key]}</a>`
  ).join('')}</div>`;
}

// ---------------------------------------------------------------------------
// The site's shape. One list, in reading order: the sidebar, the prev/next
// links and the build order all come from it, so they cannot disagree.
// ---------------------------------------------------------------------------
const NAV = [
  {
    section: 'Start here',
    slug: 'start',
    pages: [
      { file: 'index.md', url: '/', title: 'flutter3d' },
      { file: 'gallery.md', url: '/gallery/', title: 'Gallery', kind: 'demo' },
      { file: 'quickstart.md', url: '/quickstart/', title: 'Quickstart' },
      { file: 'first-project.md', url: '/first-project/', title: 'Your first project', kind: 'guide' },
      { file: 'playground.md', url: '/playground/', title: 'Playground', kind: 'demo' },
      { file: 'download.md', url: '/download/', title: 'Download the editors' },
    ],
  },
  {
    section: 'Core',
    slug: 'core',
    badge: 'engine',
    pages: [
      { file: 'core/index.md', url: '/core/', title: 'What core is' },
      { file: 'core/architecture.md', url: '/core/architecture/', title: 'Architecture' },
      { file: 'core/backends.md', url: '/core/backends/', title: 'Writing a HAL backend', kind: 'guide' },
      { file: 'core/rendering.md', url: '/core/rendering/', title: 'The frame' },
      { file: 'core/scene.md', url: '/core/scene/', title: 'Scene graph' },
      { file: 'core/geometry.md', url: '/core/geometry/', title: 'Geometry & materials' },
      { file: 'core/own-material.md', url: '/core/own-material/', title: 'Your own material', kind: 'guide' },
      { file: 'core/assets.md', url: '/core/assets/', title: 'Assets & animation' },
      { file: 'core/simulation.md', url: '/core/simulation/', title: 'Simulation layer' },
      { file: 'core/physics.md', url: '/core/physics/', title: 'Collision & physics' },
      { file: 'core/liquids.md', url: '/core/liquids/', title: 'Liquids' },
      { file: 'core/extras.md', url: '/core/extras/', title: 'Particles & audio' },
      { file: 'core/tutorial.md', url: '/core/tutorial/', title: 'Tutorial: first scene', kind: 'tutorial' },
      { file: 'core/session.md', url: '/core/session/', title: 'Assembling an application', kind: 'guide' },
      { file: 'core/editor.md', url: '/core/editor/', title: 'The level editor', kind: 'guide' },
    ],
  },
  {
    section: 'Modeler',
    slug: 'modeler',
    badge: 'tool',
    pages: [
      { file: 'modeler/index.md', url: '/modeler/', title: 'What the modeller is' },
      { file: 'modeler/tutorial.md', url: '/modeler/tutorial/', title: 'Tutorial: six ways in', kind: 'tutorial' },
      { file: 'modeler/demo.md', url: '/modeler/demo/', title: 'Trying it', kind: 'demo' },
    ],
  },
  {
    section: 'Shooter',
    slug: 'shooter',
    badge: 'genre',
    pages: [
      { file: 'shooter/index.md', url: '/shooter/', title: 'What a shooter adds' },
      { file: 'shooter/tutorial.md', url: '/shooter/tutorial/', title: 'Tutorial: build an FPS', kind: 'tutorial' },
      { file: 'shooter/demo.md', url: '/shooter/demo/', title: 'Playable demo', kind: 'demo' },
    ],
  },
  {
    section: 'Platformer',
    slug: 'platformer',
    badge: 'genre',
    pages: [
      { file: 'platformer/index.md', url: '/platformer/', title: 'What a platformer adds' },
      { file: 'platformer/tutorial.md', url: '/platformer/tutorial/', title: 'Tutorial: build a platformer', kind: 'tutorial' },
      { file: 'platformer/demo.md', url: '/platformer/demo/', title: 'Playable demo', kind: 'demo' },
    ],
  },
  {
    section: 'Racing',
    slug: 'racing',
    badge: 'genre',
    pages: [
      { file: 'racing/index.md', url: '/racing/', title: 'What a racing game adds' },
      { file: 'racing/tutorial.md', url: '/racing/tutorial/', title: 'Tutorial: build a racer', kind: 'tutorial' },
      { file: 'racing/demo.md', url: '/racing/demo/', title: 'Playable demo', kind: 'demo' },
    ],
  },
  {
    // One page, where the three genres above have three. The strategy game
    // has a demo and a package and no tutorial yet, and its demo was built by
    // `demos.sh` and linked from nowhere.
    section: 'Strategy',
    slug: 'strategy',
    badge: 'genre',
    pages: [
      { file: 'strategy/demo.md', url: '/strategy/demo/', title: 'Playable demo', kind: 'demo' },
    ],
  },
  {
    // A Flame game over a 3D yard: the one demo that uses every bridge in
    // flame_flutter3d at once. No genre package of its own, so one page.
    section: 'Arcade',
    slug: 'arcade',
    badge: 'genre',
    pages: [
      { file: 'arcade/demo.md', url: '/arcade/demo/', title: 'Playable demo', kind: 'demo' },
    ],
  },
  {
    // The second Flame game: the other way round from Meteor Yard, with
    // Flame's own hitboxes deciding every hit and only the transform bridge
    // carrying anything into the scene. Levels, tasks and sound, one page.
    section: 'River Sortie',
    slug: 'river',
    badge: 'genre',
    pages: [
      { file: 'river/demo.md', url: '/river/demo/', title: 'Playable demo', kind: 'demo' },
    ],
  },
  {
    // A dive on the physics core, kept for its light: murk in fog volumes,
    // soft coral lit through, caustics that read their last frame.
    section: 'Wreck Reef',
    slug: 'reef',
    badge: 'demo',
    pages: [
      { file: 'reef/demo.md', url: '/reef/demo/', title: 'Playable demo', kind: 'demo' },
    ],
  },
  {
    // A valley on the physics core, kept for its show: shockwave eruptions,
    // lava ribbons and stone wheels heard through the contact sounds.
    section: 'Cobble Hollow',
    slug: 'hollow',
    badge: 'demo',
    pages: [
      { file: 'hollow/demo.md', url: '/hollow/demo/', title: 'Playable demo', kind: 'demo' },
    ],
  },
  {
    // Teaching: labs that can be checked, the LTI bridge, and a chemistry
    // bench to start from. Not a genre, so it does not count as one.
    section: 'Education',
    slug: 'education',
    badge: 'labs',
    pages: [
      { file: 'education/index.md', url: '/education/', title: 'What there is for teaching' },
      { file: 'education/chemlab.md', url: '/education/chemlab/', title: 'Chemistry bench', kind: 'demo' },
    ],
  },
  {
    section: 'Showcase',
    slug: 'showcase',
    badge: 'engine',
    pages: [
      { file: 'showcase/index.md', url: '/showcase/learn/', title: 'Guides by capability', kind: 'guide' },
      { file: 'changelog.md', url: '/changelog/', title: 'What changed, by release' },
    ],
  },
  {
    section: 'Reference',
    slug: 'reference',
    pages: [
      { file: 'reference/glossary.md', url: '/reference/glossary/', title: 'Glossary' },
      { file: 'reference/tuning.md', url: '/reference/tuning/', title: 'The knobs' },
      { file: 'reference/pitfalls.md', url: '/reference/pitfalls/', title: 'Pitfalls' },
      { file: 'reference/what-1.0-is.md', url: '/reference/what-1.0-is/', title: 'What 1.0 is, and why migrate' },
      { file: 'reference/migrating-to-1.0.md', url: '/reference/migrating-to-1.0/', title: 'Migrating from 0.8' },
      { file: 'reference/testing.md', url: '/reference/testing/', title: 'Testing' },
      { file: 'reference/testing-a-game.md', url: '/reference/testing-a-game/', title: 'Testing a game' },
      { file: 'reference/packages.md', url: '/reference/packages/', title: 'Package index' },
      { file: 'reference/plugins.md', url: '/reference/plugins/', title: 'Plugin catalogue' },
      { file: 'reference/asset-pipeline.md', url: '/reference/asset-pipeline/', title: 'The asset pipeline' },
      { file: 'reference/bringing-assets-in.md', url: '/reference/bringing-assets-in/', title: 'Bringing assets in' },
      { file: 'reference/material-language.md', url: '/reference/material-language/', title: 'The material language' },
      { file: 'reference/comparison.md', url: '/reference/comparison/', title: 'vs. Flutter Scene' },
    ],
  },
  {
    section: 'Legal',
    slug: 'legal',
    pages: [
      { file: 'legal/eula.md', url: '/legal/eula/', title: 'Licence agreement', outside: true },
      { file: 'legal/privacy.md', url: '/legal/privacy/', title: 'Privacy policy', outside: true },
      { file: 'legal/cookies.md', url: '/legal/cookies/', title: 'Cookies & local storage', outside: true },
      { file: 'legal/terms.md', url: '/legal/terms/', title: 'Website terms', outside: true },
      { file: 'legal/content-policy.md', url: '/legal/content-policy/', title: 'Content & copyright', outside: true },
      { file: 'legal/export-compliance.md', url: '/legal/export-compliance/', title: 'Export compliance', outside: true },
    ],
  },
];

// Where a page's Markdown actually is. Almost every page lives under
// `content/`; the legal documents do not, and deliberately — they are the
// source of truth for the application as well as for the site, they live in
// `legal/` at the root of the repository beside `LICENSE`, and a copy of them
// under `content/` would be a second version of the same promise, free to
// drift from the one the application ships. Their `file` is written relative
// to the repository root rather than to `content/`, which is also what the
// footer's "Source:" line should say about them.
const sourceOf = (page) =>
  page.outside ? join(root, '..', page.file) : join(contentDir, page.file);

const flat = NAV.flatMap((group) =>
  group.pages.map((page) => ({ ...page, section: group.section, sectionSlug: group.slug })));

// ---------------------------------------------------------------------------
// Markdown
// ---------------------------------------------------------------------------
const md = new MarkdownIt({
  html: true,
  linkify: true,
  typographer: false,
  highlight(code, lang) {
    if (lang === 'mermaid') return null; // handled by the fence rule below
    if (lang && hljs.getLanguage(lang)) {
      try {
        const out = hljs.highlight(code, { language: lang, ignoreIllegals: true }).value;
        return `<pre class="code" data-lang="${lang}"><code class="hljs">${out}</code></pre>`;
      } catch {
        /* fall through */
      }
    }
    return `<pre class="code"><code class="hljs">${md.utils.escapeHtml(code)}</code></pre>`;
  },
});

md.use(attrs);

const slugs = new Set();
md.use(anchor, {
  level: [2, 3],
  slugify: (text) => {
    const base = text
      .toLowerCase()
      .replace(/[^\wЀ-ӿ]+/g, '-')
      .replace(/^-+|-+$/g, '') || 'section';
    let slug = base;
    let n = 2;
    while (slugs.has(slug)) slug = `${base}-${n++}`;
    slugs.add(slug);
    return slug;
  },
  permalink: anchor.permalink.linkInsideHeader({ symbol: '#', placement: 'after' }),
});

// Mermaid blocks become a <pre class="mermaid">, which the vendored runtime
// picks up on load. Rendering them at build time would need a headless
// browser; the diagrams here are small enough that the runtime cost is a few
// milliseconds and the toolchain stays a single `npm install`.
const defaultFence = md.renderer.rules.fence;
md.renderer.rules.fence = (tokens, idx, options, env, self) => {
  const token = tokens[idx];
  if (token.info.trim() === 'mermaid') {
    return `<div class="diagram"><pre class="mermaid">${md.utils.escapeHtml(token.content)}</pre></div>\n`;
  }
  return defaultFence(tokens, idx, options, env, self);
};

// ---------------------------------------------------------------------------
// Front matter: three lines of `key: value` between `---` fences. A YAML
// parser would be a dependency for a feature nothing here uses.
// ---------------------------------------------------------------------------
function frontMatter(source) {
  if (!source.startsWith('---')) return { data: {}, body: source };
  const end = source.indexOf('\n---', 3);
  if (end === -1) return { data: {}, body: source };
  const head = source.slice(4, end);
  const data = {};
  for (const line of head.split('\n')) {
    const at = line.indexOf(':');
    if (at === -1) continue;
    data[line.slice(0, at).trim()] = line.slice(at + 1).trim();
  }
  return { data, body: source.slice(end + 4).replace(/^\n/, '') };
}

// Attribute order is not fixed: markdown-it-attrs writes `class` and
// markdown-it-anchor writes `id`, and which lands first depends on the
// heading. Matching on `id="` in a fixed position silently dropped every
// numbered tutorial step from the contents.
function tocFrom(html) {
  const out = [];
  const re = /<h([23])\s([^>]*)>(.*?)<a class="header-anchor"/gs;
  let m;
  while ((m = re.exec(html)) !== null) {
    const id = /id="([^"]+)"/.exec(m[2]);
    if (!id) continue;
    out.push({ level: Number(m[1]), id: id[1], text: m[3].replace(/<[^>]+>/g, '').trim() });
  }
  return out;
}

// ---------------------------------------------------------------------------
// Layout
// ---------------------------------------------------------------------------
function sidebar(current) {
  return NAV.map((group) => {
    const items = group.pages.map((page) => {
      const active = page.url === current ? ' class="on"' : '';
      const kind = page.kind ? `<span class="rail-kind">${page.kind}</span>` : '';
      return `<li><a href="${page.url}"${active}>${page.title}${kind}</a></li>`;
    }).join('');
    const badge = group.badge ? `<span class="rail-badge">${group.badge}</span>` : '';
    return `<div class="rail-group" data-group="${group.slug}">
        <p class="rail-title">${group.section}${badge}</p>
        <ul>${items}</ul>
      </div>`;
  }).join('\n');
}

function layout({ page, html, toc, index, pager: pagerOverride }) {
  const prev = index > 0 ? flat[index - 1] : null;
  const next = index < flat.length - 1 ? flat[index + 1] : null;
  // Absolute asset paths: the site is served at the domain root, and a
  // relative path would have to be recomputed for the 404 page, which nginx
  // serves from wherever the miss happened.

  const tocHtml = toc.length
    ? `<nav class="toc" aria-label="On this page">
         <p class="toc-title">On this page</p>
         <ul>${toc.map((t) => `<li class="lv${t.level}"><a href="#${t.id}">${t.text}</a></li>`).join('')}</ul>
       </nav>`
    : '<div class="toc"></div>';

  const pager = pagerOverride ?? ((prev || next)
    ? `<nav class="pager">
        ${prev ? `<a class="pager-prev" href="${prev.url}"><span>Previous</span><strong>${prev.title}</strong></a>` : '<span></span>'}
        ${next ? `<a class="pager-next" href="${next.url}"><span>Next</span><strong>${next.title}</strong></a>` : '<span></span>'}
       </nav>`
    : '');

  const isHome = page.url === '/';

  return `<!doctype html>
<html lang="en" data-section="${page.sectionSlug}">
<head>
<meta charset="utf-8">
<meta name="viewport" content="width=device-width, initial-scale=1">
<title>${page.title === 'flutter3d' ? 'flutter3d — a 3D engine on Flutter GPU' : `${page.title} · flutter3d`}</title>
<meta name="description" content="${(page.description || 'A 3D engine on Flutter GPU, a game layer on top of it, and three games built from both.').replace(/"/g, '&quot;')}">
<link rel="icon" href="/assets/favicon.svg" type="image/svg+xml">
<link rel="stylesheet" href="/assets/site.css?v=${siteCssVersion}">
<!-- Google tag (gtag.js) -->
<script async src="https://www.googletagmanager.com/gtag/js?id=G-6F6VZ4H7CF"></script>
<script>
window.dataLayer = window.dataLayer || [];
function gtag(){dataLayer.push(arguments);}
gtag('js', new Date());
gtag('config', 'G-6F6VZ4H7CF');
</script>
</head>
<body class="${isHome ? 'home' : 'doc'}">
<a class="skip" href="#main">Skip to content</a>

<header class="topbar">
  <a class="brand" href="/">
    <span class="brand-mark" aria-hidden="true"></span>
    <span class="brand-name">flutter3d</span>
  </a>
  <button class="rail-toggle" aria-expanded="false" aria-controls="rail">Menu</button>
  <div class="topbar-meta">
    <a class="chip chip-link" href="/showcase/">Showcase</a>
    <a class="chip chip-link" href="/changelog/">Changelog</a>
    <a class="chip chip-link" href="/reference/packages/">${packageCount} packages</a>
    <a class="chip chip-link" href="/docs/">API reference</a>
    ${iconLinks()}
  </div>
</header>

<div class="shell">
  <aside class="rail" id="rail">
    ${sidebar(page.url)}
  </aside>

  <main id="main" class="page">
    ${html}
    ${pager}
    <footer class="foot">
      <p>flutter3d documentation.
         Source: <code>${page.file ?? 'site/content'}</code></p>
      <p class="foot-links">
        <a href="${GITHUB}" rel="noopener">GitHub</a> ·
        <a href="/docs/">API reference</a> ·
        <a href="${GITHUB}/blob/main/ARCHITECTURE.md" rel="noopener">Architecture</a>
      </p>
      <p class="foot-links">
        <a href="/legal/privacy/">Privacy</a> ·
        <a href="/legal/cookies/">Cookies</a> ·
        <a href="/legal/terms/">Terms</a> ·
        <a href="/legal/eula/">Licence agreement</a>
      </p>
      <p class="foot-legal">
        An independent implementation of a 3D engine for Flutter, not affiliated
        with or endorsed by Google or the Flutter project. Flutter is a
        trademark of Google LLC.<br>
        © 2026 Dmitrii Zolotov. Released under the
        <a href="${GITHUB}/blob/main/LICENSE" rel="noopener">MIT licence</a>.
        This site sets no cookies and runs no analytics —
        <a href="/legal/cookies/">why there is no banner</a>.
      </p>
    </footer>
  </main>

  ${tocHtml}
</div>

<script src="/assets/mermaid.min.js"></script>
<script src="/assets/site.js?v=${siteJsVersion}"></script>
</body>
</html>
`;
}

// ---------------------------------------------------------------------------
// Build
// ---------------------------------------------------------------------------
if (existsSync(distDir)) rmSync(distDir, { recursive: true });
mkdirSync(distDir, { recursive: true });

// The showcase's guides, if the bundle has been generated; see showcase.mjs.
const showcaseBundle = readBundle(root);

// Every published package's own record, beside the showcase pages. The page
// once read the Flame bridge alone, and a release that changed the physics
// core or the editor looked as if it had changed nothing but Flame. The
// umbrella package leads; the rest follow by name.
const packagesDir = join(root, '..', 'packages');
const changelogPackages = readdirSync(packagesDir)
  .filter((name) => existsSync(join(packagesDir, name, 'CHANGELOG.md')))
  .filter((name) => !/^publish_to:\s*none/m.test(readFileSync(join(packagesDir, name, 'pubspec.yaml'), 'utf8')))
  .sort((a, b) => (a === 'flutter3d' ? -1 : b === 'flutter3d' ? 1 : a.localeCompare(b)))
  .map((name) => ({
    name,
    title: name,
    leads: changelogLeads(readFileSync(join(packagesDir, name, 'CHANGELOG.md'), 'utf8')),
  }));

// The plugin catalogue, from the cache `tool/plugins.mjs` writes and the
// repository commits. Read here and never fetched: a build makes no request,
// so it is the same build with or without a network, and the page says when
// the list was last read. Everything from pub.dev is escaped, since a
// description is somebody else's text.
const pluginCachePath = join(contentDir, 'reference', 'plugins.json');
const escapeHtml = (text) =>
  String(text ?? '')
    .replace(/&/g, '&amp;')
    .replace(/</g, '&lt;')
    .replace(/>/g, '&gt;')
    .replace(/"/g, '&quot;');
const safeUrl = (url) => (/^https?:\/\//.test(String(url ?? '')) ? escapeHtml(url) : '');

function pluginTable(entries) {
  const rows = entries.map((p) => {
    const demo = safeUrl(p.demo);
    const cells = [
      `<a href="${safeUrl(p.url)}"><code>${escapeHtml(p.name)}</code></a><br><span class="plugin-classes">${(p.plugins ?? []).map(escapeHtml).join(', ')}</span>`,
      escapeHtml(p.version),
      escapeHtml(p.api) || '—',
      (p.backends ?? []).length ? (p.backends).map(escapeHtml).join(', ') : 'all',
      escapeHtml(p.touches) || '—',
      demo ? `<a href="${demo}">run</a>` : '—',
      p.conformance === true
        ? 'conformant@1.0'
        : typeof p.conformance === 'string' && p.conformance
          ? `conformant@${escapeHtml(p.conformance)}`
          : '—',
    ];
    return `<tr>${cells.map((c) => `<td>${c}</td>`).join('')}</tr>`;
  });
  return [
    '<table class="plugin-catalogue">',
    '<thead><tr><th>Package</th><th>Version</th><th>Plugin API</th><th>Backends</th><th>Touches</th><th>Run</th><th>Conformance</th></tr></thead>',
    `<tbody>${rows.join('')}</tbody>`,
    '</table>',
  ].join('\n');
}

function pluginCatalogueMarkdown() {
  if (!existsSync(pluginCachePath)) {
    throw new Error(
      `${pluginCachePath} is missing: run \`npm run plugins -- --offline\` in site/ to write it from this repository`,
    );
  }
  const cache = JSON.parse(readFileSync(pluginCachePath, 'utf8'));
  // A cache from before the envelope is version 1; a newer one is refused
  // with the reason, never half-read.
  if (cache.format !== undefined && cache.format !== 'f3d.plugin-catalogue') {
    throw new Error(`${pluginCachePath} is a "${cache.format}" document, not the plugin catalogue`);
  }
  if ((cache.version ?? 1) > 1) {
    throw new Error(
      `${pluginCachePath} is catalogue version ${cache.version}, newer than this build reads (1): update the site's tools`,
    );
  }
  const ours = cache.ours ?? [];
  const community = cache.community ?? [];
  const when = cache.fetched ? cache.fetched.slice(0, 10) : null;
  return [
    '## Ours',
    '',
    `The genres, the elements and the addons this repository publishes, ${ours.length} packages, read from the tree the site was built beside. The conformance column is blank until each runs the plugin suite in its own tests.`,
    '',
    pluginTable(ours),
    '',
    '## From the community',
    '',
    community.length
      ? `${community.length} package${community.length === 1 ? '' : 's'} under the \`flutter3d-plugin\` topic on pub.dev${when ? `, as read on ${when}` : ''}.\n\n${pluginTable(community)}`
      : `Nothing on pub.dev carries the \`flutter3d-plugin\` topic yet${when ? ` (read on ${when})` : ''}. The first one to add it is listed here at the next build.`,
    '',
  ].join('\n');
}

let built = 0;
// What each page said about itself, collected while it is being built rather
// than by reading the tree a second time afterwards. The second read is where
// the two lists drift apart.
const catalog = [];
flat.forEach((page, index) => {
  const source = readFileSync(sourceOf(page), 'utf8');
  const { data, body: written } = frontMatter(source);
  const body = written
    .replace('{{showcase-index}}', () => indexMarkdown(showcaseBundle))
    .replace('{{changelog}}', () => changelogMarkdown(showcaseBundle, changelogPackages))
    .replace('{{plugin-catalogue}}', () => pluginCatalogueMarkdown());
  catalog.push({
    url: page.url,
    title: page.title,
    section: page.section,
    description: data.description ?? '',
    body,
  });
  slugs.clear();
  const html = md.render(goldenFigures(body, page.file));
  const toc = tocFrom(html);
  const full = { ...page, description: data.description };
  const out = layout({ page: full, html, toc, index });

  const target = page.url === '/'
    ? join(distDir, 'index.html')
    : join(distDir, page.url.replace(/^\/|\/$/g, ''), 'index.html');
  mkdirSync(dirname(target), { recursive: true });
  writeFileSync(target, out);
  built += 1;
});

// The showcase's guides and source, one page each, under /showcase/. The live
// app is copied into the same directory afterwards by tool/showcase.sh.
if (showcaseBundle) {
  const written = buildShowcasePages({
    bundle: showcaseBundle,
    root,
    distDir,
    github: GITHUB,
    layout,
    render(markdown) {
      slugs.clear();
      const html = md.render(markdown);
      return { html, toc: tocFrom(html) };
    },
  });
  built += written.length;
} else {
  console.warn('showcase: no bundle in site/.generated/showcase, its pages are not built');
}

// A 404 that looks like the rest of the site rather than like nginx.
writeFileSync(
  join(distDir, '404.html'),
  layout({
    page: { url: '/404/', title: 'Not here', sectionSlug: 'start', description: 'That page does not exist.' },
    html: `<h1>Not here</h1>
<p>That URL does not match a page. The sidebar has everything there is; these are the usual starting points.</p>
<ul class="cards">
  <li><a href="/"><span class="card-kind">Home</span><h3>flutter3d</h3><p>What the engine is, and how the packages fit together.</p></a></li>
  <li><a href="/quickstart/"><span class="card-kind">15 minutes</span><h3>Quickstart</h3><p>From a fresh checkout to a lit mesh on screen.</p></a></li>
  <li><a href="/reference/packages/"><span class="card-kind">Reference</span><h3>Package index</h3><p>Every package, what it owns, and which barrel to import.</p></a></li>
</ul>`,
    toc: [],
    index: -1,
  }),
);

// ---------------------------------------------------------------------------
// llms.txt — the site's table of contents, for a reader that is not a browser.
//
// Written here rather than dropped into `content/` or `assets/`, for the same
// reason 404.html is written here: the root of `dist` is built, not copied. A
// file placed anywhere in the source tree lands in a subdirectory or not at
// all, and llmstxt.org asks for exactly one path — `/llms.txt`.
//
// Generated rather than hand-kept, because a hand-kept index of a site that
// grows is an index that is wrong by the second page. Every line below comes
// from the same NAV and the same front matter the sidebar and the meta
// descriptions come from, and every number is counted by this script on the
// way past — a figure nobody recounts is a figure that drifts, and there is no
// scan watching this file the way `tool/structure.dart` watches the prose.
// ---------------------------------------------------------------------------
const goldenCount = readdirSync(goldenSets.impeller)
  .filter((name) => name.endsWith('.png')).length;
const backendCount = Object.keys(goldenSets).length;
const genreCount = NAV.filter((group) => group.badge === 'genre').length;

// Counted numbers still have to read like the prose around them: every
// document in this repository writes "twenty-four packages" and "forty-one
// golden scenes" in words, and a paragraph that suddenly says "24" reads as
// pasted in from somewhere else. Spelling happens here, at the last moment, so
// the counting above stays counting.
const ONES = ['zero', 'one', 'two', 'three', 'four', 'five', 'six', 'seven',
  'eight', 'nine', 'ten', 'eleven', 'twelve', 'thirteen', 'fourteen',
  'fifteen', 'sixteen', 'seventeen', 'eighteen', 'nineteen'];
const TENS = ['', '', 'twenty', 'thirty', 'forty', 'fifty', 'sixty',
  'seventy', 'eighty', 'ninety'];
function spell(n) {
  if (n < 20) return ONES[n];
  if (n < 100) {
    const tens = TENS[Math.floor(n / 10)];
    return n % 10 === 0 ? tens : `${tens}-${ONES[n % 10]}`;
  }
  return `${n}`;
}

// Wrapped after the numbers are spelled, not before. A line break placed by
// hand in the source is a break measured against "twenty-four"; the day a
// package is added the word becomes "twenty-five" and every line under it is
// one character out of true. Wrapping the finished sentence costs nothing and
// cannot go stale.
function wrap(text, width = 78) {
  const lines = [];
  let line = '';
  for (const word of text.split(/\s+/).filter(Boolean)) {
    if (line && `${line} ${word}`.length > width) {
      lines.push(line);
      line = word;
    } else {
      line = line ? `${line} ${word}` : word;
    }
  }
  if (line) lines.push(line);
  return lines.join('\n');
}

// A page with no `description` in its front matter still gets a line, and the
// line is still a link rather than a link followed by the word "undefined" —
// which is what a template that always interpolates would have written, on
// every row, in a file whose whole job is to be read literally.
const catalogLine = (page) => page.description
  ? `- [${page.title}](${SITE}${page.url}): ${page.description}`
  : `- [${page.title}](${SITE}${page.url})`;

const catalogSections = NAV.map((group) => [
  `## ${group.section}`,
  '',
  ...catalog.filter((page) => page.section === group.section).map(catalogLine),
  '',
].join('\n'));

writeFileSync(
  join(distDir, 'llms.txt'),
  `# flutter3d

> A 3D engine on Flutter GPU, a game layer beside it, and ${spell(genreCount)} games of different genres built from both — which is the only honest test that the engine is one.

${wrap(`The ${spell(packageCount)} packages resolve as a single pub workspace
against one lock file. The renderer reaches the machine through one hardware
contract with ${spell(backendCount)} implementations behind it — Impeller,
WebGL2, and a software rasteriser written in plain Dart — so a frame can be
drawn and held against ${spell(goldenCount)} reference images in ordinary CI,
on a runner with no GPU in it. The game layer does not sit under the renderer
and does not depend on it; a genre is its own package, ${spell(genreCount)} of
them are here, and none of them names another. Levels, materials and animation
are documents rather than API calls, which is why the editor and the games read
the same files.`)}

${wrap(`That is the part a reader would otherwise have to infer by walking
every directory. The rest is the pages below, and the layer rules are
executable rather than described: \`dart run tool/structure.dart\` holds them
and names the file that broke one.`)}

${catalogSections.join('\n')}
## Repository

- [README](${RAW}/README.md): what each package owns, how to run the games, and what the engine refuses to do.
- [ARCHITECTURE](${RAW}/ARCHITECTURE.md): the long form — why the layers are cut where they are, and what each invariant is protecting against.
- [CONTRIBUTING](${RAW}/CONTRIBUTING.md): the conventions, including the one that a test is written by breaking the code it covers and watching it go red.
- [ROADMAP](${RAW}/ROADMAP.md): what is committed for the current quarter, what follows if it lands, and what is deliberately not being done.

## Optional

- [llms-full.txt](${SITE}/llms-full.txt): every page above, in one file, as the Markdown it was written in.
- [API reference](${SITE}/docs/): generated from the source, for names and signatures rather than for reasons.
- [Source](${GITHUB}): the repository itself, including the tests, the golden images and the scans.
`,
);

// llms-full.txt — the same pages, whole. The site is small enough that the
// concatenation is a few hundred kilobytes, which is cheaper for a reader to
// fetch once than a page at a time, and the Markdown source is what it wants
// anyway: the HTML around it is navigation it cannot use.
writeFileSync(
  join(distDir, 'llms-full.txt'),
  `# flutter3d — the documentation, as one file

${wrap(`Every page of ${SITE}, in the order the sidebar lists them, each one
preceded by the URL it is served at. This is the Markdown the pages are written
in rather than the rendered HTML, because the navigation, the highlighting and
the theme around a page are not what a reader of this file came for.`)}
${catalog.map((page) => `
---

<!-- ${SITE}${page.url} -->

${page.body.trim()}
`).join('')}`,
);

// Assets, then the mermaid runtime out of node_modules so the page loads
// nothing from a CDN.
cpSync(join(root, 'assets'), join(distDir, 'assets'), { recursive: true });
// The golden reference images, one directory per backend, so a page can show
// what a scene renders as — and, on the testing page, how the three agree.
// `.actual.png` is skipped: a failed local comparison leaves one beside the
// reference, gitignored, and it was being published — so a scene somebody was
// midway through re-recording went to the public site as a second picture
// nothing links to.
for (const [name, dir] of Object.entries(goldenSets)) {
  cpSync(dir, join(distDir, 'goldens', name), {
    recursive: true,
    filter: (from) => !from.endsWith('.actual.png'),
  });
}
cpSync(
  join(root, 'node_modules/mermaid/dist/mermaid.min.js'),
  join(distDir, 'assets/mermaid.min.js'),
);

// Every picture a page points at is in `dist` — `rel-08`.
//
// The `{{golden}}` check above covers the one syntax that names a picture by
// id; an ordinary `![alt](/assets/…)` was checked by nothing, and the
// tutorial on the other site shipped a page with four broken images for
// exactly that reason. Walking the built HTML is the only place that can see
// both halves at once: what a page asks for, and what the copy step put
// there.
function builtPages(dir) {
  const out = [];
  for (const entry of readdirSync(dir, { withFileTypes: true })) {
    const path = join(dir, entry.name);
    if (entry.isDirectory()) out.push(...builtPages(path));
    else if (entry.name.endsWith('.html')) out.push(path);
  }
  return out;
}

const missingAssets = [];
let checkedAssets = 0;
for (const page of builtPages(distDir)) {
  const html = readFileSync(page, 'utf8');
  for (const [, url] of html.matchAll(/(?:src|href)="(\/(?:assets|goldens|demo|showcase\/learn\/img)\/[^"#]+)"/g)) {
    if (url.endsWith('/')) continue;
    checkedAssets += 1;
    // Strip a cache-busting `?v=...` before checking: the query string is not
    // part of the path on disk, and `site.js?v=<hash>` failing this check
    // would be this scan complaining about the very versioning that keeps a
    // browser from running a stale copy of it.
    const path = url.split('?')[0];
    if (!existsSync(join(distDir, path.slice(1)))) {
      missingAssets.push(`${relative(distDir, page)} -> ${url}`);
    }
  }
}
if (missingAssets.length > 0) {
  throw new Error(
    `these pages point at files that are not in dist:\n  ${missingAssets.join('\n  ')}`,
  );
}
// A walk that visited nothing proves nothing: if the pattern above stops
// matching — a template that writes its own tags differently, say — this is
// what says so rather than a silent pass over an empty list.
if (checkedAssets < 20) {
  throw new Error(`only ${checkedAssets} asset links found; the scan has stopped scanning`);
}

console.log(
  `built ${built} pages -> ${relative(process.cwd(), distDir)} ` +
    `(${checkedAssets} asset links, all present)`,
);
