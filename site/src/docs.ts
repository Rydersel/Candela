import { startAnalytics } from './analytics'

type Result = { path: string; title: string; heading: string; text: string }

function enableSearch(root: HTMLElement) {
  const button = root.querySelector<HTMLButtonElement>('.manual-search')!
  const dialog = root.querySelector('dialog')!
  const input = dialog.querySelector('input')!
  const list = dialog.querySelector<HTMLElement>('.manual-results')!
  let index: Result[] | undefined

  function refresh() {
    if (!index) return
    const terms = input.value.trim().toLowerCase().split(/\s+/).filter(Boolean)
    const results = index.map(item => {
      const heading = (item.title + ' ' + item.heading).toLowerCase()
      const full = heading + ' ' + item.text.toLowerCase()
      const score = terms.filter(term => heading.includes(term)).length
      const match = terms.length ? terms.every(term => full.includes(term)) : !item.heading
      return { item, score, match }
    }).filter(entry => entry.match).sort((a, b) => b.score - a.score)
    list.replaceChildren()
    for (const { item } of results) {
      const link = document.createElement('a')
      link.href = item.path
      link.textContent = item.heading || item.title
      if (item.heading) {
        const hint = document.createElement('small')
        hint.textContent = item.title
        link.append(hint)
      }
      list.append(link)
    }
    if (!results.length) list.textContent = 'No matches. Try “brightness” or “awake”.'
    list.scrollTop = 0
  }

  async function open() {
    dialog.showModal()
    input.select()
    if (index) return
    list.textContent = 'Loading docs…'
    try {
      const response = await fetch('/docs/search.json')
      if (!response.ok) throw new Error()
      index = await response.json()
      refresh()
    } catch {
      list.textContent = 'Search is unavailable. Browse the documentation menu instead.'
    }
  }

  button.hidden = false
  button.onclick = open
  input.oninput = refresh
  input.onkeydown = event => {
    if (event.key === 'Enter' || event.key === 'ArrowDown') {
      event.preventDefault()
      const first = list.querySelector('a')
      if (event.key === 'Enter') first?.click()
      else first?.focus()
    }
  }
  list.onclick = event => {
    if (event.target instanceof Element && event.target.closest('a')) dialog.close()
  }
  document.addEventListener('keydown', event => {
    if ((event.metaKey || event.ctrlKey) && event.key.toLowerCase() === 'k') {
      event.preventDefault()
      void open()
    }
  })
}

// Without JavaScript, the same examples are ordinary headings, commands and notes.
function enableExamples(article: HTMLElement) {
  const headings = Array.from(article.querySelectorAll('h3'))
  if (headings.length < 2) return
  const controls = document.createElement('div')
  controls.className = 'manual-examples'
  controls.setAttribute('role', 'group')
  controls.setAttribute('aria-label', 'Command examples')
  headings[0].before(controls)
  const examples = headings.map(heading => {
    const button = document.createElement('button')
    button.textContent = heading.textContent
    controls.append(button)
    const panel = document.createElement('div')
    panel.id = heading.id
    panel.className = 'manual-example'
    while (heading.nextElementSibling && !heading.nextElementSibling.matches('h2, h3')) {
      panel.append(heading.nextElementSibling)
    }
    heading.replaceWith(panel)
    button.setAttribute('aria-controls', panel.id)
    return { button, panel }
  })
  function select(id: string) {
    for (const { button, panel } of examples) {
      panel.hidden = panel.id !== id
      button.setAttribute('aria-pressed', String(!panel.hidden))
    }
  }
  for (const { button, panel } of examples) button.onclick = () => select(panel.id)
  select(examples[0].panel.id)
  function followHash() {
    const match = examples.find(({ panel }) => '#' + panel.id === location.hash)
    if (!match) return
    select(match.panel.id)
    controls.scrollIntoView()
  }
  followHash()
  window.addEventListener('hashchange', followHash)
}

function enableCopy(code: HTMLElement) {
  const pre = code.parentElement!
  const text = code.textContent.trimEnd()
  const button = document.createElement('button')
  button.className = 'manual-copy'
  button.textContent = 'Copy'
  button.setAttribute('aria-live', 'polite')
  button.onclick = async () => {
    try {
      await navigator.clipboard.writeText(text)
      button.textContent = 'Copied'
    } catch {
      window.getSelection()?.selectAllChildren(code)
      button.textContent = '⌘ C'
    }
    setTimeout(() => { button.textContent = 'Copy' }, 1800)
  }
  pre.append(button)
  // Highlight only Candela and its flags. The clipboard keeps the source verbatim.
  if (text.startsWith('candela ')) {
    code.replaceChildren()
    for (const part of text.split(/(\bcandela\b|--[a-z][a-z-]*)/g)) {
      if (part === 'candela' || part.startsWith('--')) {
        const token = document.createElement('span')
        token.textContent = part
        code.append(token)
      } else code.append(part)
    }
  }
}

function startDocs() {
  const root = document.querySelector<HTMLElement>('[data-docs]')!
  const theme = root.querySelector<HTMLButtonElement>('.manual-theme')!
  const article = root.querySelector('article')!
  theme.hidden = false
  function setLight(light: boolean) {
    root.classList.toggle('manual-light', light)
    theme.setAttribute('aria-pressed', String(light))
  }
  try {
    setLight(localStorage.getItem('candela-docs-theme') === 'light')
  } catch { /* Storage is optional. */ }
  theme.onclick = () => {
    const light = !root.classList.contains('manual-light')
    setLight(light)
    try {
      localStorage.setItem('candela-docs-theme', light ? 'light' : 'dark')
    } catch { /* The current page still switches. */ }
  }
  enableSearch(root)
  if (root.dataset.docs === 'awake') enableExamples(article)
  article.querySelectorAll<HTMLElement>('pre > code').forEach(enableCopy)
  const outline = root.querySelector<HTMLDetailsElement>('.manual-outline')
  if (outline) outline.onclick = event => {
    if (event.target instanceof HTMLAnchorElement) outline.open = false
  }
}

startDocs()
void startAnalytics()
