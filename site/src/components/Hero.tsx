import { useEffect, useRef, useState } from 'react'
import { brew, githubStarLabel, hero } from '../content/copy'
import { HeroBackdropSwirl } from './HeroBackdropSwirl'
import { HeroComposition } from './HeroComposition'
import candelaMark from '../assets/candela-c.svg'
import './Hero.css'

// The quiet alternate install route under the CTAs. It reads as a measured
// install rail rather than a competing CTA or a miniature terminal window.
function BrewInstall() {
  const [copyState, setCopyState] = useState<'idle' | 'copied' | 'failed'>('idle')
  const timer = useRef(0)

  useEffect(() => () => window.clearTimeout(timer.current), [])

  const copy = () => {
    const write = navigator.clipboard?.writeText(brew.cmd)
    if (!write) {
      setCopyState('failed')
      window.clearTimeout(timer.current)
      timer.current = window.setTimeout(() => setCopyState('idle'), 2500)
      return
    }

    write
      .then(() => {
        setCopyState('copied')
        window.clearTimeout(timer.current)
        timer.current = window.setTimeout(() => setCopyState('idle'), 2000)
      })
      .catch(() => {
        setCopyState('failed')
        window.clearTimeout(timer.current)
        timer.current = window.setTimeout(() => setCopyState('idle'), 2500)
      })
  }

  const feedback = copyState === 'copied' ? brew.copied : copyState === 'failed' ? brew.failed : brew.hint

  return (
    <button
      type="button"
      className="hero-brew"
      data-state={copyState === 'idle' ? undefined : copyState}
      onClick={copy}
    >
      <span className="hero-brew-cmd">
        <span className="hero-brew-dollar" aria-hidden="true" />
        {brew.cmd}
      </span>
      <span className="sr-only">. {brew.copyLabel}</span>
      <span className="hero-brew-hint" aria-hidden="true" data-hint={feedback} />
      <span className="sr-only" role="status" aria-live="polite">
        {copyState === 'idle' ? '' : feedback}
      </span>
    </button>
  )
}

// First screen: the premise, the one-liner, the two actions, and the capture
// glowing out of the dark underneath them. The foss line rides with the CTA
// cluster, never below the fold and never footer-weight.
export function Hero() {
  return (
    <section id="top" className="hero">
      <HeroBackdropSwirl />
      <div className="hero-copy">
        <div className="hero-release" data-web-only="">
          <img className="hero-mark" src={candelaMark} alt="" width="44" height="46" />
          <strong>{hero.release}</strong>{' '}
          <a href="#profiles">{hero.profiles}</a>{' '}
          <a href="#automation">{hero.automation}</a>
        </div>
        <h1 className="hero-h1">{hero.h1}</h1>
        <p className="hero-sub">{hero.sub}</p>
        <div className="hero-actions">
          <a className="hero-cta" href="/download?placement=hero">
            {hero.ctaPrimary}
          </a>{' '}
          <a className="hero-quiet" href="/github?placement=hero">
            <svg aria-hidden="true" width="18" height="18" viewBox="0 0 24 24" fill="none" stroke="currentColor" strokeWidth="1.7" strokeLinejoin="round">
              <path d="m12 2 3 6.5 7 1-5 5 1.2 7L12 18l-6.2 3.5 1.2-7-5-5 7-1Z" />
            </svg>
            {githubStarLabel}
          </a>
        </div>
        <BrewInstall />
        <p className="hero-foss">{hero.foss}</p>
      </div>
      <div className="hero-stage">
        <HeroComposition />
      </div>
    </section>
  )
}
