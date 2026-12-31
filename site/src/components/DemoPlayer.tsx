import './DemoPlayer.css'

type Demo = { src: string; srcHevc?: string; title: string; duration: string }

export function DemoPlayer({ demo, filmLabel, id }: { demo: Demo; filmLabel?: string; id?: string }) {
  return (
    <div className="demo-player" data-web-only="">
      <a id={id} className="demo-play" href={demo.src} data-hevc={demo.srcHevc} aria-haspopup="dialog" aria-label={`${filmLabel ?? 'Watch demo'} of ${demo.title} (${demo.duration})`}>
        {filmLabel ? (
          <svg aria-hidden="true" viewBox="0 0 24 24" width="23" height="23">
            <circle cx="12" cy="12" r="10.7" fill="none" stroke="currentColor" strokeWidth="1.35"/>
            <path d="M9.5 7.7 16.5 12l-7 4.3Z" fill="currentColor"/>
          </svg>
        ) : <svg aria-hidden="true" width="16" height="16" viewBox="0 0 16 16" fill="currentColor">
          <path d="M3 2.6A1.2 1.2 0 0 1 4.8 1.56l9 5.4a1.2 1.2 0 0 1 0 2.08l-9 5.4A1.2 1.2 0 0 1 3 13.4Z" />
        </svg>}
        {filmLabel ?? 'Watch demo'} <span>{demo.duration}</span>
      </a>
      <dialog className="demo-viewer" aria-label={demo.title}>
        <div className="demo-bar">
          <strong>{demo.title}</strong>
          <button type="button" aria-label="Close demo">
            <svg aria-hidden="true" width="20" height="20" viewBox="0 0 20 20" fill="none">
              <path d="m5 5 10 10M15 5 5 15" stroke="currentColor" strokeWidth="1.7" strokeLinecap="round" />
            </svg>
          </button>
        </div>
        <video playsInline controls preload="none" aria-label={demo.title} />
        <p hidden role="status">Having trouble playing the demo? <a href={demo.src}>Open the MP4</a></p>
      </dialog>
    </div>
  )
}
