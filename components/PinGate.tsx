'use client'

import { useEffect, useState, type ReactNode } from 'react'
import { isUnlocked, tryUnlock } from '@/lib/pinLock'
import { LockIcon } from '@/components/icons'

/** Wraps the journal and check-in pages when the PIN lock is on. */
export default function PinGate({ children }: { children: ReactNode }) {
  const [state, setState] = useState<'checking' | 'locked' | 'open'>('checking')
  const [pin, setPin] = useState('')
  const [error, setError] = useState(false)

  useEffect(() => { setState(isUnlocked() ? 'open' : 'locked') }, [])

  async function submit(e: React.FormEvent) {
    e.preventDefault()
    if (await tryUnlock(pin)) setState('open')
    else { setError(true); setPin('') }
  }

  if (state === 'checking') return null
  if (state === 'open') return <>{children}</>

  return (
    <div className="flex min-h-[60vh] flex-col items-center justify-center gap-4 px-6 text-center">
      <span className="flex h-14 w-14 items-center justify-center rounded-full bg-card text-accent"><LockIcon size={24} /></span>
      <div>
        <h1 className="font-display text-[22px] font-semibold text-ink">Locked</h1>
        <p className="mt-1 text-sm text-muted">Enter your PIN to open this.</p>
      </div>
      <form onSubmit={submit} className="w-full max-w-xs space-y-2.5">
        <input type="password" inputMode="numeric" autoFocus value={pin} onChange={(e) => { setPin(e.target.value.replace(/\D/g, '')); setError(false) }} className="h-12 w-full rounded-xl border border-line-strong bg-card px-4 text-center text-lg tracking-[.4em] text-ink" />
        {error && <p className="text-xs text-[#B3382C]">That PIN did not match.</p>}
        <button type="submit" className="h-11 w-full rounded-xl bg-steel text-sm font-semibold text-white">Unlock</button>
      </form>
    </div>
  )
}
