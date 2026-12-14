import react from '@vitejs/plugin-react'
import { defineConfig } from 'vite'

// One page; the build lands in dist/client. In dev, /api goes to the server on its default port.
export default defineConfig({
  plugins: [react()],
  build: { outDir: 'dist/client', emptyOutDir: true },
  server: { proxy: { '/api': 'http://127.0.0.1:8798' } },
})
