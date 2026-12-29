import { readFile } from 'node:fs/promises'
import { JSDOM } from 'jsdom'
import { renderGuideBody, siteUrl } from './guides.mjs'

// Only the user manual goes on the site. A new file needs an explicit place
// in the navigation before it can be published.
const sections = {
  'Getting started': {
    index: 'Overview',
    installation: 'Installation',
    'everyday-controls': 'Everyday controls',
    'oled-care': 'OLED care',
    checkup: 'Checkup',
  },
  Displays: {
    'display-profiles': 'Profiles',
    resolutions: 'Resolutions',
    arrangement: 'Arrangement',
    'display-setups': 'Saved layouts',
    'virtual-displays': 'Virtual displays',
  },
  Automation: {
    automation: 'Setup and AI agents',
    cli: {
      label: 'CLI reference',
      children: {
        awake: 'candela awake',
        'display-cli': 'candela display',
        'profile-cli': 'candela profile',
      },
    },
  },
  Support: {
    troubleshooting: 'Troubleshooting',
    diagnostics: 'Diagnostics',
    'report-a-bug': 'Report a bug',
    'advanced-settings': 'Advanced settings',
  },
}

function docPath(slug) {
  return slug === 'index' ? '/docs/' : `/docs/${slug}/`
}

function resolveLinks(source) {
  return source
    .replace(/\]\(([\w-]+)\.md(?=[)#])/g, (_, slug) => `](${docPath(slug)}`)
    .replaceAll('](../../', '](https://github.com/Rydersel/Candela/blob/main/')
    .replaceAll('](../', '](https://github.com/Rydersel/Candela/blob/main/docs/')
}

async function loadDoc(folder, group, slug, label, parent = null) {
  const source = resolveLinks(await readFile(new URL(slug + '.md', folder), 'utf8'))
  const [heading, ...lines] = source.split('\n')
  if (!heading.startsWith('# ')) throw new Error(`Missing title in ${slug}.md`)
  const title = heading.slice(2)
  const path = docPath(slug)
  const body = JSDOM.fragment(renderGuideBody(lines.join('\n')))
  const first = body.querySelector('p')
  const intro = first.textContent.replace(/\s+/g, ' ').trim()
  const description = intro.length > 180 ? intro.slice(0, 180).replace(/\s+\S*$/, '…') : intro
  const outline = Array.from(body.querySelectorAll('h2'), h => ({ id: h.id, text: h.textContent }))
  const links = Array.from(body.querySelectorAll('a[href^="/docs/"]'), a => a.getAttribute('href'))
  const search = [{ path, title, heading: '', text: '' }]
  for (const el of body.children) {
    if (el.tagName === 'H2') search.push({ path: path + '#' + el.id, title, heading: el.textContent, text: '' })
    else search.at(-1).text += ' ' + el.textContent.replace(/\s+/g, ' ')
  }

  // Only short, plain introductions go in the illustrated masthead.
  const lead = ['awake', 'index'].includes(slug) ? first.textContent : null
  if (lead) first.remove()
  const html = Array.from(body.children, el => el.outerHTML).join('\n')
  const markdown = source.replaceAll('](/docs/', `](${siteUrl}/docs/`)
  return { slug, label, group, parent, path, title, description, outline, links, html, lead, markdown, search }
}

export async function loadDocs(siteRoot) {
  const folder = new URL('../docs/guide/', siteRoot)
  const docs = await Promise.all(Object.entries(sections).flatMap(([group, entries]) =>
    Object.entries(entries).flatMap(([slug, entry]) => {
      if (typeof entry === 'string') return loadDoc(folder, group, slug, entry)
      return [
        loadDoc(folder, group, slug, entry.label),
        ...Object.entries(entry.children).map(([child, label]) => loadDoc(folder, group, child, label, slug)),
      ]
    })))
  const targets = new Set(docs.flatMap(doc => doc.search.map(entry => entry.path)))
  for (const doc of docs) {
    for (const href of doc.links) {
      if (!targets.has(href)) throw new Error(`Broken documentation link from ${doc.path} to ${href}`)
    }
  }
  return docs
}
