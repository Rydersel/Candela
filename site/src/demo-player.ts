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
    video.pause()
    video.removeAttribute('src')
    video.load()
    error.hidden = true
  }
  video.onerror = () => { error.hidden = false }
  dialog.showModal()
  // Starting playback during the gesture allows sound on mobile. If the
  // browser requires another tap, the native controls are still available.
  video.src = link.href
  void video.play().catch(() => {})
}
