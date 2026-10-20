'use client'

import { useEffect, useState } from 'react'
import Link from 'next/link'
import { supabase } from '@/lib/supabaseClient'
import { useSession } from '@/components/SessionProvider'
import Avatar from '@/components/Avatar'
import { ChevronLeftIcon } from '@/components/icons'

type Blocked = { id: string; display_name: string | null; avatar_url: string | null; since: string }

export default function BlockedPage() {
  const { user } = useSession()
  const [rows, setRows] = useState<Blocked[]>([])
  const [ready, setReady] = useState(false)

  useEffect(() => {
    if (user === undefined) return
    if (user === null) { window.location.href = '/login'; return }
    const uid = user.id
    async function load() {
      const { data } = await supabase.from('blocked_users').select('blocked_id, created_at').eq('user_id', uid).order('created_at', { ascending: false })
      const ids = (data ?? []).map((r: { blocked_id: string }) => r.blocked_id)
      if (ids.length) {
        const { data: profiles } = await supabase.from('profiles').select('id, display_name, avatar_url').in('id', ids)
        const pmap = new Map((profiles ?? []).map((p: { id: string; display_name: string | null; avatar_url: string | null }) => [p.id, p]))
        setRows((data ?? []).map((r: { blocked_id: string; created_at: string }) => ({
          id: r.blocked_id,
          display_name: pmap.get(r.blocked_id)?.display_name ?? 'Member',
          avatar_url: pmap.get(r.blocked_id)?.avatar_url ?? null,
          since: r.created_at,
        })))
      }
      setReady(true)
    }
    load()
  }, [user])

  async function unblock(id: string) {
    if (!user) return
    setRows((r) => r.filter((x) => x.id !== id))
    await supabase.from('blocked_users').delete().eq('user_id', user.id).eq('blocked_id', id)
  }

  return (
    <div className="pt-1 space-y-3">
      <div className="flex items-center gap-2 pb-1">
        <Link href="/settings" aria-label="Back to settings" className="-ml-2 flex h-10 w-10 items-center justify-center rounded-xl text-ink"><ChevronLeftIcon /></Link>
        <div className="flex flex-col gap-0.5">
          <h1 className="font-display text-[26px] font-semibold leading-[1.2] text-ink">Blocked people</h1>
          <p className="text-[13px] text-muted">You never see their messages. They are not told.</p>
        </div>
      </div>
      {!ready ? (
        <div className="h-24 rounded-2xl bg-card animate-pulse" />
      ) : rows.length === 0 ? (
        <p className="rounded-2xl border border-line bg-card px-6 py-10 text-center text-sm text-muted">Nobody is blocked. Long-press a message in any group to block its author.</p>
      ) : (
        <div className="divide-y divide-line rounded-2xl border border-line bg-card px-4">
          {rows.map((r) => (
            <div key={r.id} className="flex items-center gap-3 py-3">
              <Avatar avatarUrl={r.avatar_url} displayName={r.display_name} size="sm" />
              <span className="flex flex-1 flex-col"><span className="text-sm font-medium text-ink">{r.display_name}</span><span className="text-xs text-muted">Blocked {new Date(r.since).toLocaleDateString('en-US', { month: 'short', day: 'numeric' })}</span></span>
              <button onClick={() => unblock(r.id)} className="text-xs font-semibold text-link">Unblock</button>
            </div>
          ))}
        </div>
      )}
    </div>
  )
}
