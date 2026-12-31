import { useState } from 'react'
import { controlsFilm, desktop } from '../content/assets'
import { controls } from '../content/copy'
import { DemoPlayer } from './DemoPlayer'
import './DeepSections.css'
import './DisplayDemos.css'
import './SectionControls.css'

type MediaKey = typeof controls.keys[number]['key']

function KeySymbol({ code }: { code: MediaKey }) {
  return (
    <svg viewBox="0 0 24 24" fill="none" stroke="currentColor" strokeWidth="1.5" strokeLinecap="round" strokeLinejoin="round">
      {code === 'F1' || code === 'F2' ? (
        <g transform={code === 'F1' ? 'translate(3 3) scale(.75)' : undefined}>
          <circle cx="12" cy="12" r="4.9" />
          <path d="M12 1.4v2.8m0 15.6v2.8M1.4 12h2.8m15.6 0h2.8M4.5 4.5l2 2m11 11 2 2m0-15-2 2m-11 11-2 2" />
        </g>
      ) : (
        <g transform={code === 'F12' ? undefined : 'translate(2 0)'}>
          <path d="M2 9h3.6L11 4.5v15L5.6 15H2Z" />
          {code === 'F10' ? <path d="m14.5 10 4 4m0-4-4 4" /> : <path d="M14.3 9a5 5 0 0 1 0 6" />}
          {code === 'F12' && <path d="M17 6.5a8.5 8.5 0 0 1 0 11M19.7 4a12 12 0 0 1 0 16" />}
        </g>
      )}
    </svg>
  )
}

// A local illustration only. Keep the macOS media keys and audio output
// entirely under the visitor's control.
function KeyPreview() {
  const [light, setLight] = useState(12)
  const [volume, setVolume] = useState(8)
  const [muted, setMuted] = useState(false)
  const [active, setActive] = useState<'brightness' | 'volume' | null>(null)

  function press(key: MediaKey) {
    const brightness = key === 'F1' || key === 'F2'
    setActive(brightness ? 'brightness' : 'volume')
    if (brightness) {
      setLight(n => key === 'F1' ? Math.max(0, n - 1) : Math.min(16, n + 1))
    } else if (key === 'F10') {
      // Candela restores one step when unmuting from zero.
      if (muted && volume === 0) setVolume(1)
      setMuted(!muted)
    } else {
      const next = key === 'F11' ? Math.max(0, volume - 1) : Math.min(16, volume + 1)
      setVolume(next)
      setMuted(next === 0)
    }
  }

  // Two rows of native Sequoia-style indicators rendered by Candela's
  // BoxHUDRenderer. Column zero in the volume row is the muted speaker.
  const showVolume = active === 'volume'
  const level = showVolume ? (muted ? 0 : volume) : light
  const reading = showVolume && level === 0 ? 'Muted' :
    (showVolume ? 'Volume ' : 'Brightness ') + Math.round(level * 100 / 16) + '%'

  return (
    <figure className="key-preview" aria-label={controls.example} data-web-only="">
      <div className="size-monitor" aria-hidden="true">
        <img {...desktop.panel} alt="" loading="lazy" />
        <div className="size-glass">
          <img {...desktop.wallpaper} alt="" loading="lazy" />
          <div className="screen-shade" style={{ opacity: .88 * (1 - light / 16) }} />
          <div className="key-indicator">
            <img width="3196" height="376" alt="" loading="lazy" src={desktop.indicators}
              style={{ left: -100 * level + '%', top: showVolume ? '-100%' : 0 }} />
          </div>
        </div>
      </div>
      <figcaption>
        <div className="media-keys" role="group" aria-label="Preview brightness and volume keys">
          {controls.keys.map(({ key, label }) => (
            <button key={key} type="button" onClick={() => press(key)}
              aria-label={key + ' ' + label} aria-pressed={key === 'F10' ? muted : undefined} title={label}>
              <span aria-hidden="true"><KeySymbol code={key} /><small>{key}</small></span>
            </button>
          ))}
        </div>
        <output className="key-hint">{active ? reading : controls.hint}</output>
      </figcaption>
    </figure>
  )
}

export function SectionControls() {
  return (
    <section id="controls" className="deep display-demo controls" aria-labelledby="controls-heading">
      <div className="display-demo-inner">
        <div className="display-demo-copy">
          <h2 id="controls-heading" className="deep-h2">{controls.heading} <span>{controls.accent}</span></h2>
          <p>{controls.lead}</p>
          <div className="film-actions">
            <DemoPlayer demo={controlsFilm} filmLabel={controls.play} />
            <a href="/docs/everyday-controls/">{controls.link} <span aria-hidden="true">↗</span></a>
          </div>
        </div>
        <KeyPreview />
      </div>
    </section>
  )
}
