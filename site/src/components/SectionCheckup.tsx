import { useRef, useState, type PointerEvent } from 'react'
import { checkup } from '../content/copy'
import { inspection } from '../content/assets'
import './DeepSections.css'
import './DisplayDemos.css'

// The failed pixel stays centered without a pointer. The loupe is a
// visual enhancement, independent of the keyboard-accessible field controls.
function inspect(event: PointerEvent<HTMLDivElement>) {
  if (event.buttons === 0 && matchMedia('(prefers-reduced-motion: reduce)').matches) return
  const stage = event.currentTarget
  const bounds = stage.getBoundingClientRect()
  const x = (event.clientX - bounds.left) / bounds.width - .5
  const y = (event.clientY - bounds.top) / bounds.height - .5
  const limit = Math.max(1, Math.hypot(x / .2, y / .16))
  stage.style.setProperty('--lens-x', 100 * x / limit + '%')
  stage.style.setProperty('--lens-y', 100 * y / limit + '%')
}

function center(event: PointerEvent<HTMLDivElement>) {
  event.currentTarget.style.removeProperty('--lens-x')
  event.currentTarget.style.removeProperty('--lens-y')
}

export function SectionCheckup() {
  const [selected, setSelected] = useState(0)
  // Wait for interest in the controls before fetching the three extra fields.
  const [exploring, setExploring] = useState(false)
  // Keep the previous field in both layers until the requested image loads.
  const [displayed, setDisplayed] = useState(0)
  const loaded = useRef(new Set([0]))

  function select(index: number) {
    setExploring(true)
    setSelected(index)
    if (loaded.current.has(index)) setDisplayed(index)
  }

  const fields = checkup.fields.map((field, i) => (i === 0 || exploring) && (
    <img key={field.key} data-active={i === displayed || undefined} alt=""
      onLoad={() => {
        loaded.current.add(i)
        if (i === selected) setDisplayed(i)
      }}
      src={inspection[field.key]} width={1920} height={1280} loading="lazy" />
  ))

  return (
    <section className="deep display-demo checkup" id="checkup" aria-labelledby="checkup-heading">
      <div className="display-demo-inner">
        <div className="display-demo-copy">
          <h2 id="checkup-heading" className="deep-h2">{checkup.heading} <span>{checkup.accent}</span></h2>
          <p>{checkup.lead}</p>
          <a href="/docs/checkup/">{checkup.guide} <span aria-hidden="true">↗</span></a>
        </div>
        <figure className="inspection" aria-label={checkup.example}>
          <div className="pixel-scene" role="img" aria-label={checkup.fields[displayed].alt} aria-busy={selected !== displayed}
            onPointerMove={inspect} onPointerDown={inspect} onPointerLeave={center} onPointerCancel={center}>
            <div className="pixel-surface">{fields}</div>
            <div className="inspection-lens">
              <div className="lens-glass">
                <div className="pixel-surface">{fields}</div>
              </div>
              <img src={inspection.lens} width="1152" height="1152" alt="" loading="lazy" />
            </div>
          </div>
          <figcaption data-web-only="">
            <div className="field-switch"
              onPointerEnter={() => setExploring(true)} onFocus={() => setExploring(true)}>
              {checkup.fields.map((field, i) => (
                <button key={field.key} type="button" data-field={field.key} aria-pressed={i === selected}
                  onClick={() => select(i)}>{field.label}</button>
              ))}
            </div>
            <p>{checkup.hint}</p>
          </figcaption>
        </figure>
      </div>
    </section>
  )
}
