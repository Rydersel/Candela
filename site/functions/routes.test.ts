import { describe, expect, it } from 'vitest'
import { onRequestPost as visit } from './analytics/visit'
import { onRequestPost as optOut } from './analytics/opt-out'
import { onRequestPost as optIn } from './analytics/opt-in'
import { onRequestGet as github, onRequestHead as githubHead } from './github'
import { onRequestGet as download, onRequestHead as downloadHead } from './download'
import type { D1Database, D1PreparedStatement, FunctionContext } from './lib/runtime'

class Statement implements D1PreparedStatement {
  readonly query: string
  readonly shouldThrow: boolean
  values: unknown[]
  constructor(query: string, shouldThrow: boolean, values: unknown[] = []) {
    this.query = query
    this.shouldThrow = shouldThrow
    this.values = values
  }
  bind(...values: unknown[]) { this.values = values; return this }
  async first<T>() { if (this.shouldThrow) throw new Error('d1 unavailable'); return null as T | null }
  async all<T>() { if (this.shouldThrow) throw new Error('d1 unavailable'); return { success: true, results: [] as T[] } }
  async run<T>() { if (this.shouldThrow) throw new Error('d1 unavailable'); return { success: true, results: [] as T[] } }
}

class Database implements D1Database {
  statements: Statement[] = []
  readonly shouldThrow: boolean
  constructor(shouldThrow = false) { this.shouldThrow = shouldThrow }
  prepare(query: string) { const value = new Statement(query, this.shouldThrow); this.statements.push(value); return value }
  async batch<T>(statements: D1PreparedStatement[]) {
    if (this.shouldThrow) throw new Error('d1 unavailable')
    return statements.map(() => ({ success: true, results: [] as T[] }))
  }
}

const events: Record<string, unknown[]> = { pageviews: [], downloads: [], github: [] }

const feed = '<?xml version="1.0"?><rss><channel>'
  + '<item><sparkle:version>1.0.1</sparkle:version><enclosure url="https://github.com/Rydersel/Candela/releases/download/v1.0.1/Candela-1.0.1.zip" length="1" type="application/octet-stream"/></item>'
  + '<item><sparkle:version>1.0.0</sparkle:version><enclosure url="https://github.com/Rydersel/Candela/releases/download/v1.0.0/Candela-1.0.0.zip" length="1" type="application/octet-stream"/></item>'
  + '</channel></rss>'
const latestDmg = 'https://github.com/Rydersel/Candela/releases/download/v1.0.1/Candela-1.0.1.dmg'

function context(request: Request, db = new Database(), feedMissing = false): FunctionContext {
  return {
    request,
    env: {
      ASSETS: { fetch: async () => feedMissing ? new Response('gone', { status: 404 }) : new Response(feed) },
      ANALYTICS_DB: db,
      ANALYTICS_SIGNING_KEY: 'a-test-secret-that-is-long-enough-for-hmac',
      ANALYTICS_PAGEVIEWS: { writeDataPoint: (event) => { events.pageviews.push(event) } },
      ANALYTICS_DOWNLOADS: { writeDataPoint: (event) => { events.downloads.push(event) } },
      ANALYTICS_GITHUB: { writeDataPoint: (event) => { events.github.push(event) } },
    },
  }
}

function post(path: string, cookie?: string) {
  return new Request(`https://candela.fyi${path}`, {
    method: 'POST',
    headers: {
      origin: 'https://candela.fyi',
      'content-type': 'application/json',
      ...(cookie ? { cookie } : {}),
    },
    body: path === '/analytics/visit' ? JSON.stringify({ referrerHost: 'github.com' }) : undefined,
    redirect: 'manual',
  })
}

describe('analytics routes', () => {
  it('creates a visit window and rejects cross-origin submissions', async () => {
    const response = await visit(context(post('/analytics/visit')))
    expect(events.pageviews).toContainEqual({ indexes: ['all'], blobs: ['all', 'unknown', 'unknown'], doubles: [1] })
    expect(response.status).toBe(204)
    expect(response.headers.get('set-cookie')).toContain('candela_measurement=')

    const hostile = post('/analytics/visit')
    hostile.headers.set('origin', 'https://example.com')
    expect((await visit(context(hostile))).status).toBe(403)
  })

  it('opts out by removing measurement state and setting a visible preference', async () => {
    const created = await visit(context(post('/analytics/visit')))
    const cookie = created.headers.get('set-cookie')!.split(';', 1)[0]
    const response = await optOut(context(post('/analytics/opt-out', cookie)))
    expect(response.status).toBe(303)
    expect(response.headers.get('location')).toBe('https://candela.fyi/privacy/?status=off')
    expect(response.headers.get('set-cookie')).toContain('candela_measurement=')
    expect(response.headers.get('set-cookie')).toContain('candela_analytics=off')
  })

  it('opts back in without creating a measurement in the preference request', async () => {
    const response = await optIn(context(post('/analytics/opt-in', 'candela_analytics=off')))
    expect(response.status).toBe(303)
    expect(response.headers.get('set-cookie')).toContain('candela_analytics=')
    expect(response.headers.get('set-cookie')).not.toContain('candela_measurement=')
  })

  it('records eligible GitHub navigation and always uses the fixed destination', async () => {
    const created = await visit(context(post('/analytics/visit')))
    const cookie = created.headers.get('set-cookie')!.split(';', 1)[0]
    const request = new Request('https://candela.fyi/github?placement=hero&url=https://example.com', {
      headers: { cookie, 'sec-fetch-site': 'same-origin', 'sec-fetch-mode': 'navigate', 'sec-fetch-dest': 'document' },
      redirect: 'manual',
    })
    const response = await github(context(request))
    expect(response.status).toBe(302)
    expect(response.headers.get('location')).toBe('https://github.com/Rydersel/Candela')
  })

  it('redirects even if D1 fails and does not write after opt-out', async () => {
    const failed = await download(context(new Request('https://candela.fyi/download?placement=hero', {
      headers: { 'sec-fetch-site': 'same-origin', 'sec-fetch-mode': 'navigate', 'sec-fetch-dest': 'document' },
      redirect: 'manual',
    }), new Database(true)))
    expect(failed.status).toBe(302)
    expect(failed.headers.get('location')).toBe(latestDmg)

    const db = new Database()
    const before = events.github.length
    await github(context(new Request('https://candela.fyi/github?placement=header', {
      headers: { cookie: 'candela_analytics=off', 'sec-fetch-site': 'same-origin', 'sec-fetch-mode': 'navigate', 'sec-fetch-dest': 'document' },
      redirect: 'manual',
    }), db))
    expect(db.statements).toHaveLength(0)
    expect(events.github).toHaveLength(before)
  })

  it('counts the README button as a cross-site download and keeps the same-origin rule elsewhere', async () => {
    const db = new Database()
    const readme = await download(context(new Request('https://candela.fyi/download?placement=readme', {
      headers: { 'sec-fetch-site': 'cross-site', 'sec-fetch-mode': 'navigate', 'sec-fetch-dest': 'document' },
      redirect: 'manual',
    }), db))
    expect(readme.status).toBe(302)
    expect(db.statements.length).toBeGreaterThan(0)
    expect(events.downloads).toContainEqual({ indexes: ['readme'], blobs: ['readme', 'unknown', 'unknown'], doubles: [1] })

    const crossSiteHero = new Database()
    await download(context(new Request('https://candela.fyi/download?placement=hero', {
      headers: { 'sec-fetch-site': 'cross-site', 'sec-fetch-mode': 'navigate', 'sec-fetch-dest': 'document' },
      redirect: 'manual',
    }), crossSiteHero))
    expect(crossSiteHero.statements).toHaveLength(0)
  })

  it('counts a click from a guide page under its own placement', async () => {
    const db = new Database()
    const before = events.downloads.length
    const response = await download(context(new Request('https://candela.fyi/download?placement=guide', {
      headers: { 'sec-fetch-site': 'same-origin', 'sec-fetch-mode': 'navigate', 'sec-fetch-dest': 'document' },
      redirect: 'manual',
    }), db))
    expect(response.status).toBe(302)
    expect(db.statements.length).toBeGreaterThan(0)
    expect(events.downloads.slice(before)).toContainEqual({ indexes: ['guide'], blobs: ['guide', 'unknown', 'unknown'], doubles: [1] })
  })

  // Link checkers and the release checklist probe with HEAD; without a handler the
  // request falls through to static assets and answers 404 for a working link.
  it('answers HEAD with the same redirects and records nothing', async () => {
    const db = new Database()
    const before = { downloads: events.downloads.length, github: events.github.length }
    const head = (path: string) => new Request(`https://candela.fyi${path}`, {
      method: 'HEAD',
      headers: { 'sec-fetch-site': 'same-origin', 'sec-fetch-mode': 'navigate', 'sec-fetch-dest': 'document' },
      redirect: 'manual',
    })
    const dl = await downloadHead(context(head('/download?placement=hero'), db))
    expect(dl.status).toBe(302)
    expect(dl.headers.get('location')).toBe(latestDmg)
    const gh = await githubHead(context(head('/github?placement=hero'), db))
    expect(gh.status).toBe(302)
    expect(gh.headers.get('location')).toBe('https://github.com/Rydersel/Candela')
    expect(db.statements).toHaveLength(0)
    expect(events.downloads).toHaveLength(before.downloads)
    expect(events.github).toHaveLength(before.github)
  })

  it('sends the download to the newest disk image the appcast lists', async () => {
    const response = await download(context(new Request('https://candela.fyi/download', {
      headers: { 'sec-fetch-site': 'same-origin', 'sec-fetch-mode': 'navigate', 'sec-fetch-dest': 'document' },
      redirect: 'manual',
    })))
    expect(response.status).toBe(302)
    expect(response.headers.get('location')).toBe(latestDmg)
  })

  // A pinned fallback URL once shipped one release behind; the releases page cannot go stale.
  it('falls back to the releases page when the appcast cannot be read', async () => {
    const response = await download(context(new Request('https://candela.fyi/download', {
      headers: { 'sec-fetch-site': 'same-origin', 'sec-fetch-mode': 'navigate', 'sec-fetch-dest': 'document' },
      redirect: 'manual',
    }), new Database(), true))
    expect(response.status).toBe(302)
    expect(response.headers.get('location')).toBe('https://github.com/Rydersel/Candela/releases/latest')
  })
})
