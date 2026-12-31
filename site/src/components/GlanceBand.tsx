import { glance, glanceLabel } from '../content/copy'
import { FeatureIcon } from './FeatureIcon'
import './GlanceBand.css'

export function GlanceBand() {
  return (
    <nav className="glance" aria-label={glanceLabel}>
      <ul role="list">
        {glance.map(({ id, title }) => (
          <li key={id}>
            <a href={`#${id}`}>
              <FeatureIcon name={id === 'automation' ? 'cli' : id} />
              {title}
            </a>
          </li>
        ))}
      </ul>
    </nav>
  )
}
