import { StrictMode } from 'react';
import { createRoot } from 'react-dom/client';
// Bundled with the app, so the fonts also work offline.
import '@fontsource-variable/inter';
import '@fontsource-variable/jetbrains-mono';
import './index.css';
import App from './App';
import { ErrorBoundary } from './components/ui';
import { applyTheme } from './lib/theme';

// Before the first render, so the page never flashes in the wrong theme.
applyTheme();

const root = document.getElementById('root');
if (!root) {
  throw new Error('Root element #root ontbreekt.');
}

createRoot(root).render(
  <StrictMode>
    <ErrorBoundary label="JorShell" className="h-full">
      <App />
    </ErrorBoundary>
  </StrictMode>,
);
