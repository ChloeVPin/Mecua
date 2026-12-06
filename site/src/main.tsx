import { StrictMode } from 'react'
import { createRoot, hydrateRoot } from 'react-dom/client'
import '@fontsource/jetbrains-mono/latin-400.css'
import './index.css'
import App from './App.tsx'

const root = document.getElementById('root')!
const app = (
  <StrictMode>
    <App />
  </StrictMode>
)

// Production HTML is prerendered; development starts empty.
if (root.firstElementChild) hydrateRoot(root, app)
else createRoot(root).render(app)
