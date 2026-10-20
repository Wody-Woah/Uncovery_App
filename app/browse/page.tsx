'use client'

import { useEffect, useRef, useState } from 'react'
import Link from 'next/link'
import { useRouter } from 'next/navigation'
import { supabase } from '@/lib/supabaseClient'
import { MONTHS, daysInMonth } from '@/lib/constants'
import { getTodayET } from '@/lib/getTodayET'
import { useSession } from '@/components/SessionProvider'
import { ChevronLeftIcon, ChevronRightIcon } from '@/components/icons'

const DAY_HEADERS = ['Su', 'Mo', 'Tu', 'We', 'Th', 'Fr', 'Sa']

export default function BrowsePage() {
  const router = useRouter()
  const { user } = useSession()
  const today = getTodayET()
  const [viewMonth, setViewMonth] = useState(today.month)
  const [read, setRead] = useState<Set<string>>(new Set())
  const [saved, setSaved] = useState<Set<string>>(new Set())
  const [journaled, setJournaled] = useState<Set<string>>(new Set())
  const touchStartX = useRef<number | null>(null)

  useEffect(() => {
    if (user === undefined) return
    if (user === null) { window.location.href = '/login'; return }
    const userId = user.id
    Promise.all([
      supabase.from('devotion_reads').select('month, day').eq('user_id', userId).limit(2000),
      supabase.from('bookmarks').select('month, day').eq('user_id', userId),
      supabase.from('devotion_notes').select('month, day').eq('user_id', userId),
    ]).then(([r, b, n]) => {
      const key = (x: { month: number; day: number }) => `${x.month}-${x.day}`
      setRead(new Set((r.data ?? []).map(key)))
      setSaved(new Set((b.data ?? []).map(key)))
      setJournaled(new Set((n.data ?? []).map(key)))
    })
  }, [user])

  const total = daysInMonth(viewMonth)
  const startOffset = new Date(today.year, viewMonth - 1, 1).getDay()
  const cells: (number | null)[] = [...Array(startOffset).fill(null), ...Array.from({ length: total }, (_, i) => i + 1)]
  while (cells.length % 7 !== 0) cells.push(null)

  function prev() { setViewMonth((m) => (m === 1 ? 12 : m - 1)) }
  function next() { setViewMonth((m) => (m === 12 ? 1 : m + 1)) }

  const monthReads = Array.from(read).filter((k) => k.startsWith(`${viewMonth}-`)).length

  return (
    <div className="pt-1 space-y-3">
      <div className="flex items-center gap-2 pb-1">
        <Link href="/journey" aria-label="Back to journey" className="-ml-2 flex h-10 w-10 items-center justify-center rounded-xl text-ink"><ChevronLeftIcon /></Link>
        <div className="flex flex-col gap-0.5">
          <h1 className="font-display text-[26px] font-semibold leading-[1.2] text-ink">Calendar</h1>
          <p className="text-[13px] text-muted">Catch up on a missed day, read ahead, or revisit one.</p>
        </div>
      </div>

      <div
        className="select-none rounded-2xl border border-line bg-card px-4 py-4"
        onTouchStart={(e) => { touchStartX.current = e.touches[0].clientX }}
        onTouchEnd={(e) => {
          if (touchStartX.current === null) return
          const diff = touchStartX.current - e.changedTouches[0].clientX
          if (Math.abs(diff) > 50) diff > 0 ? next() : prev()
          touchStartX.current = null
        }}
      >
        <div className="mb-3 flex items-center justify-between">
          <button onClick={prev} aria-label="Previous month" className="flex h-9 w-9 items-center justify-center rounded-lg text-link"><ChevronLeftIcon size={18} /></button>
          <div className="text-center">
            <span className="font-display text-[17px] font-semibold text-ink">{MONTHS[viewMonth - 1]}</span>
            <span className="block text-[11px] text-muted">{monthReads} of {total} read</span>
          </div>
          <button onClick={next} aria-label="Next month" className="flex h-9 w-9 items-center justify-center rounded-lg text-link"><ChevronRightIcon size={18} /></button>
        </div>
        <div className="mb-1 grid grid-cols-7">
          {DAY_HEADERS.map((h) => <div key={h} className="py-1 text-center text-[10px] uppercase tracking-wider text-muted">{h}</div>)}
        </div>
        <div className="grid grid-cols-7 gap-y-1.5">
          {cells.map((d, i) => {
            if (!d) return <div key={i} />
            const k = `${viewMonth}-${d}`
            const isToday = viewMonth === today.month && d === today.day
            const isRead = read.has(k)
            return (
              <button key={i} onClick={() => router.push(`/devotion/${viewMonth}/${d}`)} className="mx-auto flex flex-col items-center gap-0.5">
                <span className={`flex h-9 w-9 items-center justify-center rounded-full text-sm ${isRead ? 'bg-accent font-semibold text-white' : isToday ? 'border-2 border-accent font-semibold text-ink' : 'text-ink'}`}>{d}</span>
                <span className="flex h-1.5 gap-0.5">
                  {saved.has(k) && <span className="h-1.5 w-1.5 rounded-full bg-gold" />}
                  {journaled.has(k) && <span className="h-1.5 w-1.5 rounded-full bg-sunrise" />}
                </span>
              </button>
            )
          })}
        </div>
        <div className="mt-3 flex items-center justify-center gap-4 border-t border-line pt-3 text-[11px] text-muted">
          <span className="flex items-center gap-1.5"><span className="h-2.5 w-2.5 rounded-full bg-accent" />read</span>
          <span className="flex items-center gap-1.5"><span className="h-2 w-2 rounded-full bg-gold" />saved</span>
          <span className="flex items-center gap-1.5"><span className="h-2 w-2 rounded-full bg-sunrise" />journaled</span>
        </div>
      </div>
    </div>
  )
}
