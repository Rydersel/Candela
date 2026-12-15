import { recordEvent, requestCountry } from './lib/events'
import { readAnalyticsPreference, reduceDeviceCategory } from './lib/measurement'
import { actionMeasurement, isEligibleNavigation, redirect } from './lib/request'
import { latestArchiveUrl } from './lib/release'
import { externalPlacements, parsePlacement, type FunctionContext } from './lib/runtime'
import { recordAction } from './lib/store'

export const onRequestGet = async (context: FunctionContext) => {
  const placement = parsePlacement(new URL(context.request.url).searchParams.get('placement'))
  const eligible = placement && isEligibleNavigation(context.request, { allowCrossSite: externalPlacements.has(placement) })
  if (placement && eligible && readAnalyticsPreference(context.request) !== 'off') {
    recordEvent(context.env, {
      metric: 'download_attempt',
      placement,
      countryCode: requestCountry(context.request),
      deviceCategory: reduceDeviceCategory(context.request.headers.get('user-agent')),
    })
    try {
      await recordAction(context.env.ANALYTICS_DB, {
        action: 'download',
        placement,
        at: Date.now(),
        measurement: await actionMeasurement(context.request, context.env),
      })
    } catch {
      // Download access is never coupled to analytics availability.
    }
  }
  return redirect(await latestArchiveUrl(context.env.ASSETS, context.request.url))
}

// Link checkers and release checks probe with HEAD; a probe is not a download,
// so it gets the redirect without an event.
export const onRequestHead = async (context: FunctionContext) =>
  redirect(await latestArchiveUrl(context.env.ASSETS, context.request.url))
