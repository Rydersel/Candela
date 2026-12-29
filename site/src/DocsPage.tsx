import mark from './assets/candela-c.svg'

type Doc = {
  title: string
  label: string
  slug: string
  path: string
  group: string
  parent: string | null
  lead: string | null
  outline: { id: string; text: string }[]
  html: string
}

function Contents({ docs, page }: { docs: Doc[]; page: Doc }) {
  const groups = [...new Set(docs.map(doc => doc.group))]
  const link = (doc: Doc) => (
    <a href={doc.path} aria-current={doc === page ? 'page' : undefined}>{doc.label}</a>
  )
  return (
    <nav aria-label="Documentation" className="manual-nav">
      {groups.map(group => (
        <div key={group}>
          <strong>{group}</strong>
          <ul role="list" aria-label={group}>
            {docs.filter(doc => doc.group === group && !doc.parent).map(doc => {
              const children = docs.filter(child => child.parent === doc.slug)
              return (
                <li key={doc.path}>
                  {link(doc)}
                  {children.length > 0 && (
                    <ul role="list" aria-label={doc.label}>
                      {children.map(child => <li key={child.path}>{link(child)}</li>)}
                    </ul>
                  )}
                </li>
              )
            })}
          </ul>
        </div>
      ))}
    </nav>
  )
}

export function DocsPage({ docs, page }: { docs: Doc[]; page: Doc }) {
  const addedIn11 = page.group === 'Automation' || page.slug === 'display-profiles'
  return (
    <div className="manual" data-docs={page.slug}>
      <a href="#content" className="skip-link">Skip to content</a>
      <header className="manual-header">
        <div>
          <div className="manual-brand">
            <a href="/"><img src={mark} alt="" width="27" height="28" />Candela</a>
            <a href="/docs/">Docs</a>
          </div>
          <button type="button" className="manual-search" hidden aria-label="Search docs" aria-haspopup="dialog">
            <svg width="17" height="17" viewBox="0 0 20 20" fill="none" stroke="currentColor" strokeWidth="1.6" aria-hidden="true">
              <circle cx="8" cy="8" r="6" /><path d="M12.5 12.5 18 18" />
            </svg>
            <span>Search docs</span><kbd>⌘ K</kbd>
          </button>
          <a className="manual-extra" href="/guides/">Guides</a>
          <a className="manual-extra" href="https://github.com/Rydersel/Candela">GitHub ↗</a>
          <button className="manual-theme" hidden type="button" aria-label="Light mode" aria-pressed="false">
            <svg width="19" height="19" viewBox="0 0 24 24" fill="none" stroke="currentColor" strokeWidth="1.6" aria-hidden="true">
              <circle cx="12" cy="12" r="4"/><path d="M12 2v3m0 14v3M2 12h3m14 0h3M5 5l2 2m10 10 2 2M5 19l2-2M17 7l2-2"/>
            </svg>
          </button>
        </div>
      </header>
      <div className="manual-layout">
        <div className="manual-sidebar">
          <Contents docs={docs} page={page} />
        </div>
        <details className="manual-menu">
          <summary>Browse docs</summary>
          <Contents docs={docs} page={page} />
        </details>
        <main id="content">
          <header className={page.lead ? 'manual-intro illustrated' : 'manual-intro'}>
            <p className="manual-section">{page.group}{addedIn11 && <span> / Candela 1.1+</span>}</p>
            <h1>{page.title}</h1>
            {page.lead && <p className="manual-lead">{page.lead}</p>}
          </header>
          {page.outline.length > 2 && (
            <details className="manual-outline">
              <summary>On this page</summary>
              {page.outline.map(item => <a key={item.id} href={'#' + item.id}>{item.text}</a>)}
            </details>
          )}
          <article dangerouslySetInnerHTML={{ __html: page.html }} />
          <footer>
            <a href={page.path + 'index.md'}>View Markdown</a>
            <a href="/docs/troubleshooting/">Troubleshooting</a>
            <a href="/privacy/">Privacy</a>
          </footer>
        </main>
      </div>
      <dialog aria-label="Search documentation">
        <form method="dialog">
          <input type="search" aria-label="Search docs" placeholder="Search docs and commands" autoComplete="off" />
          <button type="submit" aria-label="Close search">Esc</button>
        </form>
        <div className="manual-results" />
      </dialog>
    </div>
  )
}
