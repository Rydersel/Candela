import type { KeyboardEvent, ReactNode } from 'react'
import './ScenePicker.css'

type Props = {
  label: string
  scenes: readonly { label: string }[]
  selected: number
  select: (index: number) => void
  children?: ReactNode
}

// The arrow advances a single chapter. Only an explicit choice changes the
// caption, so a visitor can stay on a frame as long as they like.
export function ScenePicker({ label, scenes, selected, select, children }: Props) {
  const next = (selected + 1) % scenes.length
  const action = next === 0 ? 'Start over' : 'Next scene'
  const nextLabel = action + ', ' + scenes[next].label

  function navigate(event: KeyboardEvent<HTMLButtonElement>, index: number) {
    if (event.metaKey || event.ctrlKey || event.altKey || event.shiftKey) return
    let target: number
    switch (event.key) {
      case 'ArrowRight': target = (index + 1) % scenes.length; break
      case 'ArrowLeft': target = (index + scenes.length - 1) % scenes.length; break
      case 'Home': target = 0; break
      case 'End': target = scenes.length - 1; break
      default: return
    }
    event.preventDefault()
    event.currentTarget.parentElement?.querySelectorAll('button')[target].focus({ preventScroll: true })
    select(target)
  }

  return (
    <figcaption className="scene-picker" data-web-only="">
      {children}
      <div className="scene-options" role="group" aria-label={label}>
        {scenes.map((scene, i) => (
          <button key={scene.label} type="button" aria-pressed={i === selected}
            onClick={() => select(i)} onKeyDown={event => navigate(event, i)}>
            {scene.label}
          </button>
        ))}
      </div>
      <button className="scene-next" type="button" aria-label={nextLabel} title={nextLabel} onClick={() => select(next)}>
        <svg aria-hidden="true" viewBox="0 0 24 24" fill="none" stroke="currentColor" strokeWidth="1.8" strokeLinecap="round" strokeLinejoin="round">
          {next === 0 ? <path d="M4 10a8 8 0 1 1 1.7 7M4 4v6h6" /> : <path d="m9 5 7 7-7 7" />}
        </svg>
      </button>
    </figcaption>
  )
}
