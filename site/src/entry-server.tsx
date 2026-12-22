import { renderToString } from 'react-dom/server'
import App from './App'
import { DocsPage } from './DocsPage'
import type { Guide } from './guides'

// Re-exported for the prerender, which builds the guides hub's Markdown twin
// and cannot import the TypeScript source directly.
export { guides as guidesCopy, research as researchCopy } from './content/copy'

export function render(pathname = '/', guides: Guide[] = []) {
  return renderToString(<App pathname={pathname} guides={guides} />)
}

export { default as docsCss } from './components/Docs.css?inline'

export function renderDoc(props: Parameters<typeof DocsPage>[0]) {
  return renderToString(<DocsPage {...props} />)
}
