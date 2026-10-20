'use client'

import { useEffect, useState } from 'react'
import Link from 'next/link'
import { supabase } from '@/lib/supabaseClient'
import { getUserFlags } from '@/lib/userFlags'
import { useSession } from '@/components/SessionProvider'
import AnimatedCard from '@/components/AnimatedCard'
import { ChevronLeftIcon } from '@/components/icons'

type Update = { id: string; title: string; body: string; pinned: boolean; published_at: string | null; created_at: string }

function preview(body: string, max = 140) {
  const clean = body.replace(/\n+/g, ' ').trim()
  return clean.length > max ? clean.slice(0, max).trimEnd() + '…' : clean
}

export default function UpdatesPage() {
  const { user } = useSession()
  const [updates, setUpdates] = useState<Update[]>([])
  const [readIds, setReadIds] = useState<Set<string>>(new Set())
  const [ready, setReady] = useState(false)

  useEffect(() => {
    if (user === undefined) return
    if (user === null) { window.location.href = '/login'; return }
    const userId = user.id
    Promise.all([
      supabase.from('author_updates').select('id, title, body, pinned, published_at, created_at').eq('published', true).order('pinned', { ascending: false }).order('published_at', { ascending: false, nullsFirst: false }).order('created_at', { ascending: false }),
      getUserFlags(userId),
    ]).then(([res, flags]) => {
      setUpdates((res.data ?? []) as Update[])
      setReadIds(new Set(flags?.read_update_ids ?? []))
      setReady(true)
    })
  }, [user])

  return (
    <div className="pt-1 space-y-3">
      <div className="flex items-center gap-2 pb-1">
        <Link href="/settings" aria-label="Back" className="-ml-2 flex h-10 w-10 items-center justify-center rounded-xl text-ink"><ChevronLeftIcon /></Link>
        <div className="flex flex-col gap-0.5">
          <h1 className="font-display text-[26px] font-semibold leading-[1.2] text-ink">From George</h1>
          <p className="text-[13px] text-muted">Notes to everyone reading along.</p>
        </div>
      </div>
      {!ready ? (
        <div className="space-y-2.5 animate-pulse">{[0, 1, 2].map((i) => <div key={i} className="h-24 rounded-2xl bg-card" />)}</div>
      ) : updates.length === 0 ? (
        <p className="rounded-2xl border border-line bg-card px-6 py-10 text-center text-sm text-muted">No notes yet.</p>
      ) : (
        <ul className="space-y-2.5">
          {updates.map((u, i) => (
            <li key={u.id}>
              <AnimatedCard delay={Math.min(i, 8) * 0.05}>
                <Link href={`/updates/${u.id}`} className="flex flex-col gap-1.5 rounded-2xl border border-line bg-card px-4 py-4 text-ink">
                  <div className="flex items-center justify-between gap-2">
                    <span className="text-[11px] text-muted">{new Date(u.published_at ?? u.created_at).toLocaleDateString('en-US', { month: 'short', day: 'numeric', year: 'numeric' })}{u.pinned ? ' · Pinned' : ''}</span>
                    {!readIds.has(u.id) && <span className="rounded-full bg-accent/15 px-2 py-0.5 text-[11px] font-semibold text-accent">New</span>}
                  </div>
                  <span className="font-display text-[16px] font-semibold leading-[1.35]">{u.title}</span>
                  <span className="text-[13px] leading-relaxed text-muted">{preview(u.body)}</span>
                </Link>
              </AnimatedCard>
            </li>
          ))}
        </ul>
      )}
    </div>
  )
}
