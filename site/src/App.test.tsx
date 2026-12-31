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
    const header = getByRole('navigation', { name: 'Primary' })
    expect(within(header).getAllByRole('link').map(link => link.textContent)).toEqual([
      'Candela', 'Docs', 'Guides', 'FAQ', 'GitHub', 'Download',
    ])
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
    expect(within(header).getByRole('link', { name: 'GitHub' }).getAttribute('href'))
      .toBe('/github?placement=header')
    expect(within(getByRole('contentinfo')).getByRole('link', { name: 'View on GitHub' }).getAttribute('href'))
      .toBe('/github?placement=footer')
    const heroDownload = within(getByRole('main')).getByRole('link', { name: 'Download for macOS' })
    expect(within(heroDownload.parentElement!).getByRole('link', { name: 'View on GitHub' }).getAttribute('href'))
      .toBe('/github?placement=hero')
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
    const job = getByRole('region', { name: 'Keep your Mac awake until the job finishes.' })
    for (const [label, target] of [['Profiles', profiles], ['CLI & AI agents', job]] as const) {
      const link = within(getByRole('group', { name: 'New in 1.1' })).getByRole('link', { name: label }) as HTMLAnchorElement
      expect(document.getElementById(link.hash.slice(1))?.contains(target)).toBe(true)
    }

    expect(within(profiles).getByRole('img', { name: /Evening profile.*Undo/ })).toBeTruthy()
    expect(profiles.querySelector('video')?.getAttribute('preload')).toBe('none')
    const fullSize = getByRole('link', { name: 'Watch full size' })
    expect(fullSize.getAttribute('href')).toBe(profiles.querySelector('source[type="video/mp4"]')?.getAttribute('src'))
    const commandLink = within(job).getByRole('link', { name: 'CLI' })
    expect(commandLink.getAttribute('href')).toBe('/docs/awake/')
    expect(commandLink.closest('p')?.textContent).toContain('ask your AI agent to run the same command')
    expect(within(job).getByRole('link', { name: 'AI agent' }).getAttribute('href'))
      .toBe('/docs/automation/#install-the-agent-skill')
    const demo = within(job).getByRole('link', { name: /Play demo of Keep Awake/ })
    expect(demo.getAttribute('href')).toMatch(/after-hours.*\.mp4$/)
    expect(job.querySelector('video')?.hasAttribute('src')).toBe(false)
    const picture = within(job).getByRole('figure', { name: 'A video render with Candela' })
    const motion = picture.querySelector('video')
    expect(motion?.getAttribute('preload')).toBe('none')
    expect(motion?.hasAttribute('src')).toBe(false)
    const running = within(picture).getByRole('img', { name: /An open MacBook/ })
    expect(running.closest('a')?.getAttribute('href')).toBe(running.getAttribute('src'))
    fireEvent.click(within(job).getByRole('button', { name: 'Lid closed' }))
    expect(within(picture).getByRole('img', { name: /closed at night/ })).toBeTruthy()
    fireEvent.click(within(job).getByRole('button', { name: 'Finished' }))
    const finished = within(picture).getByRole('img', { name: /reaches 100%/ })
    expect(finished.closest('a')?.getAttribute('href')).toBe(finished.getAttribute('src'))
    expect(picture.querySelector('[data-visible]')).toBe(finished)
    expect(motion?.hasAttribute('src')).toBe(false)
    expect(job.textContent).toContain('lets your Mac sleep again')
    fireEvent.click(within(job).getByRole('button', { name: 'Running' }))
    expect(within(picture).getByRole('img')).toBe(running)
    expect(within(job).getByRole('link', { name: 'Setup guide' }).getAttribute('href'))
      .toBe('/guides/keep-mac-awake-for-a-job/')
  })

  it('advances a single scene, restarts at the end and lets arrow keys move focus', () => {
    vi.stubGlobal('IntersectionObserver', ObserverStub)
    vi.stubGlobal('matchMedia', () => ({ matches: true, addEventListener() {}, removeEventListener() {} }))
    const { getByRole } = render(<App />)
    for (const [label, names] of [
      ['Keep Awake scenes', ['Running', 'Lid closed', 'Finished']],
      ['OLED Care scenes', ['Exposure', 'Dimming', 'Restore', 'History']],
    ] as const) {
      const group = within(getByRole('group', { name: label }))
      const selected = () => group.getByRole('button', { pressed: true })
      expect(selected().textContent).toBe(names[0])
      for (const next of names.slice(1)) {
        fireEvent.click(getByRole('button', { name: 'Next scene, ' + next }))
        expect(selected().textContent).toBe(next)
      }
      fireEvent.click(getByRole('button', { name: 'Start over, ' + names[0] }))
      expect(selected().textContent).toBe(names[0])
      fireEvent.keyDown(selected(), { key: 'ArrowLeft' })
      expect(selected().textContent).toBe(names.at(-1))
      expect(document.activeElement).toBe(selected())
      fireEvent.keyDown(selected(), { key: 'ArrowRight' })
      expect(document.activeElement).toBe(selected())
      expect(selected().textContent).toBe(names[0])
    }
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
      '#setup',
      '#automation',
      '#sizes',
      '#checkup',
      '#layouts',
      '#profiles',
      '#more',
    ])
    const sections = Array.from(document.querySelectorAll(destinations.join(',')), (section) => `#${section.id}`)
    expect(sections).toEqual(destinations)
  })

  it('places release links before the headline and the overview below the monitor', () => {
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
    expect(brand.querySelector('img')?.getAttribute('alt')).toBe('')
    const desktop = getByRole('img', { name: /arranged as a desk of windows/ })
    const release = within(getByRole('group', { name: 'New in 1.1' }))
    for (const item of [
      release.getByRole('link', { name: 'Profiles' }),
      release.getByRole('link', { name: 'CLI & AI agents' }),
    ]) {
      expect(navigation.compareDocumentPosition(item) & Node.DOCUMENT_POSITION_FOLLOWING).toBeTruthy()
      const headline = getByRole('heading', { level: 1 })
      expect(item.compareDocumentPosition(headline) & Node.DOCUMENT_POSITION_FOLLOWING).toBeTruthy()
    }
    const download = within(getByRole('main')).getByRole('link', { name: 'Download for macOS' })
    const brew = getByRole('button', { name: /Copy the Homebrew install command/ })
    const overview = getByRole('link', { name: 'Watch overview of Candela (1:26)' })
    expect(download.compareDocumentPosition(brew) & Node.DOCUMENT_POSITION_FOLLOWING).toBeTruthy()
    expect(brew.compareDocumentPosition(desktop) & Node.DOCUMENT_POSITION_FOLLOWING).toBeTruthy()
    expect(desktop.compareDocumentPosition(overview) & Node.DOCUMENT_POSITION_FOLLOWING).toBeTruthy()
    expect(desktop.closest('figure')?.querySelector('figcaption')?.contains(overview)).toBe(true)
    expect(overview.id).toBe('overview')
    expect(overview.getAttribute('href')).toMatch(/candela-overview.*\.mp4$/)
    expect(overview.getAttribute('data-hevc')).toMatch(/candela-overview-hevc.*\.mp4$/)
    const video = overview.parentElement!.querySelector('dialog video')!
    expect(video.getAttribute('preload')).toBe('none')
    expect(video.hasAttribute('src')).toBe(false)
  })

  it('pairs each demonstration with its controls and guide', () => {
    vi.stubGlobal('IntersectionObserver', ObserverStub)
    vi.stubGlobal('matchMedia', () => ({
      matches: true,
      addEventListener() {},
      removeEventListener() {},
    }))

    const { getByRole } = render(<App />)
    const exposureMap = getByRole('img', { name: /illustration of the exposure grid/i })
    const history = getByRole('button', { name: 'History' })
    expect(exposureMap.compareDocumentPosition(history) & Node.DOCUMENT_POSITION_FOLLOWING).toBeTruthy()

    const controls = within(getByRole('region', { name: 'Control your monitor with your Mac’s keys.' }))
    expect(controls.getByRole('link', { name: 'Controls guide' }).getAttribute('href')).toBe('/docs/everyday-controls/')
    const demo = controls.getByRole('link', { name: 'Play demo of Keyboard and menu bar controls (0:38)' })
    expect(demo.getAttribute('href')).toMatch(/mac-keys.*\.mp4$/)

    const sizes = within(getByRole('region', { name: 'Resolutions macOS leaves out.' }))
    expect(sizes.getByRole('link', { name: 'Resolution guide' }).getAttribute('href')).toBe('/docs/resolutions/')
    expect(sizes.getByRole('slider').getAttribute('aria-valuetext')).toBe('Looks like 2560 × 1440')

    const checkup = within(getByRole('region', { name: 'Spot dead pixels and burn-in.' }))
    expect(checkup.getByRole('link', { name: 'Checkup guide' }).getAttribute('href')).toBe('/docs/checkup/')
    expect(checkup.getByText(/uneven lighting/).textContent).toContain('report')
    const example = checkup.getByRole('figure', { name: /example of a dead pixel/i })
    expect(within(example).getByText(/Switch colors/)).toBeTruthy()
    const field = checkup.getByRole('img', { name: /one dark pixel/i })
    expect(field.querySelectorAll('img')).toHaveLength(3)
    // A late image for a previously requested color must never take over.
    fireEvent.click(checkup.getByRole('button', { name: 'Blue' }))
    fireEvent.click(checkup.getByRole('button', { name: 'Red' }))
    fireEvent.load(field.querySelector('img[src*="blue.webp"]')!)
    expect(field.getAttribute('aria-busy')).toBe('true')
    expect(field.getAttribute('aria-label')).toContain('white field')
    for (const name of ['Red', 'Green', 'Blue', 'White']) {
      fireEvent.click(checkup.getByRole('button', { name }))
      expect(checkup.getAllByRole('button', { pressed: true })).toHaveLength(1)
      expect(checkup.getByRole('button', { pressed: true }).textContent).toBe(name)
      if (name === 'Red' || name === 'Green') {
        fireEvent.load(field.querySelector(`img[src*="${name.toLowerCase()}.webp"]`)!)
      }
      expect(field.getAttribute('aria-busy')).toBe('false')
      expect(field.getAttribute('aria-label')).toContain(name.toLowerCase() + ' field')
      const layers = field.querySelectorAll('img[data-active]')
      expect(layers).toHaveLength(2)
      for (const img of layers) expect(img.getAttribute('src')).toContain(name.toLowerCase() + '.webp')
    }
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
    const story = within(protection as HTMLElement)
    expect(story.getByRole('link', { name: 'Play demo 0:50' })).toBeTruthy()
    const player = protection?.querySelector('.oled-scene video')
    expect(player?.getAttribute('preload')).toBe('none')
    expect(protection?.querySelector('.oled-orbit')?.hasAttribute('src')).toBe(false)
    expect(story.queryByRole('button', { name: 'Pause animation' })).toBeNull()
    const source = player?.getAttribute('src')
    for (const name of ['Dimming', 'Restore', 'History']) {
      const chapter = story.getByRole('button', { name })
      fireEvent.click(chapter)
      expect(chapter.getAttribute('aria-pressed')).toBe('true')
      expect(protection?.querySelector('.oled-scene video')).toBe(player)
      expect(player?.getAttribute('src')).toBe(source)
    }
    expect(protection?.querySelector('.oled-orbit')).toBeNull()
    expect(story.getByRole('img', { name: /exposure record/ })).toBeTruthy()
    expect(story.getByText(/screen time by app or export/).getAttribute('aria-hidden')).toBe('false')
  })

  it('shows the complete setup inline and keeps the saved layout guide separate', () => {
    vi.stubGlobal('IntersectionObserver', ObserverStub)
    vi.stubGlobal('matchMedia', () => ({
      matches: true,
      addEventListener() {},
      removeEventListener() {},
    }))

    const { getByRole } = render(<App />)
    const region = getByRole('region', { name: 'Your desk, remembered.' })
    const desk = within(region)
    expect(desk.getByRole('img', { name: /ultrawide monitor/ }).getAttribute('loading')).toBe('lazy')
    expect(desk.getByRole('link', { name: 'Saved layouts' }).getAttribute('href')).toBe('/docs/display-setups/')
    expect(region.querySelector('[data-standby]')).toBeNull()

    const setup = getByRole('region', { name: 'The right settings, automatically.' })
    expect(within(setup).queryByRole('link')).toBeNull()
    expect(setup.querySelector('dialog')).toBeNull()
    expect(within(setup).getByRole('img', { name: /Candela detects two monitors/ }).getAttribute('loading')).toBe('lazy')
    expect(within(setup).getByRole('button', { name: 'Play setup' })).toBeTruthy()
    const clips = setup.querySelectorAll('video')
    expect(clips).toHaveLength(1)
    expect(clips[0].getAttribute('src')).toMatch(/walkthrough-inline.*\.mp4$/)
    expect(clips[0].preload).toBe('none')
    expect(clips[0].loop).toBe(false)
    expect(clips[0].playsInline).toBe(true)
  })

  it('leads with profiles and automation, then links to the rest of the toolbox', () => {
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
      'Display profiles',
      'Command line (CLI)',
      'AI agent skill',
      'Keep Awake',
      'Display arrangement',
      'Virtual displays',
      'Keyboard shortcuts',
      'Brightness and sliders',
      'Favorite resolutions',
      'Display diagnostics',
      'On-screen indicators',
      'And more',
    ])
    const list = within(toolbox as HTMLElement).getByRole('list')
    const tools = within(list).getAllByRole('listitem')
    expect(tools).toHaveLength(12)
    expect(within(list).getByRole('link', { name: /Explore the Candela docs/ }).getAttribute('href')).toBe('/docs/')
    expect(within(list).getByText(/lid closed/)).toBeTruthy()
    expect(within(list).getByText(/one click/)).toBeTruthy()
    for (const tool of tools) {
      expect(within(tool).getByRole('heading', { level: 3 })).toBeTruthy()
      expect(within(tool).getByRole('paragraph').textContent).toBeTruthy()
    }
  })

  it('keeps the app privacy promise just before the last feature list', () => {
    vi.stubGlobal('IntersectionObserver', ObserverStub)
    vi.stubGlobal('matchMedia', () => ({
      matches: true,
      addEventListener() {},
      removeEventListener() {},
    }))

    const { getByRole } = render(<App />)
    const trust = getByRole('region', { name: 'Your display data stays on your Mac.' })
    expect(within(trust).getByText('Everything from display setup to OLED protection runs locally.')).toBeTruthy()
    expect(trust.textContent).toContain('requires no account and sends no usage telemetry')
    const link = within(trust).getByRole('link', { name: 'Privacy details' })
    expect(link.getAttribute('href')).toBe('/privacy/#app')
    expect(trust.previousElementSibling?.id).toBe('profiles')
    expect(trust.nextElementSibling?.id).toBe('more')
    expect(trust.nextElementSibling?.nextElementSibling?.id).toBe('faq')
  })

  it('links directly to the app disclosure on the privacy page', () => {
    const { getByRole } = render(<App pathname="/privacy/" />)
    const section = getByRole('heading', { name: 'What the app does' }).closest('section')
    expect(section?.id).toBe('app')
    expect(section?.textContent).toContain('uploads no display-health record')
  })
})
