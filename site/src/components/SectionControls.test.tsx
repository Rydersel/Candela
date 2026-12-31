// @vitest-environment jsdom

import { cleanup, fireEvent, render } from '@testing-library/react'
import { afterEach, expect, it } from 'vitest'
import { SectionControls } from './SectionControls'

afterEach(cleanup)

it('keeps the simulated screen and speaker independent and reports each change', () => {
  const { getByRole, container } = render(<SectionControls />)
  const key = (name: string) => getByRole('button', { name })
  const press = (name: string) => fireEvent.click(key(name))
  const output = getByRole('status')
  const shade = container.querySelector<HTMLElement>('.screen-shade')!
  const original = shade.style.opacity
  expect(output.textContent).toMatch(/Try the keys/)
  press('F1 Brightness down')
  expect(output.textContent).toBe('Brightness 69%')
  const dimmed = shade.style.opacity
  expect(Number(dimmed)).toBeGreaterThan(Number(original))
  press('F11 Volume down')
  expect(output.textContent).toBe('Volume 44%')
  press('F10 Mute')
  expect(output.textContent).toBe('Muted')
  expect(key('F10 Mute').getAttribute('aria-pressed')).toBe('true')
  expect(shade.style.opacity).toBe(dimmed)
  press('F2 Brightness up')
  expect(shade.style.opacity).toBe(original)
  press('F10 Mute')
  expect(output.textContent).toBe('Volume 44%')
  press('F12 Volume up')
  expect(output.textContent).toBe('Volume 50%')
  expect(container.querySelector('video')?.hasAttribute('src')).toBe(false)
})

it('bounds the 16-step preview and unmutes from zero like the app', () => {
  const { getByRole } = render(<SectionControls />)
  const press = (name: string, times = 1) => {
    const key = getByRole('button', { name })
    for (let n = 0; n < times; n++) fireEvent.click(key)
  }
  const output = getByRole('status')
  press('F1 Brightness down', 20)
  expect(output.textContent).toBe('Brightness 0%')
  press('F2 Brightness up', 20)
  expect(output.textContent).toBe('Brightness 100%')
  press('F11 Volume down', 20)
  expect(output.textContent).toBe('Muted')
  press('F10 Mute')
  expect(output.textContent).toBe('Volume 6%')
  press('F12 Volume up', 20)
  expect(output.textContent).toBe('Volume 100%')
})
