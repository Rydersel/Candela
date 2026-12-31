import { footer, navigation } from '../content/copy'
import candelaMark from '../assets/candela-c.svg'
import { DownloadActions } from './DownloadActions'
import './Closing.css'

export function Footer({ placement = 'footer' }: { placement?: 'footer' | 'guide' }) {
  return (
    <footer className="closing site-footer">
      <div className="footer-inner">
        <div className="footer-brand">
          <img src={candelaMark} alt="" width="36" height="38" />
          <div>
            <strong>{navigation.brand}</strong>
            <p>{footer.note}</p>
          </div>
        </div>
        <DownloadActions placement={placement} />
        <div className="footer-links">
          <p>{footer.requirements}</p>
          <a href="/docs/">{navigation.docs}</a>
          <a href="/guides/">{navigation.guides}</a>
          <a href="/privacy/">Privacy</a>
          <a href="/terms/">Terms</a>
        </div>
      </div>
    </footer>
  )
}
