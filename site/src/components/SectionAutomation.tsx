import { useEffect, useRef, useState } from 'react'
import { DemoPlayer } from './DemoPlayer'
import { keepAwakeDemo, keepAwakeFrames, keepAwakeMotion } from '../content/assets'
import { automation } from '../content/copy'
import './DeepSections.css'
import './SectionAutomation.css'

export function SectionAutomation() {
  const [scene, setScene] = useState(0)

  return (
    <section id="automation" className="deep automation" aria-labelledby="automation-title">
      <div className="automation-inner">
        <div className="automation-description">
          <h2 id="automation-title" className="deep-h2">
            {automation.heading} <span>{automation.accent}</span>
          </h2>
          <div className="automation-captions" aria-live="polite">
            {automation.scenes.map((item, i) => (
              <p key={item.label} aria-hidden={scene !== i}>
                {item.body.map(part => typeof part === 'string' ? part :
                  <a key={part.href} href={part.href}>{part.label}</a>
                )}
              </p>
            ))}
          </div>
          <div className="automation-actions">
            <DemoPlayer demo={keepAwakeDemo} filmLabel={automation.play} />
            <a href="/guides/keep-mac-awake-for-a-job/">{automation.guide} <span aria-hidden="true">↗</span></a>
          </div>
        </div>
        <figure className="automation-example" aria-label={automation.example}>
          <AutomationPreview scene={scene} />
          <figcaption data-web-only="">
            {automation.scenes.map((item, i) => (
              <button key={item.label} type="button" aria-pressed={scene === i}
                onClick={() => setScene(i)}>{item.label}</button>
            ))}
          </figcaption>
        </figure>
      </div>
    </section>
  )
}

// The silent clip follows After Hours, then retraces the same frames.
// Seeking to the matching frame on the other half reverses the hinge
// without requiring negative playback rates or a seek on every frame.
const fps = 30
const stops = [0, 121, 151]
const last = 2 * stops[stops.length - 1]

function AutomationPreview({ scene }: { scene: number }) {
  const player = useRef<HTMLVideoElement>(null)
  const position = useRef(0)
  const [still, setStill] = useState<number | null>(0)

  useEffect(() => {
    const video = player.current
    if (!video) return
    const motion = matchMedia('(prefers-reduced-motion: reduce)')
    const from = position.current
    const to = stops[scene]
    if (from === to || motion.matches || video.error || document.hidden) {
      position.current = to
      setStill(scene)
      return
    }

    const dialog = video.closest('section')?.querySelector('dialog')
    const back = from > to
    const start = back ? last - from : from
    const end = back ? last - to : to
    let frame = 0
    let timer = 0
    let stopped = false

    const stop = () => {
      stopped = true
      cancelAnimationFrame(frame)
      window.clearTimeout(timer)
      if (!video.paused) video.pause()
      video.removeEventListener('error', settle)
      video.removeEventListener('ended', settle)
      motion.removeEventListener('change', settle)
      document.removeEventListener('visibilitychange', settle)
      dialog?.removeEventListener('beforetoggle', settle)
    }
    const settle = () => {
      if (stopped) return
      stop()
      position.current = to
      setStill(scene)
    }
    const playhead = () => {
      if (stopped) return
      const current = Math.round(video.currentTime * fps)
      if (current >= end) return settle()
      position.current = back ? last - current : current
      frame = requestAnimationFrame(playhead)
    }

    // Keep the previous high-resolution still in place until playback is
    // ready. The full film, with audio, remains a separate opt-in download.
    video.addEventListener('error', settle)
    video.addEventListener('ended', settle)
    motion.addEventListener('change', settle)
    document.addEventListener('visibilitychange', settle)
    dialog?.addEventListener('beforetoggle', settle)
    const rate = back ? 1.6 : 1
    const duration = (end - start) / fps / rate * 1000
    timer = window.setTimeout(settle, duration + 2500)
    if (!video.hasAttribute('src')) video.src = keepAwakeMotion
    video.muted = true
    if (Math.abs(video.currentTime * fps - start) > .5) video.currentTime = start / fps
    video.playbackRate = rate
    video.play().then(() => {
      if (stopped) return
      setStill(null)
      playhead()
    }, settle)
    return stop
  }, [scene])

  return (
    <a className="automation-still" href={keepAwakeFrames[scene]}>
      {automation.scenes.map((item, i) => (
        <img key={item.label} src={keepAwakeFrames[i]} width={1504} height={1080}
          alt={item.alt} aria-hidden={scene !== i} data-visible={still === i || undefined}
          loading="lazy" decoding="async" />
      ))}
      <video ref={player} data-visible={still === null || undefined} aria-hidden="true"
        width={1504} height={1080} muted playsInline preload="none" />
    </a>
  )
}
