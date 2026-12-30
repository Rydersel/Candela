// @vitest-environment jsdom

import { cleanup, fireEvent, render, within } from '@testing-library/react'
import { afterEach, describe, expect, it, vi } from 'vitest'
import App from './App'

vi.mock('./components/HeroBackdropSwirl', () => ({
  HeroBackdropSwirl: () => null,
}))

class ObserverStub {
  observe() {}
  disconnect() {}
}

describe('App navigation', () => {
  afterEach(() => {
    cleanup()
    vi.unstubAllGlobals()
  })

  it('keeps the primary landmarks and download placements reachable', () => {
    vi.stubGlobal('IntersectionObserver', ObserverStub)
    vi.stubGlobal('matchMedia', () => ({
      matches: true,
      addEventListener() {},
      removeEventListener() {},
    }))

    const { container, getAllByRole, getByRole } = render(<App />)
    expect(getByRole('navigation', { name: 'Primary' })).toBeTruthy()
    const downloads = [
      ...getAllByRole('link', { name: 'Download for macOS' }),
      ...getAllByRole('link', { name: 'Download' }),
    ]

    expect(downloads).toHaveLength(3)
    expect(downloads.map((link) => link.getAttribute('href')).sort()).toEqual([
      '/download?placement=footer',
      '/download?placement=header',
      '/download?placement=hero',
    ])
    expect(container.querySelector('a[href="/download"]')).toBeNull()
    expect(getByRole('link', { name: 'Skip to content' }).getAttribute('href')).toBe('#content')
    expect(getByRole('main').id).toBe('content')
    const star = within(getByRole('main')).getByRole('link', { name: 'Star on GitHub' })
    expect(star.getAttribute('href')).toBe('/github?placement=hero')
  })

  it('links to the profile walkthrough and lets visitors compare job outcomes', () => {
    vi.stubGlobal('IntersectionObserver', ObserverStub)
    vi.stubGlobal('matchMedia', () => ({
      matches: true,
      addEventListener() {},
      removeEventListener() {},
    }))
    const { getByRole } = render(<App />)
    const profiles = getByRole('figure', { name: 'Example display profiles' })
    const job = getByRole('region', { name: 'Let your displays sleep while your Mac works.' })
    for (const [label, target] of [['Profiles', profiles], ['CLI & AI agents', job]] as const) {
      const link = getByRole('link', { name: label }) as HTMLAnchorElement
      expect(document.getElementById(link.hash.slice(1))?.contains(target)).toBe(true)
    }

    expect(within(profiles).getByRole('img', { name: /Evening profile.*Undo/ })).toBeTruthy()
    expect(profiles.querySelector('video')?.getAttribute('preload')).toBe('none')
    const fullSize = getByRole('link', { name: 'Watch full size' })
    expect(fullSize.getAttribute('href')).toBe(profiles.querySelector('source[type="video/mp4"]')?.getAttribute('src'))
    expect(job.textContent).toContain('candela awake --max 8h -- make build')
    const demo = within(job).getByRole('link', { name: /Watch demo of Keep Awake/ })
    expect(demo.getAttribute('href')).toMatch(/after-hours.*\.mp4$/)
    expect(job.querySelector('video')?.hasAttribute('src')).toBe(false)
    const running = within(job).getByRole('img', { name: /Website build in Active sessions/ })
    const initialSrc = running.getAttribute('src')
    expect(running.closest('a')?.getAttribute('href')).toBe(initialSrc)
    fireEvent.click(within(job).getByRole('button', { name: 'Finished' }))
    const finished = within(job).getByRole('img', { name: /Website build in Recent sessions/ })
    expect(finished.getAttribute('src')).not.toBe(initialSrc)
    expect(finished.closest('a')?.getAttribute('href')).toBe(finished.getAttribute('src'))
    expect(job.textContent).toContain('released its hold')
    fireEvent.click(within(job).getByRole('button', { name: 'Running' }))
    expect(running.getAttribute('src')).toBe(initialSrc)
    expect(within(job).getByRole('link', { name: 'Set up an overnight job' }).getAttribute('href'))
      .toBe('/guides/keep-mac-awake-for-a-job/')
  })

  it('keeps the feature overview aligned with the page narrative', () => {
    vi.stubGlobal('IntersectionObserver', ObserverStub)
    vi.stubGlobal('matchMedia', () => ({
      matches: true,
      addEventListener() {},
      removeEventListener() {},
    }))

    const { getByRole } = render(<App />)
    const overview = getByRole('navigation', { name: 'What Candela does' })
    const destinations = Array.from(overview.querySelectorAll('a'), (link) => link.getAttribute('href'))

    expect(destinations).toEqual([
      '#protection',
      '#controls',
      '#automation',
      '#sizes',
      '#checkup',
      '#setup',
      '#more',
    ])
    const sections = Array.from(document.querySelectorAll(destinations.join(',')), (section) => `#${section.id}`)
    expect(sections).toEqual(destinations)
  })

  it('keeps the header brand text-only while the hero carries the mark', () => {
    vi.stubGlobal('IntersectionObserver', ObserverStub)
    vi.stubGlobal('matchMedia', () => ({
      matches: true,
      addEventListener() {},
      removeEventListener() {},
    }))

    const { getByRole } = render(<App />)
    const navigation = getByRole('navigation', { name: 'Primary' })
    const brand = getByRole('link', { name: 'Candela' })

    expect(navigation.contains(brand)).toBe(true)
    expect(brand.querySelector('img')).toBeNull()
  })

  it('places product evidence before supporting proof in the document order', () => {
    vi.stubGlobal('IntersectionObserver', ObserverStub)
    vi.stubGlobal('matchMedia', () => ({
      matches: true,
      addEventListener() {},
      removeEventListener() {},
    }))

    const { getByRole } = render(<App />)
    const sizesFigure = getByRole('figure', {
      name: 'Measured on the Dell U2725QE, shown in landscape orientation.',
    })
    const sizesProof = getByRole('heading', { name: 'Sharper HiDPI' })
    const checkupReport = getByRole('img', { name: /saved checkup report/i })
    const checkupProof = getByRole('heading', { name: 'Monitor reports' })
    const exposureMap = getByRole('img', { name: /animated concept grid/i })
    const exposureProof = getByRole('heading', { name: 'Maps cumulative exposure' })

    expect(sizesFigure.compareDocumentPosition(sizesProof) & Node.DOCUMENT_POSITION_FOLLOWING).toBeTruthy()
    expect(checkupReport.compareDocumentPosition(checkupProof) & Node.DOCUMENT_POSITION_FOLLOWING).toBeTruthy()
    expect(exposureMap.compareDocumentPosition(exposureProof) & Node.DOCUMENT_POSITION_FOLLOWING).toBeTruthy()
  })

  it('focuses the measured sizes figure on five landscape HiDPI examples', () => {
    vi.stubGlobal('IntersectionObserver', ObserverStub)
    vi.stubGlobal('matchMedia', () => ({
      matches: true,
      addEventListener() {},
      removeEventListener() {},
    }))

    const { getByRole } = render(<App />)
    const figure = getByRole('figure', {
      name: 'Measured on the Dell U2725QE, shown in landscape orientation.',
    })
    const hiddenSizes = within(figure).getByRole('list', {
      name: 'Five landscape HiDPI size examples',
    })

    expect(within(hiddenSizes).getAllByRole('listitem')).toHaveLength(5)
    expect(hiddenSizes.textContent).toContain('2560 × 1440')
    expect(hiddenSizes.textContent).not.toContain('1440 × 2560')
  })

  it('keeps repository-only implementation caveats off the landing page', () => {
    vi.stubGlobal('IntersectionObserver', ObserverStub)
    vi.stubGlobal('matchMedia', () => ({
      matches: true,
      addEventListener() {},
      removeEventListener() {},
    }))

    const { queryByText } = render(<App />)

    expect(queryByText(/private macOS APIs/i)).toBeNull()
    expect(queryByText(/power command/i)).toBeNull()
  })

  it('surfaces panel history in the protection story', () => {
    vi.stubGlobal('IntersectionObserver', ObserverStub)
    vi.stubGlobal('matchMedia', () => ({
      matches: true,
      addEventListener() {},
      removeEventListener() {},
    }))

    const { container } = render(<App />)
    const protection = container.querySelector('#protection')

    expect(protection).not.toBeNull()
    expect(within(protection as HTMLElement).getByRole('heading', { name: 'Attributes display time by app' })).toBeTruthy()
    expect(within(protection as HTMLElement).getByRole('heading', { name: 'Exports a portable panel record' })).toBeTruthy()
  })

  it('keeps the toolbox focused on shipped user controls', () => {
    vi.stubGlobal('IntersectionObserver', ObserverStub)
    vi.stubGlobal('matchMedia', () => ({
      matches: true,
      addEventListener() {},
      removeEventListener() {},
    }))

    const { container } = render(<App />)
    const toolbox = container.querySelector('#more')

    expect(toolbox).not.toBeNull()
    expect(within(toolbox as HTMLElement).getAllByRole('heading', { level: 3 }).map((heading) => heading.textContent)).toEqual([
      'On-screen indicators',
      'Keyboard shortcuts',
      'Brightness and sliders',
      'Favorite resolutions',
      'Saved display layouts',
      'Virtual displays',
      'Keep Display Awake',
      'Pause OLED dimming',
      'Display diagnostics',
    ])
    expect(within(toolbox as HTMLElement).queryByRole('heading', { name: 'A menu bar app, properly' })).toBeNull()
  })

  it('groups the trust pledge and its supporting evidence in a named region', () => {
    vi.stubGlobal('IntersectionObserver', ObserverStub)
    vi.stubGlobal('matchMedia', () => ({
      matches: true,
      addEventListener() {},
      removeEventListener() {},
    }))

    const { getByRole } = render(<App />)
    const trust = getByRole('region', { name: 'The record is yours, and only yours.' })

    expect(trust.querySelectorAll('.trust-item')).toHaveLength(3)
  })
})
