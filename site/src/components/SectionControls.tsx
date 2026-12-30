import { controls } from '../content/copy'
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
      </div>
    </section>
  )
}
