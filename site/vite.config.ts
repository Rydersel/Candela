import { defineConfig } from 'vite'
import react from '@vitejs/plugin-react'

// base './' so the static build works from any host path (GitHub Pages included)
export default defineConfig(({ isSsrBuild }) => ({
  base: './',
  plugins: [react()],
  // The static manual only needs the search, copy and example controls.
  build: isSsrBuild ? {} : {
    manifest: true,
    rollupOptions: { input: ['index.html', 'src/docs.ts'] },
  },
}))
