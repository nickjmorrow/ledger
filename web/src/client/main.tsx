import { QueryClient, QueryClientProvider } from '@tanstack/react-query'
import { StrictMode } from 'react'
import { createRoot } from 'react-dom/client'
import { App } from './App.tsx'
import { writesPending } from './writes.tsx'
import './shared-ui/tokens.css'
import './shared-ui/ledger.css'
import './theme.css'

// Issues are only ever held in memory: no persistence, and refetched whenever the tab is looked at again, unless
// writes are still on their way (the refetch when the queue empties brings the page up to date then).
const client = new QueryClient({ defaultOptions: { queries: { retry: false, staleTime: 0, refetchOnWindowFocus: () => !writesPending() } } })
createRoot(document.getElementById('root')!).render(
  <StrictMode>
    <QueryClientProvider client={client}>
      <App />
    </QueryClientProvider>
  </StrictMode>,
)
