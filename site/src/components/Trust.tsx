import lock from '../assets/privacy-lock.svg'
import { trust } from '../content/copy'
import './Closing.css'

export function Trust() {
  return (
    <section id="trust" className="closing trust" aria-labelledby="trust-title">
      <div className="trust-mark">
        <img src={lock} alt="" width="64" height="72" loading="lazy" />
      </div>
      <h2 id="trust-title">{trust.heading} <span>{trust.accent}</span></h2>
      <p>
        <span>{trust.body}</span>{' '}
        <span>{trust.telemetry}</span>{' '}
        <a href="/privacy/#app">{trust.link} <span aria-hidden="true">↗</span></a>
      </p>
    </section>
  )
}
