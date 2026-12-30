// Every image and video the page renders. Components import from here and
// build no paths of their own, so the capture session has one file to edit.
//
// The stills and silent transitions share the same crop of After Hours.
// Health, Profiles and the menu bar are recordings of the same three-display
// setup. The type samples use one raster strip and one vector drawing. The
// Checkup illustration shows one failed RGB triplet under a loupe.

import afterHours from '../assets/media/after-hours.mp4'
import lidMotion from '../assets/after-hours/lid.mp4'
import running from '../assets/after-hours/open.webp'
import closed from '../assets/after-hours/closed.webp'
import done from '../assets/after-hours/done.webp'
import healthFlowPoster from '../assets/captures/health-flow-poster-1280.webp'
import healthFlowPoster960 from '../assets/captures/health-flow-poster-960.webp'
import healthFlowPoster640 from '../assets/captures/health-flow-poster-640.webp'
import healthFlowPoster480 from '../assets/captures/health-flow-poster-480.webp'
import desk from '../assets/setup/desk.webp'
import profileFlowPoster from '../assets/captures/profile-flow-poster.webp'
import profileFlowVideo from '../assets/media/profile-flow.mp4'
import profileFlowVideoHevc from '../assets/media/profile-flow-hevc.mp4'
import panelFlowVideoHevc from '../assets/media/panel-flow-hevc.mp4'
import panelFlowPoster from '../assets/captures/panel-flow-poster.webp'
import healthFlowVideo from '../assets/media/health-flow.mp4'
import healthFlowVideoHevc from '../assets/media/health-flow-hevc.mp4'
import setupFlowVideo from '../assets/setup/walkthrough-inline.mp4'
import welcome from '../assets/setup/welcome.webp'
import detected from '../assets/setup/detected.webp'
import panelFlowVideo from '../assets/media/panel-flow.mp4'

import panel from '../assets/desktop/panel.webp'
import wallpaper from '../assets/desktop/golden-gate.webp'
import standard from '../assets/desktop/type-1x.png'
import hidpi from '../assets/desktop/type-hidpi.svg'
import lens from '../assets/checkup/lens.webp'
import white from '../assets/checkup/white.webp'
import red from '../assets/checkup/red.webp'
import green from '../assets/checkup/green.webp'
import blue from '../assets/checkup/blue.webp'

export const setupDesk = desk
export const setupDemo = { src: setupFlowVideo, opening: welcome, poster: detected }
export const desktop = { panel, wallpaper, standard, hidpi }
export const inspection = { lens, white, red, green, blue }

export const keepAwakeMotion = lidMotion
export const keepAwakeFrames = [running, closed, done] as const

export const keepAwakeDemo = {
  src: afterHours,
  title: 'Keep Awake with the lid closed',
  duration: '0:30',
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
  | 'healthFlow'
  | 'panelFlow'
  | 'profileFlow'

// A poster is what MediaFrame shows whenever the video is not playing, which
// under reduced motion is always, so a video without one renders as a blank
// box. Asset leaves poster optional because consumers read a single type; these
// two make the manifest itself refuse a video that has no poster.
type ImageAsset = Asset & { kind: 'image' }
type VideoAsset = Asset & { kind: 'video'; poster: string }

export const assets: Record<AssetKey, Asset> = {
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
} satisfies Record<AssetKey, ImageAsset | VideoAsset>
