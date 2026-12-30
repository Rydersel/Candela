import { navigation } from '../content/copy'
import candelaMark from '../assets/candela-c.svg'
import './Header.css'

// placement tags this header's two actions with the section they were clicked
// from, so guide traffic is countable apart from the landing page's.
export function Header({
  homeHref = '#top',
  faqHref = '#faq',
  placement = 'header',
  sticky = false,
}: {
  homeHref?: string
  faqHref?: string
  placement?: 'header' | 'guide'
  sticky?: boolean
}) {
  return (
    <>
      <a className="skip-link" href="#content">
        {navigation.skip}
      </a>
      <header className={sticky ? 'site-header site-header-sticky' : 'site-header'}>
        <nav className="site-nav" aria-label={navigation.label}>
          <a className="site-brand" href={homeHref}>
            <img src={candelaMark} alt="" width="22" height="23" />
            {navigation.brand}
          </a>
          <div className="site-nav-links">
            <a className="site-nav-link nav-docs" href="/docs/">{navigation.docs}</a>
            <a className="site-nav-link" href="/research/">{navigation.research}</a>
            <a className="site-nav-link" href="/guides/">
              {navigation.guides}
            </a>
            <a className="site-nav-link" href={faqHref}>
              {navigation.faq}
            </a>
            <a className="site-nav-link" href={`/github?placement=${placement}`}>
              {navigation.github}
            </a>
            <a className="site-nav-download" href={`/download?placement=${placement}`}>
              {navigation.download}
            </a>
          </div>
        </nav>
      </header>
    </>
  )
}
