import { useEffect, useRef, useState } from 'react'
import { brew, githubStarLabel, hero } from '../content/copy'
import { HeroBackdropSwirl } from './HeroBackdropSwirl'
import { HeroComposition } from './HeroComposition'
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
      <div className="hero-release" data-web-only="">
        <strong className="hero-release-badge">{hero.release}</strong>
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
          <div className="hero-actions">
            <a className="hero-cta" href="/download?placement=hero">
              <svg aria-hidden="true" width="21" height="21" viewBox="0 0 24 24" fill="none"
                stroke="currentColor" strokeWidth="1.9" strokeLinecap="round" strokeLinejoin="round">
                <path d="M12 3v12m-5-5 5 5 5-5M4 15v4a2 2 0 0 0 2 2h12a2 2 0 0 0 2-2v-4" />
              </svg>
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
        </div>
        <div className="hero-stage">
          <HeroComposition />
        </div>
      </div>
    </section>
  )
}
