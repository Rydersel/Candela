// Attach just one file, during the gesture that enables playback with sound.
// Test the actual Main 10 profile. Some browsers recognize HEVC but cannot
// decode 10-bit video. Keep links and modified clicks on the H.264 original.
const hevcType = 'video/mp4; codecs="hvc1.2.4.L120.90, mp4a.40.2"'

export function playFilm(video: HTMLVideoElement, src: string, hevc?: string, onError?: () => void) {
  const playOriginal = () => {
    video.onerror = onError ?? null
    video.src = src
    void video.play().catch(() => {})
  }
  if (!hevc || video.canPlayType(hevcType) !== 'probably') return playOriginal()
  // A machine can advertise support and still fail to start its decoder.
  video.onerror = playOriginal
  video.src = hevc
  void video.play().catch(() => {})
}

export function releaseFilm(video: HTMLVideoElement) {
  video.onerror = null
  video.pause()
  video.removeAttribute('src')
  video.load()
}

// Only the homepage hydrates React. Delegate so the guide and homepage
// use the same player, even during hydration or in a client-only preview.
export function openDemo(event: MouseEvent) {
  if (!(event.target instanceof Element) || event.defaultPrevented || event.button !== 0 ||
      event.metaKey || event.ctrlKey || event.shiftKey || event.altKey) return

  const link = event.target.closest<HTMLAnchorElement>('a.demo-play')
  const dialog = link?.parentElement?.querySelector('dialog')
  if (!link || !dialog?.showModal) return

  const video = dialog.querySelector('video')!
  const error = dialog.querySelector('p')!
  event.preventDefault()
  dialog.querySelector('button')!.onclick = () => dialog.close()
  dialog.onclick = (click) => {
    if (click.target === dialog) dialog.close()
  }
  dialog.onclose = () => {
    if (dialog.open) return
    releaseFilm(video)
    error.hidden = true
  }
  dialog.showModal()
  playFilm(video, link.href, link.dataset.hevc, () => { error.hidden = false })
}
