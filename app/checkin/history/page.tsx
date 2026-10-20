'use client'

import { useEffect, useState } from 'react'
import Link from 'next/link'
import { supabase } from '@/lib/supabaseClient'
import { addDays, getLocalDateString } from '@/lib/dates'
import { useSession } from '@/components/SessionProvider'
import PinGate from '@/components/PinGate'
import { ChevronLeftIcon } from '@/components/icons'

type CheckIn = { id: string; checkin_date: string; stayed_clean: boolean | null; mood: number; gratitude: string | null; note: string | null }

const MOOD_COLORS = ['#B26A5C', '#C98A5E', '#E0B35A', '#8FB38A', '#6FA3C7']
const MOOD_LABELS = ['Rough', 'Low', 'Okay', 'Good', 'Strong']

function HistoryInner() {
  const { user } = useSession()
  const [rows, setRows] = useState<CheckIn[]>([])
  const [ready, setReady] = useState(false)
  const today = getLocalDateString()

  useEffect(() => {
    if (user === undefined) return
    if (user === null) { window.location.href = '/login'; return }
    supabase.from('check_ins').select('id, checkin_date, stayed_clean, mood, gratitude, note').eq('user_id', user.id).order('checkin_date', { ascending: false }).limit(120)
      .then(({ data }) => { setRows((data ?? []) as CheckIn[]); setReady(true) })
  }, [user])

  const last30 = Array.from({ length: 30 }, (_, i) => addDays(today, -(29 - i)))
  const byDate = new Map(rows.map((r) => [r.checkin_date, r]))
  const streak = (() => { let n = 0; let c = byDate.has(today) ? today : addDays(today, -1); while (byDate.has(c)) { n++; c = addDays(c, -1) }; return n })()

  return (
    <div className="min-h-[100dvh] bg-ground text-ink">
      <div className="mx-auto flex max-w-reading flex-col gap-3 px-5 pb-10 pt-[max(54px,env(safe-area-inset-top))]">
        <div className="flex items-center gap-2">
          <Link href="/journal" aria-label="Back" className="-ml-2 flex h-10 w-10 items-center justify-center rounded-xl"><ChevronLeftIcon /></Link>
          <div className="flex flex-col gap-0.5">
            <h1 className="font-display text-[26px] font-semibold leading-[1.2]">Check-ins</h1>
            <p className="text-[13px] text-muted">{streak > 0 ? `${streak} in a row.` : 'Close each day in ten seconds.'} Only you can see this.</p>
          </div>
        </div>

        {/* 30-day trend */}
        <div className="flex flex-col gap-2 rounded-2xl border border-line bg-card px-4 py-3.5">
          <span className="eyebrow text-muted">Last 30 evenings</span>
          <div className="grid grid-cols-10 gap-1.5">
            {last30.map((d) => {
              const r = byDate.get(d)
              return <span key={d} title={d} className={`h-5 rounded-md ${r ? '' : 'border border-dashed border-line-strong'}`} style={r ? { background: MOOD_COLORS[r.mood - 1] } : undefined} />
            })}
          </div>
          <div className="flex flex-wrap gap-x-3 gap-y-1 pt-1 text-[11px] text-muted">
            {MOOD_LABELS.map((l, i) => <span key={l} className="flex items-center gap-1"><span className="h-2 w-2 rounded-full" style={{ background: MOOD_COLORS[i] }} />{l}</span>)}
          </div>
        </div>

        {!ready ? (
          <div className="space-y-2.5 animate-pulse">{[0, 1, 2].map((i) => <div key={i} className="h-20 rounded-2xl bg-card" />)}</div>
        ) : rows.length === 0 ? (
          <Link href="/checkin" className="rounded-2xl border border-line bg-card px-6 py-10 text-center text-sm text-muted">No check-ins yet. <span className="font-semibold text-link">Close today</span></Link>
        ) : (
          <ul className="space-y-2.5">
            {rows.map((r) => (
              <li key={r.id} className="flex flex-col gap-1.5 rounded-2xl border border-line bg-card px-4 py-3.5">
                <div className="flex items-center justify-between">
                  <span className="text-sm font-semibold">{new Date(r.checkin_date + 'T00:00:00').toLocaleDateString('en-US', { weekday: 'short', month: 'short', day: 'numeric' })}</span>
                  <span className="flex items-center gap-2 text-xs text-muted">
                    {r.stayed_clean === true && <span className="rounded-full bg-gold/15 px-2 py-0.5 font-semibold text-gold">Clean</span>}
                    {r.stayed_clean === false && <span className="rounded-full bg-sunrise/15 px-2 py-0.5 font-semibold text-sunrise">Slipped</span>}
                    <span className="flex items-center gap-1"><span className="h-2.5 w-2.5 rounded-full" style={{ background: MOOD_COLORS[r.mood - 1] }} />{MOOD_LABELS[r.mood - 1]}</span>
                  </span>
                </div>
                {r.gratitude && <p className="text-sm text-ink">Grateful for: <span className="text-muted">{r.gratitude}</span></p>}
                {r.note && <p className="whitespace-pre-wrap text-sm leading-relaxed text-muted">{r.note}</p>}
              </li>
            ))}
          </ul>
        )}
      </div>
    </div>
  )
}

export default function CheckInHistoryPage() {
  return (
    <PinGate>
      <HistoryInner />
    </PinGate>
  )
}
