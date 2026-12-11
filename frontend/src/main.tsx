import { StrictMode } from 'react';
import { createRoot } from 'react-dom/client';
import './index.css';
import App from './App';
import { applyTheme } from './lib/theme';

// Before the first render, so the page never flashes in the wrong theme.
applyTheme();

const root = document.getElementById('root');
if (!root) {
  throw new Error('Root element #root ontbreekt.');
}

createRoot(root).render(
  <StrictMode>
    <App />
  </StrictMode>,
);
