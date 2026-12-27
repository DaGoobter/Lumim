import { StrictMode } from 'react';
import { createRoot } from 'react-dom/client';
import './styles/app.css';
import { App } from './App';

// Linux draws the page with WebKitGTK, which redraws the whole window for every moving or blurred thing.
// app.css keeps the same look there without the parts that never stop working.
const agent = navigator.userAgent;
if (/Linux/.test(agent) && !/Android/.test(agent)) document.documentElement.classList.add('hf-linux');

createRoot(document.getElementById('root')!).render(
  <StrictMode>
    <App />
  </StrictMode>,
);
