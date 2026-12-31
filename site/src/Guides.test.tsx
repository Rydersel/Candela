// @vitest-environment jsdom

import { cleanup, render, within } from '@testing-library/react'
import { afterEach, describe, expect, it } from 'vitest'
import App from './App'
import { formatGuideDate, type Guide } from './guides'

const burnIn: Guide = {
  slug: 'oled-burn-in-mac',
  path: '/guides/oled-burn-in-mac/',
  title: 'How to prevent OLED burn-in on a Mac',
  description: 'What wears, what macOS offers, and where software fills the gap.',
  published: '2026-09-02',
  updated: '2026-09-03',
  checkedOn: 'macOS 26',
  html: '<p>An OLED panel wears where bright, unchanging content sits.</p>\n<h2 id="what-wears">What wears</h2>\n<p>The menu bar.</p>\n',
}

const brightness: Guide = {
  ...burnIn,
  slug: 'external-monitor-brightness-mac',
  path: '/guides/external-monitor-brightness-mac/',
  title: "How to control an external monitor's brightness from a Mac",
  description: 'Why the slider is missing and what works over the cable.',
}

// Every accessible name the site gives a Download or GitHub control, so no
// chrome escapes the placement sweep.
const actionNames = ['Download', 'Download for macOS', 'GitHub', 'View on GitHub']

function actionHrefs(queryAllByRole: ReturnType<typeof render>['queryAllByRole']) {
  return actionNames.flatMap((name) =>
    queryAllByRole('link', { name }).map((link) => link.getAttribute('href') ?? ''),
  )
}

describe('guide pages', () => {
  afterEach(cleanup)

  it('formats a frontmatter date as a calendar day, whatever the zone', () => {
    expect(formatGuideDate('2026-09-03')).toBe('September 3, 2026')
    expect(formatGuideDate('2026-12-31')).toBe('December 31, 2026')
  })

  it('renders one guide with its dates, its body and the guide placement on every action', () => {
    const { container, getByRole, queryAllByRole } = render(
      <App pathname="/guides/oled-burn-in-mac/" guides={[burnIn, brightness]} />,
    )

    expect(getByRole('heading', { level: 1 }).textContent).toBe(burnIn.title)
    expect(container.querySelector('time')?.getAttribute('datetime')).toBe('2026-09-03')
    expect(container.textContent).toContain('Updated September 3, 2026')
    expect(getByRole('heading', { level: 2, name: 'What wears' }).id).toBe('what-wears')
    expect(container.textContent).toContain('An OLED panel wears where bright, unchanging content sits.')

    // Header, closing card and footer. One action left in a landing bucket and
    // the section cannot be measured on its own.
    const actions = actionHrefs(queryAllByRole)
    expect(actions).toHaveLength(6)
    expect(actions.filter((href) => !href.endsWith('placement=guide'))).toEqual([])

    const more = getByRole('navigation', { name: 'More guides' })
    expect(within(more).getByRole('link', { name: brightness.title }).getAttribute('href')).toBe(brightness.path)
    expect(within(more).queryByRole('link', { name: burnIn.title })).toBeNull()

    const primary = getByRole('navigation', { name: 'Primary' })
    expect(within(primary).getByRole('link', { name: 'Guides' }).getAttribute('href')).toBe('/guides/')
    expect(within(primary).getByRole('link', { name: 'FAQ' }).getAttribute('href')).toBe('/#faq')
    expect(getByRole('main').id).toBe('content')
  })

  it('offers the demo in the overnight guide, even without hydration', () => {
    const guide = {
      ...burnIn, slug: 'keep-mac-awake-for-a-job', path: '/guides/keep-mac-awake-for-a-job/',
      hero: { src: '/guides/img/overnight.svg', width: 1400, height: 560 },
    }
    const { getByRole } = render(<App pathname={guide.path} guides={[guide]} />)
    const demo = getByRole('link', { name: /Watch demo of Keep Awake/ })
    expect(demo.getAttribute('href')).toMatch(/after-hours.*\.mp4$/)
    expect(demo.closest('.guide-hero')).toBeTruthy()
  })

  it('omits the more-guides block when there is nothing else to read', () => {
    const { queryByRole } = render(<App pathname="/guides/oled-burn-in-mac/" guides={[burnIn]} />)
    expect(queryByRole('navigation', { name: 'More guides' })).toBeNull()
  })

  it('closes the research article with attribution instead of the download card', () => {
    const research: Guide = {
      section: 'research',
      author: 'Ryder Selikow',
      ...burnIn,
      slug: 'reverse-engineered-oled-monitor',
      path: '/research/reverse-engineered-oled-monitor/',
    }
    const { getByRole, container } = render(<App pathname={research.path} guides={[research]} />)
    const note = getByRole('complementary', { name: 'About Candela' })
    expect(within(note).getByRole('link', { name: 'star Candela on GitHub' }).getAttribute('href'))
      .toBe('/github?placement=guide')
    expect(container.querySelector('.guide-try')).toBeNull()
    expect(container.querySelector('.guide-meta')?.textContent).toContain('By Ryder Selikow')
    expect(getByRole('link', { name: 'Ryder Selikow' }).getAttribute('rel')).toBe('author')
    expect(container.querySelector('.guide-kicker a')?.getAttribute('href')).toBe('/guides/#research')
  })

  it('lists every guide on the index with its description and date', () => {
    const { getByRole, getAllByRole, queryAllByRole } = render(<App pathname="/guides/" guides={[burnIn, brightness]} />)

    expect(getByRole('heading', { level: 1 }).textContent).toBe('Guides')
    const list = getByRole('list', { name: 'Guides' })
    const links = within(list).getAllByRole('link')
    expect(links.map((link) => link.getAttribute('href'))).toEqual([burnIn.path, brightness.path])
    expect(list.textContent).toContain(burnIn.description)
    expect(list.textContent).toContain('September 3, 2026')
    expect(getAllByRole('heading', { level: 2 }).map((heading) => heading.textContent)).toEqual([burnIn.title, brightness.title])

    const actions = actionHrefs(queryAllByRole)
    expect(actions).toHaveLength(4)
    expect(actions.filter((href) => !href.endsWith('placement=guide'))).toEqual([])
  })

  it('accepts the section paths with or without a trailing slash', () => {
    expect(render(<App pathname="/guides" guides={[burnIn]} />).getByRole('heading', { level: 1 }).textContent).toBe('Guides')
    cleanup()
    expect(render(<App pathname="/guides/oled-burn-in-mac" guides={[burnIn]} />).getByRole('heading', { level: 1 }).textContent).toBe(burnIn.title)
  })

  it('puts the Guides link in the footer of a guide page', () => {
    const { getByRole } = render(<App pathname="/guides/oled-burn-in-mac/" guides={[burnIn]} />)
    const footer = getByRole('contentinfo')
    expect(within(footer).getByRole('link', { name: 'Guides' }).getAttribute('href')).toBe('/guides/')
    expect(within(footer).getByRole('link', { name: 'Privacy' }).getAttribute('href')).toBe('/privacy/')
  })
})


describe('research navigation', () => {
  afterEach(cleanup)
  const research: Guide = { ...burnIn, section: 'research', author: 'Ryder Selikow', slug: 'investigation', path: '/research/investigation/', title: 'An investigation' }
  it('places research after all guides and keeps the original article address', () => {
    const page = render(<App pathname="/guides/" guides={[burnIn, research, brightness]} />)
    expect(page.getByRole('heading', { level: 1 }).textContent).toBe('Guides')
    const tutorials = page.getByRole('list', { name: 'Guides' })
    expect(within(tutorials).getAllByRole('link').map(link => link.getAttribute('href')))
      .toEqual([burnIn.path, brightness.path])
    const section = page.getByRole('region', { name: 'Research' })
    expect(section.id).toBe('research')
    expect(tutorials.compareDocumentPosition(section) & Node.DOCUMENT_POSITION_FOLLOWING).toBeTruthy()
    const list = within(section).getByRole('list', { name: 'Research articles' })
    expect(within(list).getByRole('link', { name: 'An investigation' }).getAttribute('href')).toBe(research.path)
    expect(within(list).queryByRole('link', { name: /How to prevent/ })).toBeNull()
    cleanup()
    expect(render(<App pathname="/research/investigation" guides={[research]} />).getByRole('heading', { level: 1 }).textContent).toBe(research.title)
  })
})
