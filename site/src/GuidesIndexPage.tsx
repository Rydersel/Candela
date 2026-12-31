import { Header } from './components/Header'
import { Footer } from './components/Footer'
import { guides as copy, research } from './content/copy'
import { formatGuideDate, type Guide } from './guides'
import exposure from './assets/oled/exposure.webp'
import pixelTest from './assets/checkup/white.webp'
import lens from './assets/checkup/lens.webp'
import controls from './assets/captures/panel-flow-poster.webp'
import awake from './assets/after-hours/open.webp'
import './components/Guide.css'

// Reuse the homepage stills. Other articles can use their own header art.
const previews: Record<string, string> = {
  'oled-burn-in-mac': exposure,
  'check-new-monitor-dead-pixels-mac': pixelTest,
  'external-monitor-brightness-mac': controls,
  'keep-mac-awake-for-a-job': awake,
}

function ReadingList({ entries, label, heading: Heading }: {
  entries: Guide[]
  label: string
  heading: 'h2' | 'h3'
}) {
  return (
    <ul className="guide-list" role="list" aria-label={label}>
      {entries.map((guide) => {
        const art = previews[guide.slug] ?? guide.hero?.src
        return (
          <li key={guide.path}>
            <a className="guide-list-link" href={guide.path} aria-label={guide.title}>
              {art && (
                <span className="guide-still" data-guide={guide.slug}>
                  <img src={art} alt="" loading="lazy" />
                  {art === pixelTest && <img className="guide-lens" src={lens} alt="" loading="lazy" />}
                </span>
              )}
              <div>
                <Heading>{guide.title}</Heading>
                <p className="guide-summary">{guide.description}</p>
                <p className="guide-list-meta">
                  {guide.author && <span>By {guide.author}</span>}
                  {copy.updated} <time dateTime={guide.updated}>{formatGuideDate(guide.updated)}</time>
                </p>
              </div>
              <span className="guide-arrow" aria-hidden="true">↗</span>
            </a>
          </li>
        )
      })}
    </ul>
  )
}

export function GuidesIndexPage({ guides }: { guides: Guide[] }) {
  const tutorials = guides.filter((entry) => entry.section !== 'research')
  const investigations = guides.filter((entry) => entry.section === 'research')
  return (
    <>
      <Header homeHref="/" faqHref="/#faq" placement="guide" />
      <main id="content" className="guide-page">
        <div className="guide-index">
          <header className="guide-intro">
            <h1>{copy.h1}</h1>
            <p className="guide-lead">{copy.lead}</p>
          </header>
          <ReadingList entries={tutorials} label={copy.listLabel} heading="h2" />
          {investigations.length > 0 && (
            <section id="research" aria-labelledby="research-heading">
              <h2 id="research-heading">{research.h1}</h2>
              <ReadingList entries={investigations} label={research.listLabel} heading="h3" />
            </section>
          )}
        </div>
      </main>
      <Footer placement="guide" />
    </>
  )
}
