// @vitest-environment jsdom
import { cleanup, fireEvent, render } from '@testing-library/react'
import { afterEach, expect, it, vi } from 'vitest'
import { SectionSetup } from './SectionSetup'

afterEach(() => {
  cleanup()
  vi.restoreAllMocks()
})

it('restores an unexpected rewind after scrolling, but honors Replay', () => {
  const { container, getByRole } = render(<SectionSetup />)
  const video = container.querySelector('video')!
  const play = vi.spyOn(video, 'play').mockResolvedValue(undefined)
  video.currentTime = 6.75
  fireEvent.pause(video)
  fireEvent.playing(video)
  video.currentTime = 0
  fireEvent.timeUpdate(video)
  expect(video.currentTime).toBe(6.75)

  video.currentTime = 17.36
  fireEvent.pause(video)
  fireEvent.ended(video)
  fireEvent.click(getByRole('button', { name: 'Replay setup' }))
  fireEvent.timeUpdate(video)
  expect(video.currentTime).toBe(0)
  expect(play).toHaveBeenCalledOnce()
})
