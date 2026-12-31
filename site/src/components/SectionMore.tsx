import { FeatureIcon } from './FeatureIcon'
import { more } from '../content/copy'
import './DeepSections.css'
import './Toolbox.css'

export function SectionMore() {
  return (
    <section id="more" className="deep more" aria-labelledby="more-heading">
      <div className="more-inner">
        <h2 id="more-heading" className="deep-h2">{more.heading} <span>{more.accent}</span></h2>
        <ul className="more-list" role="list">
          {more.items.map(item => (
            <li key={item.id}>
              <FeatureIcon name={item.id} />
              <div>
                <h3>{item.title}</h3>
                <p>{'href' in item
                  ? <a href={item.href}>{item.body} <span aria-hidden="true">↗</span></a>
                  : item.body}</p>
              </div>
            </li>
          ))}
        </ul>
      </div>
    </section>
  )
}
