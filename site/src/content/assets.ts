// Every image and video the page renders. Components import from here and
// build no paths of their own, so the capture session has one file to edit.
//
// The stills and silent transitions share the same crop of After Hours.
// Health, Profiles and the menu bar are recordings of the same three-display
// setup. The type samples use one raster strip and one vector drawing. The
// Checkup illustration shows one failed RGB triplet under a loupe.

import overview from '../assets/media/candela-overview.mp4'
import overviewHevc from '../assets/media/candela-overview-hevc.mp4'
import afterHours from '../assets/media/after-hours.mp4'
import afterHoursHevc from '../assets/media/after-hours-hevc.mp4'
import lidMotion from '../assets/after-hours/lid.mp4'
import running from '../assets/after-hours/open.webp'
import closed from '../assets/after-hours/closed.webp'
import done from '../assets/after-hours/done.webp'
import desk from '../assets/setup/desk.webp'
import profileFlowPoster from '../assets/captures/profile-flow-poster.webp'
import profileFlowVideo from '../assets/media/profile-flow.mp4'
import profileFlowVideoHevc from '../assets/media/profile-flow-hevc.mp4'
import setupFlowVideo from '../assets/setup/walkthrough-inline.mp4'
import welcome from '../assets/setup/welcome.webp'
import detected from '../assets/setup/detected.webp'
import macKeys from '../assets/media/mac-keys.mp4'
import macKeysHevc from '../assets/media/mac-keys-hevc.mp4'

import indicators from '../assets/desktop/indicators.webp'
import panel from '../assets/desktop/panel.webp'
import panel1080 from '../assets/desktop/panel-1080.webp'
import panel1440 from '../assets/desktop/panel-1440.webp'
import wallpaper from '../assets/desktop/golden-gate.webp'
import wallpaper640 from '../assets/desktop/golden-gate-640.webp'
import wallpaper1024 from '../assets/desktop/golden-gate-1024.webp'
import standard from '../assets/desktop/type-1x.webp'
import hidpi from '../assets/desktop/type-hidpi.svg'
import lens from '../assets/checkup/lens.webp'
import white from '../assets/checkup/white.webp'
import red from '../assets/checkup/red.webp'
import green from '../assets/checkup/green.webp'
import blue from '../assets/checkup/blue.webp'

export const setupDesk = desk
export const setupDemo = { src: setupFlowVideo, opening: welcome, poster: detected }
// Both monitor previews share the same artwork. Lazy images can use their
// measured width, with a slot estimate for browsers without auto-sizing.
const monitorSizes = 'auto, (max-width: 820px) min(100vw, 544px), min(50vw, 620px)'
export const desktop = {
  panel: {
    src: panel, width: 2160, height: 1640, sizes: monitorSizes,
    srcSet: `${panel1080} 1080w, ${panel1440} 1440w, ${panel} 2160w`,
  },
  wallpaper: {
    src: wallpaper, width: 1536, height: 998, sizes: monitorSizes,
    srcSet: `${wallpaper640} 640w, ${wallpaper1024} 1024w, ${wallpaper} 1536w`,
  },
  standard, hidpi, indicators,
}
export const inspection = { lens, white, red, green, blue }

export const keepAwakeMotion = lidMotion
export const keepAwakeFrames = [running, closed, done] as const

export const overviewFilm = {
  src: overview,
  srcHevc: overviewHevc,
  title: 'Candela',
  duration: '1:26',
}

export const controlsFilm = {
  src: macKeys,
  srcHevc: macKeysHevc,
  title: 'Keyboard and menu bar controls',
  duration: '0:38',
}

export const keepAwakeDemo = {
  src: afterHours,
  srcHevc: afterHoursHevc,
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

type AssetKey = 'profileFlow'

// A poster is what MediaFrame shows whenever the video is not playing, which
// under reduced motion is always, so a video without one renders as a blank
// box. Asset leaves poster optional because consumers read a single type; these
// two make the manifest itself refuse a video that has no poster.
type ImageAsset = Asset & { kind: 'image' }
type VideoAsset = Asset & { kind: 'video'; poster: string }

export const assets: Record<AssetKey, Asset> = {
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
