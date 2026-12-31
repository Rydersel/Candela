import { faq } from '../content/copy'
import './Closing.css'

export function Faq() {
  return (
    <section id="faq" className="closing faq" aria-labelledby="faq-heading">
      <div className="faq-inner">
        <div className="faq-intro">
          <h2 id="faq-heading">Common <span>questions.</span></h2>
          <a href="/docs/troubleshooting/">Troubleshooting <span aria-hidden="true">↗</span></a>
        </div>
        <ul className="faq-list" role="list">
          {faq.map(({ q, a }) => (
            <li key={q}>
              <details>
                <summary>{q}</summary>
                <p>{a}</p>
              </details>
            </li>
          ))}
        </ul>
      </div>
    </section>
  )
}
