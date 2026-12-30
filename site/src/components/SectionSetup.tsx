import { useEffect, useRef, useState } from 'react'
import { setup } from '../content/copy'
import { setupDemo } from '../content/assets'
import { observeVideos } from '../guide-video'
import './DeepSections.css'
import './DisplayDemos.css'
import './MediaFrame.css'
import './Setup.css'

function SetupWalkthrough() {
  const player = useRef<HTMLVideoElement>(null)
  const pausedAt = useRef(0)
  const [state, setState] = useState<'ready' | 'playing' | 'paused' | 'ended'>('ready')
  useEffect(() => {
    if (player.current) return observeVideos([player.current], .5)
  }, [])

  function toggle() {
    const video = player.current
    if (!video) return
    if (video.paused) {
      if (state === 'ended' || video.ended) {
        pausedAt.current = 0
        video.currentTime = 0
      }
      void video.play().catch(() => setState('ready'))
    } else video.pause()
  }

  return (
    <div className="media-shell setup-walkthrough" data-playing={state !== 'ready' || undefined}>
      <picture>
        <source media="(prefers-reduced-motion: no-preference)" srcSet={setupDemo.opening} />
        <img className="media-poster" src={setupDemo.poster} alt={setup.alt}
          width={1216} height={896} loading="lazy" decoding="async" />
      </picture>
      <video className="media-video" ref={player} width={1216} height={896}
        src={setupDemo.src} aria-hidden="true" muted playsInline preload="none"
        onPlaying={() => setState('playing')}
        onPause={({ currentTarget: video }) => {
          pausedAt.current = video.currentTime
          setState(video.ended ? 'ended' : 'paused')
        }}
        onTimeUpdate={({ currentTarget: video }) => {
          // WebKit can rewind an offscreen video as it comes back into view,
          // even just after playing fires. Only Replay should restart setup.
          if (pausedAt.current > .1 && video.currentTime < .05 && !video.seeking) {
            video.currentTime = pausedAt.current
          }
          if (!video.paused && video.currentTime > pausedAt.current + .1) pausedAt.current = 0
        }}
        onEnded={() => setState('ended')}
        onError={() => setState('ready')} />
      <button className="media-toggle" type="button" onClick={toggle}
        aria-label={state === 'playing' ? setup.pause : state === 'ended' ? setup.replay : setup.play}
        data-paused={state !== 'playing' || undefined}>
        <svg width="16" height="16" viewBox="0 0 24 24" aria-hidden="true" fill="currentColor">
          {state === 'playing' ? <path d="M6 4h4v16H6zm8 0h4v16h-4z" /> :
            state === 'ended' ? <path d="M20 10a8.1 8.1 0 1 0-2 7M20 4v6h-6" fill="none" stroke="currentColor" strokeWidth="2" strokeLinecap="round" strokeLinejoin="round" /> :
            <path d="M6.5 4 20 12 6.5 20Z" />}
        </svg>
      </button>
    </div>
  )
}

export function SectionSetup() {
  return (
    <section id="setup" className="deep display-demo setup" aria-labelledby="setup-heading">
      <div className="display-demo-inner">
        <div className="display-demo-copy">
          <h2 className="deep-h2" id="setup-heading">{setup.heading} <span>{setup.accent}</span></h2>
          <p>{setup.lead}</p>
        </div>
        <SetupWalkthrough />
      </div>
    </section>
  )
}
