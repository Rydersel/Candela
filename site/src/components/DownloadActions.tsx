import { githubStarLabel, hero } from '../content/copy'
import './DownloadActions.css'

export function DownloadActions({ placement }: { placement: 'hero' | 'footer' | 'guide' }) {
  return (
    <div className="download-actions">
      <a className="download-primary" href={`/download?placement=${placement}`}>
        <svg aria-hidden="true" width="21" height="21" viewBox="0 0 24 24" fill="none"
          stroke="currentColor" strokeWidth="1.9" strokeLinecap="round" strokeLinejoin="round">
          <path d="M12 3v12m-5-5 5 5 5-5M4 15v4a2 2 0 0 0 2 2h12a2 2 0 0 0 2-2v-4" />
        </svg>
        {hero.ctaPrimary}
      </a>{' '}
      <a className="download-star" href={`/github?placement=${placement}`}>
        <svg aria-hidden="true" width="18" height="18" viewBox="0 0 24 24" fill="none" stroke="currentColor" strokeWidth="1.7" strokeLinejoin="round">
          <path d="m12 2 3 6.5 7 1-5 5 1.2 7L12 18l-6.2 3.5 1.2-7-5-5 7-1Z" />
        </svg>
        {githubStarLabel}
      </a>
    </div>
  )
}
