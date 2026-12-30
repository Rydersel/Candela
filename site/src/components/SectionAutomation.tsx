import { useState } from 'react'
import { DemoPlayer } from './DemoPlayer'
import { assets, keepAwakeDemo } from '../content/assets'
import { automation } from '../content/copy'
import './DeepSections.css'
import './SectionAutomation.css'

export function SectionAutomation() {
  const [finished, setFinished] = useState(false)
  const capture = finished ? assets.automationFinished : assets.automationActive

  return (
    <section id="automation" className="deep automation" aria-labelledby="automation-title">
      <div className="automation-inner">
        <div className="deep-head">
          <div className="deep-station" />
          <h2 id="automation-title" className="deep-h2">{automation.h2}</h2>
          <p className="deep-lead">{automation.lead}</p>
          <DemoPlayer demo={keepAwakeDemo} />
          <code className="automation-command">{automation.command}</code>
          <p className="automation-setup">{automation.setup}</p>
          <div className="automation-links">
            <a href="/guides/keep-mac-awake-for-a-job/">{automation.guide}</a>{' '}
            <a href="/docs/cli/">CLI reference</a>{' '}
            <a href="https://github.com/Rydersel/Candela/blob/main/Candela/Resources/candela/SKILL.md">{automation.skill}</a>
          </div>
        </div>

        <figure className="automation-example" aria-label={automation.example}>
          <a className="automation-capture" href={capture.src} data-finished={finished}>
            <img src={capture.src} width={capture.width} height={capture.height}
              alt={capture.alt} loading="lazy" decoding="async" />
          </a>
          <figcaption>
            <div className="demo-options" data-web-only="">
              <button type="button" aria-pressed={!finished} onClick={() => setFinished(false)}>{automation.running}</button>
              <button type="button" aria-pressed={finished} onClick={() => setFinished(true)}>{automation.finished}</button>
            </div>
            <p aria-live="polite">{finished ? automation.finishedCaption : automation.activeCaption}</p>
          </figcaption>
        </figure>
      </div>
    </section>
  )
}
