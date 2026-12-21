import { controls, profiles } from '../content/copy'
import { assets } from '../content/assets'
import { MediaFrame } from './MediaFrame'
import './DeepSections.css'

export function SectionControls() {
  return (
    <section id="controls" className="deep controls">
      <div className="controls-inner">
        <div className="deep-head deep-head-center">
          <div className="deep-station" />
          <h2 className="deep-h2">{controls.h2}</h2>
          <p className="deep-lead">{controls.lead}</p>
        </div>
        <div className="controls-stage">
          <MediaFrame asset={assets.panelFlow} className="controls-flow" />
        </div>
        <div id="profiles" className="profiles">
          <figure className="profile-preview" aria-label={profiles.example}>
            <MediaFrame asset={assets.profileFlow} className="profile-flow" />
          </figure>
          <div>
            <h3 className="deep-h2">{profiles.title}</h3>
            <p>{profiles.body}</p>
            <p>{profiles.detail}</p>
            <div className="profile-links">
              <a href="https://github.com/Rydersel/Candela/blob/main/docs/guide/display-profiles.md">{profiles.link}</a>
              <a href={assets.profileFlow.src}>{profiles.watch}</a>
            </div>
          </div>
        </div>
      </div>
    </section>
  )
}
