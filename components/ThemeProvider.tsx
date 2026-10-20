'use client'

import { createContext, useCallback, useContext, useEffect, useMemo, useState, type ReactNode } from 'react'
import { supabase } from '@/lib/supabaseClient'
import {
  readStoredMode,
  resolveTheme,
  TEXT_SIZE_KEY,
  THEME_MODE_KEY,
  type ResolvedTheme,
  type ThemeMode,
} from '@/lib/theme'

export type TextSize = 0 | 1 | 2

type ThemeContextValue = {
  mode: ThemeMode
  resolved: ResolvedTheme
  setMode: (mode: ThemeMode) => Promise<void>
  textSize: TextSize
  setTextSize: (size: TextSize) => void
}

const ThemeContext = createContext<ThemeContextValue>({
  mode: 'clock',
  resolved: 'light',
  setMode: async () => {},
  textSize: 1,
  setTextSize: () => {},
})

function prefersDark() {
  return typeof window !== 'undefined' && window.matchMedia('(prefers-color-scheme: dark)').matches
}

function readTextSize(): TextSize {
  if (typeof window === 'undefined') return 1
  try {
    const v = localStorage.getItem(TEXT_SIZE_KEY)
    if (v === '0' || v === '2') return Number(v) as TextSize
  } catch {}
  return 1
}

export function ThemeProvider({ children }: { children: ReactNode }) {
  const [mode, setModeState] = useState<ThemeMode>('clock')
  const [resolved, setResolved] = useState<ResolvedTheme>('light')
  const [textSize, setTextSizeState] = useState<TextSize>(1)

  // First paint already happened via THEME_BOOT_SCRIPT; sync React state with it.
  useEffect(() => {
    setModeState(readStoredMode())
    setTextSizeState(readTextSize())
  }, [])

  // Pull the saved mode from the profile once a session exists (it wins over localStorage).
  useEffect(() => {
    let cancelled = false
    async function pull(userId: string) {
      const { data } = await supabase.from('profiles').select('theme_mode').eq('id', userId).maybeSingle()
      const m = data?.theme_mode
      if (!cancelled && (m === 'clock' || m === 'light' || m === 'dark')) {
        setModeState(m)
        try { localStorage.setItem(THEME_MODE_KEY, m) } catch {}
      }
    }
    supabase.auth.getUser().then(({ data: { user } }) => { if (user) pull(user.id) })
    const { data: { subscription } } = supabase.auth.onAuthStateChange((event, session) => {
      if (event === 'SIGNED_IN' && session?.user) pull(session.user.id)
    })
    return () => { cancelled = true; subscription.unsubscribe() }
  }, [])

  // Apply and keep re-evaluating: on mode change, every minute, on visibility change,
  // and when the phone's color scheme flips.
  useEffect(() => {
    function apply() {
      const next = resolveTheme(mode, new Date(), prefersDark())
      setResolved(next)
      document.documentElement.setAttribute('data-theme', next)
    }
    apply()
    const interval = setInterval(apply, 60_000)
    const onVisible = () => { if (document.visibilityState === 'visible') apply() }
    document.addEventListener('visibilitychange', onVisible)
    const mq = window.matchMedia('(prefers-color-scheme: dark)')
    mq.addEventListener('change', apply)
    return () => {
      clearInterval(interval)
      document.removeEventListener('visibilitychange', onVisible)
      mq.removeEventListener('change', apply)
    }
  }, [mode])

  useEffect(() => {
    document.documentElement.setAttribute('data-text-size', String(textSize))
  }, [textSize])

  const setMode = useCallback(async (next: ThemeMode) => {
    setModeState(next)
    try { localStorage.setItem(THEME_MODE_KEY, next) } catch {}
    const { data: { user } } = await supabase.auth.getUser()
    if (user) {
      await supabase.from('profiles').update({ theme_mode: next, updated_at: new Date().toISOString() }).eq('id', user.id)
    }
  }, [])

  const setTextSize = useCallback((size: TextSize) => {
    setTextSizeState(size)
    try { localStorage.setItem(TEXT_SIZE_KEY, String(size)) } catch {}
  }, [])

  const value = useMemo(() => ({ mode, resolved, setMode, textSize, setTextSize }), [mode, resolved, setMode, textSize, setTextSize])

  return <ThemeContext.Provider value={value}>{children}</ThemeContext.Provider>
}

export function useTheme() {
  return useContext(ThemeContext)
}
