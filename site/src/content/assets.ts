// Every image and video the page renders. Components import from here and
// build no paths of their own, so the capture session has one file to edit.
//
// The Automation screenshots show a local build running and after it exited.
// Health, Profiles and the menu bar are recordings of the same three-display
// setup. The saved checkup is a MAG 341C OLED report from August 2026.

import afterHours from '../assets/media/after-hours.mp4'
import automationActive from '../assets/captures/automation-active.webp'
import automationFinished from '../assets/captures/automation-finished.webp'
import healthFlowPoster from '../assets/captures/health-flow-poster-1280.webp'
import healthFlowPoster960 from '../assets/captures/health-flow-poster-960.webp'
import healthFlowPoster640 from '../assets/captures/health-flow-poster-640.webp'
import healthFlowPoster480 from '../assets/captures/health-flow-poster-480.webp'
import setupFlowPoster from '../assets/captures/setup-flow-poster.webp'
import profileFlowPoster from '../assets/captures/profile-flow-poster.webp'
import profileFlowVideo from '../assets/media/profile-flow.mp4'
import profileFlowVideoHevc from '../assets/media/profile-flow-hevc.mp4'
import panelFlowVideoHevc from '../assets/media/panel-flow-hevc.mp4'
import panelFlowPoster from '../assets/captures/panel-flow-poster.webp'
import checkupReportCapture from '../assets/captures/checkup-report-1280.webp'
import checkupReportCapture960 from '../assets/captures/checkup-report-960.webp'
import checkupReportCapture640 from '../assets/captures/checkup-report-640.webp'
import checkupReportCapture480 from '../assets/captures/checkup-report-480.webp'
import healthFlowVideo from '../assets/media/health-flow.mp4'
import healthFlowVideoHevc from '../assets/media/health-flow-hevc.mp4'
import setupFlowVideo from '../assets/media/setup-flow.mp4'
import setupFlowVideoHevc from '../assets/media/setup-flow-hevc.mp4'
import panelFlowVideo from '../assets/media/panel-flow.mp4'

export const keepAwakeDemo = {
  src: afterHours,
  title: 'Keep Awake with the lid closed',
  duration: '30s',
}

export type Asset = {
  kind: 'image' | 'video'
  src: string
  // Offer the smaller HEVC cut first.
  // Tagged hvc1, which is the one tag Safari accepts; browsers that cannot
  // decode HEVC fall through to src.
  srcHevc?: string
  poster?: string
  // Width candidates for the still (or the poster), with the slot's share of
  // the viewport, so the browser fetches the size it will paint.
  srcSet?: string
  posterSrcSet?: string
  sizes?: string
  width: number
  height: number
  alt: string
  // Set on an above-the-fold image that is the page's largest paint, which must
  // not wait for the lazy pass.
  eager?: boolean
  // Lets an above-the-fold video hold its poster through the first paint before
  // autoplay replaces it with a decoded frame. Omitted everywhere else.
  autoplayDelay?: number
  // The primary product tour starts with the page on desktop instead of
  // waiting for an intersection observation below the fold.
  autoplayOnDesktopLoad?: boolean
}

type AssetKey =
  | 'automationActive'
  | 'automationFinished'
  | 'healthFlow'
  | 'setupFlow'
  | 'panelFlow'
  | 'profileFlow'
  | 'checkupReport'

// A poster is what MediaFrame shows whenever the video is not playing, which
// under reduced motion is always, so a video without one renders as a blank
// box. Asset leaves poster optional because consumers read a single type; these
// two make the manifest itself refuse a video that has no poster.
type ImageAsset = Asset & { kind: 'image' }
type VideoAsset = Asset & { kind: 'video'; poster: string }

export const assets: Record<AssetKey, Asset> = {
  automationActive: {
    kind: 'image',
    src: automationActive,
    width: 2080,
    height: 1384,
    alt: 'Candela Automation shows Website build in Active sessions with its deadline and an End button.',
  },
  automationFinished: {
    kind: 'image',
    src: automationFinished,
    width: 2080,
    height: 1384,
    alt: 'Candela Automation shows Website build in Recent sessions. Its Keep Awake session stopped at 2:43 PM.',
  },
  healthFlow: {
    kind: 'video',
    src: healthFlowVideo,
    srcHevc: healthFlowVideoHevc,
    poster: healthFlowPoster,
    posterSrcSet: `${healthFlowPoster480} 480w, ${healthFlowPoster640} 640w, ${healthFlowPoster960} 960w, ${healthFlowPoster} 1280w`,
    sizes: '(min-width: 1200px) 640px, (min-width: 900px) 50vw, 100vw',
    width: 1920,
    height: 1080,
    alt: "From Health, the OLED heat map switches between exposure history and the current reading.",
  },
  setupFlow: {
    kind: 'video',
    src: setupFlowVideo,
    srcHevc: setupFlowVideoHevc,
    poster: setupFlowPoster,
    width: 1520,
    height: 1184,
    alt: "Candela's guided setup: it finds both connected displays, reports what each answers over DDC, asks about keyboard access, and flags the OLED for protection.",
  },
  panelFlow: {
    kind: 'video',
    src: panelFlowVideo,
    srcHevc: panelFlowVideoHevc,
    poster: panelFlowPoster,
    width: 1920,
    height: 1080,
    alt: "Candela’s menu bar shows a brightness adjustment, the Keep Display Awake timer and lid-closed option, and scaled resolutions for the ultrawide.",
  },
  profileFlow: {
    kind: 'video',
    src: profileFlowVideo,
    srcHevc: profileFlowVideoHevc,
    poster: profileFlowPoster,
    width: 1744,
    height: 1186,
    alt: 'The Evening profile dims the built-in display from 100% to 30%. Undo restores it without changing either external monitor.',
  },
  checkupReport: {
    kind: 'image',
    src: checkupReportCapture,
    srcSet: `${checkupReportCapture480} 480w, ${checkupReportCapture640} 640w, ${checkupReportCapture960} 960w, ${checkupReportCapture} 1280w`,
    sizes: '(min-width: 1200px) 640px, (min-width: 900px) 50vw, 100vw',
    width: 1280,
    height: 930,
    alt: 'A saved checkup report in Health shows the refresh rates Candela observed and the controls it could not check with HDR on.',
  },
} satisfies Record<AssetKey, ImageAsset | VideoAsset>
