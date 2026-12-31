import { profiles } from '../content/copy'
import { assets } from '../content/assets'
import { MediaFrame } from './MediaFrame'
import './DeepSections.css'
import './DisplayDemos.css'

export function SectionProfiles() {
  return (
    <section id="profiles" className="deep display-demo profiles" aria-labelledby="profiles-heading">
      <div className="display-demo-inner">
        <div className="display-demo-copy">
          <h2 className="deep-h2" id="profiles-heading">{profiles.heading} <span>{profiles.accent}</span></h2>
          <p>{profiles.body}</p>
          <p>{profiles.detail}</p>
          <div className="recording-links">
            <a href="/docs/display-profiles/">{profiles.link} <span aria-hidden="true">↗</span></a>
            <a href={assets.profileFlow.src}>{profiles.watch} <span aria-hidden="true">↗</span></a>
          </div>
        </div>
        <figure className="recording-preview" aria-label={profiles.example}>
          <MediaFrame asset={assets.profileFlow} className="profile-flow" />
        </figure>
      </div>
    </section>
  )
}
