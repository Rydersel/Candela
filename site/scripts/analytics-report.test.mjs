import assert from 'node:assert/strict'
import test from 'node:test'
import * as reportModule from './analytics-report.mjs'

const { buildReport, dayRange, formatCsv, formatHtml, formatTable, parseArgs } = reportModule

test('parseArgs accepts supported windows and CSV output', () => {
  assert.deepEqual(parseArgs(['--days', '7']), { days: 7, format: 'table', open: false })
  assert.deepEqual(parseArgs(['--days', '30', '--format', 'csv']), { days: 30, format: 'csv', open: false })
  assert.deepEqual(parseArgs(['--format', 'html', '--open']), { days: 7, format: 'html', open: true })
  assert.throws(() => parseArgs(['--days', '8']), /7 or 30/)
  assert.throws(() => parseArgs(['--format', 'json']), /table, csv or html/)
  assert.throws(() => parseArgs(['--open']), /only applies/)
})

test('buildReport zero-fills the per-day series across the whole range', () => {
  const today = new Date('2026-09-02T15:00:00Z')
  const report = buildReport({
    counters: [],
    rollups: [],
    liveCompleted: [],
    provisionalWindows: 0,
    daily: [
      { day: '2026-08-31', metric: 'pageview', value: 5 },
      { day: '2026-08-31', metric: 'download_attempt', value: 2 },
      { day: '2026-09-02', metric: 'github_attempt', value: 1 },
      { day: '2026-08-01', metric: 'pageview', value: 99 },
    ],
  }, 7, today)

  assert.deepEqual(dayRange(7, today), ['2026-08-27', '2026-08-28', '2026-08-29', '2026-08-30', '2026-08-31', '2026-09-01', '2026-09-02'])
  assert.equal(report.daily.length, 7)
  assert.deepEqual(report.daily[4], { day: '2026-08-31', pageviews: 5, downloads: 2, github: 0, updates: 0 })
  assert.deepEqual(report.daily[5], { day: '2026-09-01', pageviews: 0, downloads: 0, github: 0, updates: 0 })
  assert.deepEqual(report.daily[6], { day: '2026-09-02', pageviews: 0, downloads: 0, github: 1, updates: 0 })
  assert.equal(report.daily.reduce((sum, point) => sum + point.pageviews, 0), 5)
})

test('formatHtml is self-contained and escapes values that come from the database', () => {
  const html = formatHtml({
    days: 7,
    pageviews: 12,
    completedWindows: 4,
    provisionalWindows: 1,
    githubAttempts: 3,
    uniqueGithubWindows: 2,
    githubConversion: 50,
    downloadAttempts: 5,
    uniqueDownloadWindows: 3,
    downloadConversion: 75,
    updateChecks: 0,
    versionsDay: null,
    versions: {},
    optOuts: 0,
    droppedWrites: 0,
    cleanupRuns: 1,
    placements: { github: { hero: 2 }, download: { hero: 2, header: 1 } },
    dimensions: { country: { US: 3, unknown: 1 }, device: {}, referrer: { '<script>alert(1)</script>': 1 } },
    daily: [
      { day: '2026-09-01', pageviews: 7, downloads: 3, github: 1, updates: 0 },
      { day: '2026-09-02', pageviews: 5, downloads: 2, github: 2, updates: 0 },
    ],
  }, new Date('2026-09-02T10:30:00Z'))

  assert.match(html, /<title>Candela analytics, last 7 days<\/title>/)
  assert.match(html, /generated 2026-09-02 10:30 UTC/)
  assert.doesNotMatch(html, /<script>alert/)
  assert.match(html, /&lt;script&gt;alert\(1\)&lt;\/script&gt;/)
  assert.doesNotMatch(html, /<script|src="http|href="http/)
  assert.equal((html.match(/<svg /g) ?? []).length, 4)
  assert.match(html, /<title>2026-09-01: 7<\/title>/)
  assert.match(html, /No completed windows yet\./)
  assert.match(html, /75% of completed/)
})

test('buildReport keeps attempts, completed browser windows, and provisional windows distinct', () => {
  const report = buildReport({
    counters: [
      { metric: 'pageview', placement: 'all', value: 120 },
      { metric: 'github_attempt', placement: 'hero', value: 30 },
      { metric: 'github_attempt', placement: 'header', value: 5 },
      { metric: 'download_attempt', placement: 'hero', value: 12 },
      { metric: 'opt_out', placement: 'all', value: 2 },
      { metric: 'cohorts_finalized', placement: 'all', value: 3 },
      { metric: 'dropped_write', placement: 'all', value: 1 },
    ],
    rollups: [
      { metric: 'unique_windows', dimension_name: 'all', dimension_value: 'all', value: 50 },
      { metric: 'unique_github', dimension_name: 'all', dimension_value: 'all', value: 20 },
      { metric: 'unique_download', dimension_name: 'all', dimension_value: 'all', value: 8 },
      { metric: 'unique_github', dimension_name: 'placement', dimension_value: 'hero', value: 18 },
      { metric: 'unique_windows', dimension_name: 'country', dimension_value: 'US', value: 50 },
    ],
    liveCompleted: [
      { metric: 'unique_windows', dimension_name: 'all', dimension_value: 'all', value: 10 },
      { metric: 'unique_github', dimension_name: 'all', dimension_value: 'all', value: 4 },
      { metric: 'unique_download', dimension_name: 'all', dimension_value: 'all', value: 2 },
      { metric: 'unique_windows', dimension_name: 'device', dimension_value: 'desktop', value: 10 },
      { metric: 'unique_windows', dimension_name: 'referrer', dimension_value: 'github.com', value: 4 },
    ],
    provisionalWindows: 6,
  }, 7)

  assert.equal(report.pageviews, 120)
  assert.equal(report.completedWindows, 60)
  assert.equal(report.uniqueGithubWindows, 24)
  assert.equal(report.githubConversion, 40)
  assert.equal(report.downloadConversion, 16.67)
  assert.equal(report.provisionalWindows, 6)
  assert.equal(report.githubAttempts, 35)
  assert.equal(report.optOuts, 2)
  assert.equal(report.cleanupRuns, 3)
  assert.equal(report.droppedWrites, 1)
  assert.equal(report.placements.github.hero, 18)
  assert.equal(report.dimensions.country.US, 50)
  assert.equal(report.dimensions.device.desktop, 10)
  assert.equal(report.dimensions.referrer['github.com'], 4)
})

test('formatCsv quotes operator-facing labels safely', () => {
  const csv = formatCsv({
    days: 7,
    pageviews: 1,
    completedWindows: 1,
    provisionalWindows: 0,
    githubAttempts: 1,
    uniqueGithubWindows: 1,
    githubConversion: 100,
    downloadAttempts: 0,
    uniqueDownloadWindows: 0,
    downloadConversion: 0,
    optOuts: 0,
    droppedWrites: 0,
    cleanupRuns: 0,
    placements: { github: {}, download: {} },
    dimensions: { country: {}, device: {}, referrer: {} },
  })
  assert.match(csv, /^metric,value$/m)
  assert.match(csv, /"Completed 24-hour browser windows",1/)
})

test('loadData keeps live aggregation queries within the D1 compound-select limit', async () => {
  assert.equal(typeof reportModule.loadData, 'function')

  const queries = []
  const query = async (sql) => {
    queries.push(sql)
    const selectTerms = sql.match(/\bSELECT\b/gi)?.length ?? 0
    if (selectTerms > 3) throw new Error('too many terms in compound SELECT')
    if (sql.includes("'unique_windows' AS metric, 'all'")) {
      return [{ metric: 'unique_windows', dimension_name: 'all', dimension_value: 'all', value: 4 }]
    }
    if (sql.includes("'unique_windows', 'country'")) {
      return [{ metric: 'unique_windows', dimension_name: 'country', dimension_value: 'US', value: 4 }]
    }
    if (sql.includes('expires_at >')) return [{ value: 2 }]
    if (sql.includes('SELECT day, metric')) return [{ day: '2026-09-01', metric: 'pageview', value: 3 }]
    return []
  }

  const data = await reportModule.loadData(7, query)

  assert.equal(queries.length, 6)
  assert.deepEqual(data.daily, [{ day: '2026-09-01', metric: 'pageview', value: 3 }])
  assert.deepEqual(data.liveCompleted, [
    { metric: 'unique_windows', dimension_name: 'all', dimension_value: 'all', value: 4 },
    { metric: 'unique_windows', dimension_name: 'country', dimension_value: 'US', value: 4 },
  ])
  assert.equal(data.provisionalWindows, 2)
})

test('update totals include today but version shares use the last complete UTC day', () => {
  const today = new Date('2026-09-04T15:00:00Z')
  const report = buildReport({
    counters: [
      { metric: 'update_check', placement: '1.0.0', value: 24 },
      { metric: 'update_check', placement: '1.0.1', value: 12 },
      { metric: 'pageview', placement: 'all', value: 3 },
    ],
    rollups: [],
    liveCompleted: [],
    provisionalWindows: 0,
    daily: [
      { day: '2026-09-03', metric: 'update_check', placement: '1.0.0', value: 20 },
      { day: '2026-09-03', metric: 'update_check', placement: '1.0.1', value: 1 },
      { day: '2026-09-04', metric: 'update_check', placement: '1.0.0', value: 4 },
      { day: '2026-09-04', metric: 'update_check', placement: '1.0.1', value: 11 },
      { day: '2026-09-04', metric: 'pageview', placement: 'all', value: 3 },
    ],
  }, 7, today)

  assert.equal(report.updateChecks, 36)
  assert.equal(report.versionsDay, '2026-09-03')
  assert.deepEqual(report.versions, { '1.0.0': 20, '1.0.1': 1 })
  assert.deepEqual(report.versionShares, { '1.0.0': 95.24, '1.0.1': 4.76 })
  assert.equal(report.checksPerDay, null)
  assert.equal(report.daysWithChecks, 1)
  assert.equal(report.daily[5].updates, 21)
  assert.equal(report.daily[6].updates, 15)
  assert.match(formatCsv(report), /"App update checks",36/)
  assert.match(formatCsv(report), /"Check share \(%\) on 2026-09-03 UTC from 1\.0\.1",4\.76/)
  assert.match(formatTable(report), /Checks on 2026-09-03 UTC from 1\.0\.1\s+1\n/)
  assert.match(formatTable(report), /7 complete UTC days\)\s+unavailable/)
  assert.match(formatHtml(report), /Update checks by version on 2026-09-03 UTC/)
  assert.match(formatHtml(report), /95\.24%/)
  assert.match(formatHtml(report), /1 of 7 complete UTC days/)
  for (const output of [formatTable(report), formatHtml(report)]) {
    assert.match(output, /users or installs/)
    assert.match(output, /repeat/i)
    assert.match(output, /offline/i)
    assert.match(output, /disabled/i)
  }
})

test('the 7-day report reads one extra day for the average without changing totals or charts', async () => {
  // Local New Year's Eve has already crossed midnight UTC.
  const now = new Date('2026-12-31T18:01:00-06:00')
  const data = await reportModule.loadData(7, async (sql) => {
    if (sql.includes('SELECT day, metric')) {
      assert.match(sql, /day >= '2026-12-25'/)
      return dayRange(8, now).map((day, index) => ({
        day, metric: 'update_check', placement: '1.0.7', value: index === 7 ? 500 : 1 + index,
      }))
    }
    if (sql.includes('FROM daily_counters')) {
      assert.match(sql, /day >= '2026-12-26'/)
      return [{ metric: 'update_check', value: 527 }]
    }
    return []
  }, now)
  const report = buildReport(data, 7, now)
  assert.equal(report.updateChecks, 527)
  assert.equal(report.daily.length, 7)
  assert.equal(report.daily[0].day, '2026-12-26')
  assert.equal(report.checksPerDay, 4)
  assert.equal(report.daysWithChecks, 7)
  assert.equal(report.versionsDay, '2026-12-31')
  assert.match(formatCsv(report), /"Checks per day \(7 complete UTC days\)",4/)
  assert.match(formatHtml(report), /7 complete UTC days/)
})

test('the 30-day report uses only the most recent week and does not substitute an older day', () => {
  const now = new Date('2026-09-04T15:00:00Z')
  const data = {
    counters: [], liveCompleted: [], rollups: [], provisionalWindows: 0,
    daily: dayRange(30, now).map((day, index) => ({
      day, metric: 'update_check', placement: '1.0.7', value: index < 22 ? 500 : 10,
    })),
  }
  data.daily.push({ day: '2026-09-03', metric: 'update_check', placement: 'other', value: '2' })
  const report = buildReport(data, 30, now)
  assert.equal(report.checksPerDay, 10.29)
  assert.deepEqual(report.versionShares, { '1.0.7': 83.33, other: 16.67 })

  data.daily = data.daily.filter(({ day }) => day !== '2026-09-03')
  data.daily.push({ day: '2026-09-03', metric: 'pageview', value: 15 })
  const missing = buildReport(data, 30, now)
  assert.equal(missing.daysWithChecks, 6)
  assert.equal(missing.checksPerDay, null)
  assert.equal(missing.versionsDay, null)
  assert.deepEqual(missing.versionShares, {})
  assert.match(formatHtml(missing), /No checks recorded for the last complete UTC day/)
  assert.doesNotMatch(formatCsv(missing), /NaN|undefined|null/)
})

test('a report with no update checks yet says so instead of borrowing the windows copy', () => {
  const report = buildReport({ counters: [], rollups: [], liveCompleted: [], provisionalWindows: 0, daily: [] }, 7, new Date('2026-09-04T15:00:00Z'))
  assert.equal(report.versionsDay, null)
  assert.deepEqual(report.versions, {})
  assert.match(formatHtml(report), /No checks recorded for the last complete UTC day/)
  assert.equal(report.daysWithChecks, 0)
  assert.equal(report.checksPerDay, null)
})
