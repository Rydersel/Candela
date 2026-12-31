// @vitest-environment jsdom

import { cleanup, fireEvent, render } from '@testing-library/react'
import { afterEach, expect, it, vi } from 'vitest'
import { DemoPlayer } from './components/DemoPlayer'
import { openDemo } from './demo-player'

afterEach(() => {
  document.removeEventListener('click', openDemo)
  cleanup()
  vi.restoreAllMocks()
})

function setup(srcHevc?: string) {
  const { container, getByRole } = render(
    <DemoPlayer demo={{ title: 'Keep Awake', duration: '30s', src: '/film.mp4', srcHevc }} />,
  )
  const link = getByRole('link', { name: /Watch demo/ })
  const dialog = container.querySelector('dialog')!
  dialog.showModal = vi.fn(() => { dialog.open = true })
  dialog.close = vi.fn(() => { dialog.open = false; fireEvent(dialog, new Event('close')) })
  const video = container.querySelector('video')!
  video.play = vi.fn().mockResolvedValue(undefined)
  video.pause = vi.fn()
  video.load = vi.fn()
  document.addEventListener('click', openDemo)
  return { link, dialog, video }
}

it('requests the smaller film on demand and retries the original once on decoder failure', () => {
  const { link, video, dialog } = setup('/film-hevc.mp4')
  video.canPlayType = vi.fn().mockReturnValue('probably')
  expect(video.hasAttribute('src')).toBe(false)
  fireEvent.click(link)
  expect(video.getAttribute('src')).toBe('/film-hevc.mp4')
  expect(video.play).toHaveBeenCalledOnce()
  fireEvent.error(video)
  expect(video.src).toBe((link as HTMLAnchorElement).href)
  expect(dialog.querySelector('p')!.hidden).toBe(true)
  fireEvent.error(video)
  expect(video.play).toHaveBeenCalledTimes(2)
  expect(dialog.querySelector('p')!.hidden).toBe(false)
  dialog.close()
  fireEvent.error(video)
  expect(video.hasAttribute('src')).toBe(false)
  expect(dialog.querySelector('p')!.hidden).toBe(true)
})

it('uses the original immediately if Main 10 playback is uncertain', () => {
  const { link, video } = setup('/film-hevc.mp4')
  video.canPlayType = vi.fn().mockReturnValue('maybe')
  fireEvent.click(link)
  expect(video.src).toBe((link as HTMLAnchorElement).href)
  expect(video.play).toHaveBeenCalledOnce()
})

it('plays inline with sound on request and releases the media when dismissed', () => {
  const { link, dialog, video } = setup()
  expect(video.hasAttribute('src')).toBe(false)
  expect(fireEvent.click(link.querySelector('path')!)).toBe(false)
  expect(dialog.open).toBe(true)
  expect(video.getAttribute('src')).toBe((link as HTMLAnchorElement).href)
  expect(video.play).toHaveBeenCalledOnce()
  expect(video.muted).toBe(false)
  expect(video.controls && video.playsInline).toBe(true)
  fireEvent.click(video)
  expect(dialog.open).toBe(true)
  fireEvent.click(dialog.querySelector('button')!)
  expect(video.pause).toHaveBeenCalledOnce()
  expect(video.hasAttribute('src')).toBe(false)
  expect(video.load).toHaveBeenCalledOnce()

  fireEvent.click(link)
  expect(video.play).toHaveBeenCalledTimes(2)
  fireEvent.click(dialog)
  expect(dialog.open).toBe(false)
})

it('leaves modified clicks alone and offers the MP4 if the player fails', () => {
  const { link, video, dialog } = setup()
  const click = new MouseEvent('click', { metaKey: true, cancelable: true })
  Object.defineProperty(click, 'target', { value: link })
  openDemo(click)
  expect(click.defaultPrevented).toBe(false)
  expect(video.play).not.toHaveBeenCalled()
  fireEvent.click(link)
  fireEvent.error(video)
  expect(dialog.querySelector('p')!.hidden).toBe(false)
  expect(dialog.querySelector('a')!.getAttribute('href')).toBe('/film.mp4')
})
