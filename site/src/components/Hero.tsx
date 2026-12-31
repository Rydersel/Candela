import { useEffect, useRef, useState } from 'react'
import { overviewFilm } from '../content/assets'
import { brew, hero } from '../content/copy'
import { HeroBackdropSwirl } from './HeroBackdropSwirl'
import { DemoPlayer } from './DemoPlayer'
import { DownloadActions } from './DownloadActions'
import { HeroComposition } from './HeroComposition'
import './DeepSections.css'
import './Hero.css'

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
      <svg aria-hidden="true" width="19" height="19" viewBox="0 0 24 24" fill="none"
        stroke="currentColor" strokeWidth="1.7" strokeLinecap="round" strokeLinejoin="round">
        {copyState === 'copied' ? (
          <path d="m4 12 5 5L20 6" />
        ) : (
          <>
            <rect x="8" y="8" width="13" height="13" rx="3" />
            <path d="M15 5a3 3 0 0 0-3-2H6a3 3 0 0 0-3 3v6a3 3 0 0 0 2 3" />
          </>
        )}
      </svg>
      <span className="hero-brew-status" role="status" aria-live="polite">
        {copyState === 'idle' ? '' : feedback}
      </span>
    </button>
  )
}

export function Hero() {
  return (
    <section id="top" className="hero">
      <HeroBackdropSwirl />
      <div className="hero-release" role="group" aria-label={hero.release} data-web-only="">
        <strong>{hero.release}</strong>
        <a href="#profiles">{hero.profiles}</a>
        <a href="#automation">{hero.automation}</a>
      </div>
      <div className="hero-layout">
        <div className="hero-copy">
          <h1 className="hero-h1">
            {hero.headline[0]}{' '}
            <span>{hero.headline[1]}</span>
          </h1>
          <p className="hero-sub">{hero.sub}</p>
          <DownloadActions placement="hero" />
          <BrewInstall />
        </div>
        <figure className="hero-display">
          <div className="hero-stage">
            <HeroComposition />
          </div>
          <figcaption className="film-actions">
            <DemoPlayer id="overview" demo={overviewFilm} filmLabel={hero.watch} />
          </figcaption>
        </figure>
      </div>
    </section>
  )
}
