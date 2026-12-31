import { desktopDescription } from '../content/copy'
import displayWin from '../assets/captures/hero/display-1280.webp'
import displayWin960 from '../assets/captures/hero/display-960.webp'
import displayWin640 from '../assets/captures/hero/display-640.webp'
import displayWin384 from '../assets/captures/hero/display-384.webp'
import healthWin from '../assets/captures/hero/health-1280.webp'
import healthWin960 from '../assets/captures/hero/health-960.webp'
import healthWin640 from '../assets/captures/hero/health-640.webp'
import healthWin384 from '../assets/captures/hero/health-384.webp'
import heatmapWin from '../assets/captures/hero/heatmap-576.webp'
import heatmapWin432 from '../assets/captures/hero/heatmap-432.webp'
import heatmapWin288 from '../assets/captures/hero/heatmap-288.webp'
import menubarWin from '../assets/captures/hero/menubar-352.webp'
import menubarWin264 from '../assets/captures/hero/menubar-264.webp'
import menubarWin176 from '../assets/captures/hero/menubar-176.webp'
import sunriseBg from '../assets/captures/hero/sunrise-bg.webp'
import sunriseBg1800 from '../assets/captures/hero/sunrise-bg-1800.webp'
import sunriseBg1200 from '../assets/captures/hero/sunrise-bg-1200.webp'
import sunriseBg800 from '../assets/captures/hero/sunrise-bg-800.webp'
import chassis from '../assets/captures/hero/chassis.webp'
import chassis1610 from '../assets/captures/hero/chassis-1610.webp'
import chassis1380 from '../assets/captures/hero/chassis-1380.webp'
import chassis920 from '../assets/captures/hero/chassis-920.webp'
import './HeroComposition.css'

// Lay out the four production captures on the ultrawide panel. Width and
// position are in screen coordinates, so each image keeps its native shape.
const STAGE_MAX_PX = 760

const layers = [
  { key: 'display', srcSet: `${displayWin384} 384w, ${displayWin640} 640w, ${displayWin960} 960w, ${displayWin} 1280w`, src: displayWin, w: 1280, h: 930, left: 6.5, top: 6.2, width: 47.5, priority: true, alt: "A display's own page in Candela's settings: the MAG 341C OLED at 3440 by 1440, 60 Hz, enrolled in OLED Care, with its brightness and volume levels." },
  { key: 'health', srcSet: `${healthWin384} 384w, ${healthWin640} 640w, ${healthWin960} 960w, ${healthWin} 1280w`, src: healthWin, w: 1280, h: 930, left: 44.5, top: 29, width: 39.1, priority: false, alt: 'Health shows the OLED’s exposure map, panel hours and past checkups.' },
  { key: 'heatmap', srcSet: `${heatmapWin288} 288w, ${heatmapWin432} 432w, ${heatmapWin} 576w`, src: heatmapWin, w: 576, h: 584, left: 1.65, top: 48.5, width: 20.2, priority: false, alt: 'The Heat Map window for the MAG 341C OLED: where the display has been lit, hottest area 1.9 times the average.' },
  { key: 'menubar', srcSet: `${menubarWin176} 176w, ${menubarWin264} 264w, ${menubarWin} 352w`, src: menubarWin, w: 352, h: 814, left: 86.25, top: 2.75, width: 12.1, priority: false, alt: 'Profiles, brightness, volume, resolution and Keep Display Awake in the menu bar.' },
] as const

function slotSizes(widthPercent: number) {
  return `(min-width: 1600px) ${Math.round((STAGE_MAX_PX * widthPercent) / 100)}px, (min-width: 901px) ${widthPercent / 2}vw, ${widthPercent}vw`
}

export function HeroComposition() {
  return (
    <div className="hero-comp">
      <img className="hero-chassis" src={chassis} alt="" width="2300" height="1640" fetchPriority="high"
        srcSet={`${chassis920} 920w, ${chassis1380} 1380w, ${chassis1610} 1610w, ${chassis} 2300w`}
        sizes="(min-width: 1508px) 784px, (min-width: 1101px) 52vw, (min-width: 901px) 55vw, min(102vw, 753px)" />
      <div className="hero-glass" role="img" aria-label={desktopDescription}>
        <img
          className="hero-comp-bg"
          src={sunriseBg}
          srcSet={`${sunriseBg800} 800w, ${sunriseBg1200} 1200w, ${sunriseBg1800} 1800w, ${sunriseBg} 2400w`}
          sizes={`(min-width: 1600px) ${STAGE_MAX_PX}px, (min-width: 901px) 50vw, 100vw`}
          width={2400}
          height={1400}
          alt=""
          loading="eager"
          fetchPriority="high"
          decoding="async"
        />
        <span className="hero-comp-tint" aria-hidden="true" />
        {layers.map((l, i) => (
          // The slot owns the arrival animation so the image's own box stays
          // free of transforms.
          <span
            key={l.key}
            className={`hero-comp-slot hero-comp-slot-${l.key}`}
            style={{ left: `${l.left}%`, top: `${l.top}%`, width: `${l.width}%`, animationDelay: `${0.15 + i * 0.09}s` }}
          >
            <img
              className="hero-comp-win"
              src={l.src}
              srcSet={l.srcSet}
              sizes={slotSizes(l.width)}
              width={l.w}
              height={l.h}
              alt={l.alt}
              loading="eager"
              fetchPriority={l.priority ? 'high' : 'auto'}
              decoding="async"
            />
          </span>
        ))}
      </div>
    </div>
  )
}
