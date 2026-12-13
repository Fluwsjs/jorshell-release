/// <reference types="vitest/config" />
import { defineConfig } from 'vite';
import react from '@vitejs/plugin-react';
import tailwindcss from '@tailwindcss/vite';

// In dev mode (npm run dev) Vite proxies the API to the Pode server started with
// `Start-JorShell.ps1 -Dev`. Production builds are served by Pode itself.
const apiTarget = process.env.JORSHELL_API ?? 'http://127.0.0.1:8765';

export default defineConfig({
  plugins: [react(), tailwindcss()],
  server: {
    host: '127.0.0.1',
    port: 5173,
    strictPort: true,
    proxy: {
      '/api': { target: apiTarget, changeOrigin: true },
      '/auth': { target: apiTarget, changeOrigin: true },
    },
  },
  build: {
    outDir: 'dist',
    emptyOutDir: true,
    sourcemap: false,
    // The server's CSP (default-src 'self') blocks data: URLs, so small assets such as font subsets stay files.
    assetsInlineLimit: 0,
  },
  // Unit tests for logic only (src/**/*.test.ts); the browser flows are in e2e/ (Playwright).
  test: {
    include: ['src/**/*.test.ts'],
    environment: 'node',
  },
});
