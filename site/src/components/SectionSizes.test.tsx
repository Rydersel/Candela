// @vitest-environment jsdom

import { cleanup, fireEvent, render, within } from '@testing-library/react'
import { afterEach, describe, expect, it } from 'vitest'
import { SectionSizes } from './SectionSizes'

describe('SectionSizes', () => {
  afterEach(cleanup)

  it('pairs the 1× strip with scalable HiDPI lettering at all five sizes', () => {
    const { getByRole, getByText } = render(<SectionSizes />)
    const figure = getByRole('figure', { name: 'HiDPI comparison on a 4K display' })
    const slider = within(figure).getByRole('slider', { name: 'Preview a desktop size' })
    const monitor = within(figure).getByRole('img')
    expect(getByRole('heading', { name: 'HiDPI resolutions macOS leaves out.' })).toBeTruthy()
    expect(getByText(/native resolution/).textContent).not.toContain('4K')
    const note = getByText('Magnified 4K illustration. Results vary by display.')
    expect(slider.getAttribute('aria-describedby')).toBe(note.id)
    expect(monitor.getAttribute('aria-label')).toContain('sharper with HiDPI')
    const [standard, hidpi] = monitor.querySelectorAll('.type-comparison img')
    expect(getByText('Without HiDPI')).toBeTruthy()
    expect(getByText('With HiDPI')).toBeTruthy()
    expect(standard.getAttribute('src')).toContain('type-1x.webp')
    expect(hidpi.getAttribute('src')).toMatch(/^data:image\/svg\+xml|\.svg$/)
    expect(hidpi.classList.contains('type-hidpi')).toBe(true)
    expect(slider.getAttribute('max')).toBe('4')
    expect(slider.getAttribute('aria-valuetext')).toBe('Looks like 2560 × 1440')
    const examples = ['2304 × 1296', '2560 × 1440', '3008 × 1692', '3200 × 1800', '3360 × 1890']
    for (const [index, size] of examples.entries()) {
      fireEvent.input(slider, { target: { value: String(index) } })
      expect(within(figure).getByRole('img')).toBe(monitor)
      expect(slider.getAttribute('aria-valuetext')).toBe('Looks like ' + size)
      expect(within(figure).getByText(size)).toBeTruthy()
      expect(Number(figure.style.getPropertyValue('--step'))).toBe(index / (examples.length - 1))
      expect(Number(figure.style.getPropertyValue('--type-scale'))).toBeCloseTo(2560 / parseInt(size, 10))
    }
  })
})
