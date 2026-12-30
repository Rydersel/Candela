import { useEffect, useRef } from 'react'
import { layouts } from '../content/copy'
import { setupDesk } from '../content/assets'
import './DeepSections.css'
import './DisplayDemos.css'
import './Desk.css'

export function SectionLayouts() {
  const desk = useRef<HTMLDivElement>(null)

  // Keep the laptop lit while the external displays wake once. A direct
  // visit, reduced motion or a static page gets the finished arrangement.
  useEffect(() => {
    const node = desk.current
    if (!node || !('IntersectionObserver' in window) ||
        matchMedia('(prefers-reduced-motion: reduce)').matches ||
        node.getBoundingClientRect().top < window.innerHeight) return

    node.dataset.standby = ''
    const observer = new IntersectionObserver(([entry]) => {
      if (entry.intersectionRatio < .32) return
      delete node.dataset.standby
      observer.disconnect()
    }, { threshold: .32 })
    observer.observe(node)
    return () => {
      observer.disconnect()
      delete node.dataset.standby
    }
  }, [])

  return (
    <section id="layouts" className="deep display-demo layouts" aria-labelledby="layouts-heading">
      <div className="display-demo-inner">
        <div className="display-demo-copy">
          <h2 className="deep-h2" id="layouts-heading">{layouts.heading} <span>{layouts.accent}</span></h2>
          <p>{layouts.lead}</p>
          <a href="/docs/display-setups/">{layouts.guide} <span aria-hidden="true">↗</span></a>
        </div>
        <div className="setup-desk" ref={desk}>
          <img src={setupDesk} alt={layouts.alt} width="2344" height="1304" loading="lazy" />
          <svg aria-hidden="true" viewBox="0 0 1172 652">
            <path d="M243 143 848 140.5 842.5 389.4 299 394.5 296 367Q295 363 290 363L249 365Z" />
            <path d="M873.5 55.5 1120.5 58.5 1102 485 864 468Z" />
          </svg>
        </div>
      </div>
    </section>
  )
}
