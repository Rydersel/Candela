import { more } from '../content/copy'
import './DeepSections.css'
import './Toolbox.css'

const symbols = {
  indicators: <><circle cx="12" cy="12" r="9" opacity=".4" /><path d="M12 3a9 9 0 1 1-8.2 12.7" /><path fill="currentColor" stroke="none" d="M7.5 10h2.3l3-2.7v9.4l-3-2.7H7.5Z" /><path d="M15.1 9.7a3.8 3.8 0 0 1 0 4.6" /></>,
  shortcuts: <path d="M8.5 8.5h-3a3 3 0 1 1 3-3v13a3 3 0 1 1-3-3h13a3 3 0 1 1-3 3v-13a3 3 0 1 1 3 3Z" />,
  brightness: <><circle cx="12" cy="12" r="5" /><path d="M12 1.5v2m0 17v2M1.5 12h2m17 0h2M4.6 4.6 6 6m12 12 1.4 1.4M4.6 19.4 6 18M18 6l1.4-1.4" /></>,
  favorites: <path d="m12 2.5 3 6.3 7 .9-5.1 4.9 1.3 6.9-6.2-3.4-6.2 3.4 1.3-6.9L2 9.7l7-.9Z" />,
  layouts: <><rect x="1.5" y="5.5" width="13.5" height="10" rx="1.5" /><rect x="17.5" y="3" width="5.5" height="12.5" rx="1.25" /><path d="M8.25 15.5V19m-3.5 0h7m8.5-3.5V19m-2 0h4" /></>,
  virtual: <><rect x="2" y="4" width="20" height="14" rx="2.5" strokeDasharray="2.8 3.2" /><path d="M12 7.75v6.5m-3.25-3.25h6.5M8 21h8" /></>,
  awake: <path d="M3 10h13v4a6 6 0 0 1-6 6H9a6 6 0 0 1-6-6ZM16 11h2a3 3 0 0 1 0 6h-2.8M3 21h14M6 3v3m4-4v4m4-3v3" />,
  profiles: <path d="m12 2 10.5 5L12 12 1.5 7 12 2Zm-10.5 10L12 17l10.5-5m-21 5L12 22l10.5-5" />,
  cli: <><rect x="1.5" y="4" width="21" height="16" rx="3" /><path d="m6 9 3.5 3L6 15m6.5 0H17" /></>,
  agent: <path d="M10 4c.9 6.6 2.4 8.1 9 9-6.6.9-8.1 2.4-9 9-.9-6.6-2.4-8.1-9-9 6.6-.9 8.1-2.4 9-9Zm8-3v6m-3-3h6" />,
  more: <g fill="currentColor" stroke="none"><circle cx="4.5" cy="12" r="1.6" /><circle cx="12" cy="12" r="1.6" /><circle cx="19.5" cy="12" r="1.6" /></g>,
  diagnostics: <path d="M1.7 12h4.7l3.2-8.5 4.8 17 3.2-8.5h4.7" />,
}

export function SectionMore() {
  return (
    <section id="more" className="deep more" aria-labelledby="more-heading">
      <div className="more-inner">
        <h2 id="more-heading" className="deep-h2">{more.heading} <span>{more.accent}</span></h2>
        <ul className="more-list" role="list">
          {more.items.map(item => (
            <li key={item.id}>
              <svg aria-hidden="true" viewBox="0 0 24 24" stroke="currentColor" strokeWidth="1.65"
                strokeLinecap="round" strokeLinejoin="round" fill="none">{symbols[item.id]}</svg>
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
