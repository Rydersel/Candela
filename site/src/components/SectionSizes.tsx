import { useState, type CSSProperties } from 'react'
import { desktop } from '../content/assets'
import { sizes } from '../content/copy'
import './DeepSections.css'
import './DisplayDemos.css'

export function SectionSizes() {
  const [index, setIndex] = useState(1)
  const [width, height] = sizes.examples[index]
  const resolution = `${width} × ${height}`
  // The step picks a row from the 1× sample strip. The HiDPI artwork
  // uses the same letter outlines, scaled directly to the selected size.
  const style = {
    '--type-scale': 2560 / width,
    '--step': index / (sizes.examples.length - 1),
  } as CSSProperties

  return (
    <section className="deep display-demo sizes" id="sizes" aria-labelledby="sizes-heading">
      <div className="display-demo-inner">
        <div className="display-demo-copy">
          <h2 id="sizes-heading" className="deep-h2">{sizes.heading} <span>{sizes.accent}</span></h2>
          <p>{sizes.lead}</p>
          <a href="/docs/resolutions/">{sizes.guide} <span aria-hidden="true">↗</span></a>
        </div>
        <figure className="size-preview" aria-label={sizes.example} style={style}>
          <div className="size-monitor" role="img" aria-label={sizes.alt}>
            <img src={desktop.panel} width="2160" height="1640" alt="" loading="lazy" />
            <div className="size-glass">
              <img src={desktop.wallpaper} width="1536" height="998" alt="" loading="lazy" />
              <div className="type-comparison">
                <div>
                  <img className="type-standard" src={desktop.standard} width="144" height="480" alt="" loading="lazy" />
                  <span>{sizes.standard}</span>
                </div>
                <div>
                  <img className="type-hidpi" src={desktop.hidpi} width="96" height="64" alt="" loading="lazy" />
                  <span>{sizes.hidpi}</span>
                </div>
              </div>
            </div>
          </div>
          <figcaption className="size-control" data-web-only="">
            <div className="size-track">
              <span className="size-marks" aria-hidden="true">
                {sizes.examples.map(([w], i) => <i key={w} data-filled={i <= index || undefined} />)}
              </span>
              <input type="range" min={0} max={sizes.examples.length - 1} value={index}
                aria-label={sizes.label} aria-describedby="sizes-note" aria-valuetext={`${sizes.looksLike} ${resolution}`}
                onChange={event => setIndex(event.currentTarget.valueAsNumber)} />
            </div>
            <div className="size-readout" aria-hidden="true">
              <span>{sizes.larger}</span>
              <span>{sizes.looksLike} <strong>{resolution}</strong></span>
              <span>{sizes.smaller}</span>
            </div>
            <small id="sizes-note">{sizes.note}</small>
          </figcaption>
        </figure>
      </div>
    </section>
  )
}
