import { useEffect, useRef, useState } from 'react'
import { oledStory as story } from '../content/copy'
import historyMap from '../assets/oled/history.webp'
import desk from '../assets/oled/desk.webp'
import map from '../assets/oled/exposure.webp'
import dim from '../assets/oled/dim.webp'
import restore from '../assets/oled/restore.webp'
import gridIdle from '../assets/oled/grid-idle.mp4'
import dimIdle from '../assets/oled/dim-idle.mp4'
import restoreIdle from '../assets/oled/restore-idle.mp4'
import sequence from '../assets/oled/exposure.mp4'
import film from '../assets/oled/film.mp4'
import './DeepSections.css'
import './OledStory.css'

// Each chapter ends where the next begins. Keep the same video and
// framing all the way into the Health screen recording.
const scenes = [
  { start: 0, end: 5.067, still: map, orbit: gridIdle },
  { start: 5.067, end: 11.333, still: dim, orbit: dimIdle },
  { start: 11.333, end: 13.9, still: restore, orbit: restoreIdle },
  { start: 13.9, end: 28.9, still: historyMap, orbit: null },
]

type Status = 'ready' | 'playing' | 'paused' | 'idle' | 'idle-paused' | 'done'

export function SectionProtection() {
  const [scene, setScene] = useState(0)
  const [turningTo, setTurningTo] = useState<number | null>(null)
  const selected = turningTo ?? scene
  const [showFilm, setShowFilm] = useState(false)
  const [status, setStatus] = useState<Status>('ready')
  const [hasFrame, setHasFrame] = useState(false)
  const [reduced, setReduced] = useState(false)
  const animation = useRef<HTMLVideoElement>(null)
  const orbit = useRef<HTMLVideoElement>(null)
  const [inView, setInView] = useState(false)
  const idling = status === 'idle' || status === 'idle-paused'
  const moving = status === 'playing' || status === 'idle'
  const paused = status === 'paused' || status === 'idle-paused'
  const runIdle = status === 'idle' && inView && !showFilm && !reduced
  const full = useRef<HTMLVideoElement>(null)
  const launch = useRef<HTMLAnchorElement>(null)
  const close = useRef<HTMLButtonElement>(null)
  const outgoing = useRef<HTMLCanvasElement>(null)

  useEffect(() => {
    const el = animation.current
    if (!el || showFilm) return
    const media = matchMedia('(prefers-reduced-motion: reduce)')
    const { start, end, orbit: src } = scenes[scene]
    const loop = orbit.current
    let visible = false
    let disposed = false
    let frame = 0
    let done = false
    let started = false
    let interrupted = false
    // Only fetch the selected ending, near the end of its first playback.
    const prepare = () => {
      if (loop && src && !loop.hasAttribute('src') && visible && !media.matches && !document.hidden) {
        loop.preload = 'auto'
        loop.src = src
      }
    }
    const finish = () => {
      done = true
      el.pause()
      cancelAnimationFrame(frame)
      prepare()
      setStatus('idle')
    }
    const check = () => {
      if (disposed || done || el.paused) return
      if (el.currentTime >= end - 1.1) prepare()
      if (el.currentTime >= end) finish()
      else frame = requestAnimationFrame(check)
    }
    const reveal = () => {
      if (el.paused) return
      done = false
      setHasFrame(true)
      setStatus('playing')
      cancelAnimationFrame(frame)
      frame = requestAnimationFrame(check)
    }
    const pause = () => {
      cancelAnimationFrame(frame)
      if (!done && el.paused && !el.ended) setStatus('paused')
    }
    const update = () => {
      setReduced(media.matches)
      setInView(visible && !document.hidden)
      if (media.matches || !visible || document.hidden) {
        if (!el.paused) {
          // Replay may still be seeking before the first playing event.
          done = false
          interrupted = true
          el.pause()
        }
        return
      }
      if (done || (started && !interrupted)) return
      // No seek or poster swap between adjacent chapters.
      if (!started && Math.abs(el.currentTime - start) > .08) el.currentTime = start
      interrupted = false
      started = true
      el.muted = true
      el.play().catch(() => {
        if (!disposed && !interrupted) { setStatus('done'); setHasFrame(false) }
      })
    }
    el.addEventListener('playing', reveal)
    el.addEventListener('ended', finish)
    el.addEventListener('pause', pause)
    const observer = new IntersectionObserver(entries => {
      visible = entries[entries.length - 1].intersectionRatio >= .48
      update()
    }, { threshold: [0, .48] })
    observer.observe(el)
    media.addEventListener('change', update)
    document.addEventListener('visibilitychange', update)
    update()
    return () => {
      disposed = true
      cancelAnimationFrame(frame)
      observer.disconnect()
      document.removeEventListener('visibilitychange', update)
      media.removeEventListener('change', update)
      el.removeEventListener('playing', reveal)
      el.removeEventListener('ended', finish)
      el.removeEventListener('pause', pause)
      if (!el.paused) el.pause()
      if (loop && !loop.paused) loop.pause()
    }
  }, [scene, showFilm])

  // The chapter video stays at the exact cut. Let the browser loop a
  // silent camera move without a per-frame JavaScript callback.
  useEffect(() => {
    const loop = orbit.current
    if (!loop || !scenes[scene].orbit) return
    if (!runIdle) {
      if (!loop.paused) loop.pause()
      return
    }
    let disposed = false
    loop.play().catch(() => {
      if (!disposed) setStatus('done')
    })
    return () => { disposed = true; loop.pause() }
  }, [runIdle, scene])

  // Each orbit is symmetrical. For the next chapter, use the matching
  // view on the way back and play through to the cut. This preserves
  // parallax even on the raised tiles, with no extra transition download.
  useEffect(() => {
    if (turningTo === null) return
    const loop = orbit.current
    const advance = () => {
      setStatus('ready')
      setScene(turningTo)
      setTurningTo(null)
    }
    if (!loop || !runIdle) {
      advance()
      return
    }
    const remaining = Math.min(loop.currentTime, loop.duration - loop.currentTime)
    try {
      loop.playbackRate = Math.min(14, Math.max(1, remaining / .32))
      if (loop.currentTime < loop.duration / 2) loop.currentTime = loop.duration - remaining
    } catch {
      // A browser can reject a playback rate outside its supported range.
      advance()
      return
    }
    loop.loop = false
    loop.addEventListener('ended', advance)
    // Bound the wait if a browser limits playback speed or stalls on seek.
    const timeout = window.setTimeout(advance, 500)
    return () => {
      window.clearTimeout(timeout)
      loop.removeEventListener('ended', advance)
      loop.playbackRate = 1
      loop.loop = true
    }
  }, [turningTo, runIdle])

  function resetOrbit() {
    const loop = orbit.current
    if (!loop) return
    loop.pause()
    delete loop.dataset.visible
    if (loop.readyState >= 1) loop.currentTime = 0
  }

  function toggle() {
    if (idling) {
      setTurningTo(null)
      setStatus(status === 'idle' ? 'idle-paused' : 'idle')
      return
    }
    const el = animation.current
    if (!el) return
    if (!el.paused) el.pause()
    else playChapter(status !== 'paused')
  }
  function playChapter(restart: boolean) {
    const el = animation.current
    if (!el) return
    if (restart) {
      resetOrbit()
      el.currentTime = scenes[scene].start
    }
    el.play().catch(error => {
      if (error.name !== 'AbortError') { setHasFrame(false); setStatus('done') }
    })
  }
  function select(i: number) {
    if (i === turningTo) return
    if (i === scene && !idling && status !== 'done') return
    // Only capture when leaving an orbit or skipping across chapters.
    const el = animation.current
    const loop = orbit.current
    const fromOrbit = idling && loop?.hasAttribute('data-visible') && loop.readyState >= 2
    if (fromOrbit && loop && !reduced && i === scene + 1 && Number.isFinite(loop.duration)) {
      const distance = Math.min(loop.currentTime, loop.duration - loop.currentTime)
      if (distance > .35) {
        setStatus('idle')
        setTurningTo(i)
        return
      }
    }
    setTurningTo(null)
    const source = fromOrbit ? loop : el
    const layer = outgoing.current
    layer?.getAnimations?.().forEach(a => {
      a.onfinish = null
      a.cancel()
    })
    if (layer?.width) layer.width = 0
    const previousTransform = el && idling && !scenes[scene].orbit ? getComputedStyle(el).transform : 'none'
    el?.getAnimations?.().forEach(a => a.cancel())
    if (!reduced && hasFrame && el && layer && source && source.readyState >= 2 &&
        Math.abs(el.currentTime - scenes[i].start) > .08) {
      layer.width = source.videoWidth
      layer.height = source.videoHeight
      layer.getContext('2d')?.drawImage(source, 0, 0)
      const returning = scene === 3 && i !== scene && el.currentTime >= scenes[3].start + .75
      const timing = { duration: returning ? 650 : 280, easing: 'cubic-bezier(.42, 0, .25, 1)' }
      if (returning) {
        // Bring the desktop back into focus behind the receding window.
        el.animate([
          { opacity: 0, transform: 'scale(.92)', filter: 'blur(5px)' },
          { opacity: .28, offset: .55 },
          { opacity: 1, transform: 'none', filter: 'none' },
        ], timing)
      }
      const fade = layer.animate(returning ? [
        { opacity: 1, transform: previousTransform },
        { opacity: .98, offset: .5 },
        { opacity: 0, transform: 'translateY(-10%) scale(.51)' },
      ] : [{ opacity: 1 }, { opacity: 0 }], timing)
      fade.onfinish = () => { layer.width = 0 }
    }
    setStatus('ready')
    if (i === scene) playChapter(true)
    else setScene(i)
  }
  function endFilm() {
    full.current?.pause()
    resetOrbit()
    setShowFilm(false)
    setStatus('ready')
    setHasFrame(false)
    requestAnimationFrame(() => launch.current?.focus({ preventScroll: true }))
  }
  useEffect(() => {
    if (!showFilm) return
    const escape = (e: KeyboardEvent) => {
      if (e.key === 'Escape' && !document.fullscreenElement) endFilm()
    }
    document.addEventListener('keydown', escape)
    close.current?.focus({ preventScroll: true })
    full.current?.scrollIntoView({ block: 'center' })
    return () => document.removeEventListener('keydown', escape)
  }, [showFilm])

  const showFrame = hasFrame && !reduced
  return (
    <section id="protection" className="deep protection" aria-labelledby="oled-heading">
      <div className="oled-composition" hidden={showFilm}>
        <div className="oled-description">
          <h2 id="oled-heading" className="deep-h2">{story.heading} <span>{story.accent}</span></h2>
          <div className="oled-captions" aria-live="polite">
            {story.scenes.map((item, i) => <p key={item.label} aria-hidden={selected !== i}>{item.description}</p>)}
          </div>
          <div className="oled-actions">
            <a ref={launch} className="oled-play" href={film} onClick={event => {
              if (event.metaKey || event.ctrlKey || event.shiftKey || event.altKey) return
              event.preventDefault()
              setShowFilm(true)
              if (full.current) {
                full.current.currentTime = 0
                full.current.play().catch(() => {})
              }
            }}>
              <svg aria-hidden="true" viewBox="0 0 24 24" width="21" height="21">
                <circle cx="12" cy="12" r="10.7" fill="none" stroke="currentColor" strokeWidth="1.35"/>
                <path d="M9.5 7.7 16.5 12l-7 4.3Z" fill="currentColor"/>
              </svg>
              {story.play} <span>{story.duration}</span>
            </a>
            <a href="/docs/oled-care/">{story.guide} <span aria-hidden="true">↗</span></a>
          </div>
        </div>
        <figure className="oled-figure">
          <div className="oled-scene">
            <img data-covered={showFrame || undefined} width="1248" height="702" loading="lazy" src={!reduced && !scene && status === 'ready' ? desk : scenes[scene].still}
              alt={story.scenes[scene].alt} />
            <video ref={animation} aria-hidden="true" data-visible={showFrame || undefined}
              data-floating={idling && !scenes[scene].orbit && !reduced ? (runIdle ? 'running' : 'paused') : undefined}
              src={sequence} muted playsInline preload="none" width="1248" height="702" />
            {scenes[scene].orbit && <video key={scene} ref={orbit} className="oled-orbit" aria-hidden="true"
              muted loop playsInline preload="none" width="1248" height="702"
              onPlaying={event => { event.currentTarget.dataset.visible = '' }}
              hidden={!showFrame || !idling} />}
            <canvas ref={outgoing} width="0" height="0" aria-hidden="true" />
          </div>
          <figcaption className="oled-switch">
            {!reduced && <button type="button" className="oled-motion" onClick={toggle}
              aria-label={moving ? story.pause : paused ? story.resume : story.replay}>
              <svg width="17" height="17" viewBox="0 0 24 24" aria-hidden="true" fill="currentColor">
                {moving ? <path d="M6 4h4v16H6zm8 0h4v16h-4z"/> :
                  paused ? <path d="M6.5 4 20 12 6.5 20Z"/> :
                  <path d="M20 10a8.1 8.1 0 1 0-2 7M20 4v6h-6" fill="none" stroke="currentColor" strokeWidth="1.9" strokeLinecap="round" strokeLinejoin="round"/>}
              </svg>
            </button>}
            {story.scenes.map(({label},i) =>
              <button type="button" key={label} aria-pressed={i === selected} title={i === scene && turningTo === null && idling ? story.replay : undefined} onClick={() => select(i)}>{label}</button>)}
          </figcaption>
        </figure>
      </div>
      <div className="oled-film" hidden={!showFilm}>
        <video ref={full} controls playsInline preload="none" src={film} aria-label={story.heading} onEnded={endFilm} />
        <button type="button" ref={close} aria-label={story.close} onClick={endFilm}>
          <svg width="19" height="19" viewBox="0 0 24 24" aria-hidden="true">
            <path d="M6 6 18 18M6 18 18 6" stroke="currentColor" strokeWidth="1.7" strokeLinecap="round"/>
          </svg>
        </button>
      </div>
    </section>
  )
}
