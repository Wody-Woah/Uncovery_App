'use client'

import { useEffect, useState } from 'react'
import { useParams } from 'next/navigation'
import Link from 'next/link'
import { supabase } from '@/lib/supabaseClient'
import { getUserFlags, updateUserFlags } from '@/lib/userFlags'
import { useSession } from '@/components/SessionProvider'
import AnimatedCard from '@/components/AnimatedCard'
import { ChevronLeftIcon } from '@/components/icons'

type AuthorUpdate = { id: string; title: string; body: string; published: boolean; published_at: string | null; created_at: string }

export default function UpdateDetailPage() {
  const params = useParams()
  const id = params.id as string
  const { user, isAdmin } = useSession()
  const [update, setUpdate] = useState<AuthorUpdate | null>(null)
  const [loading, setLoading] = useState(true)

  useEffect(() => {
    if (user === undefined) return
    if (user === null) { window.location.href = '/login'; return }
    const userId = user.id
    async function load() {
      const query = supabase.from('author_updates').select('id, title, body, published, published_at, created_at').eq('id', id)
      const { data } = await (isAdmin ? query : query.eq('published', true)).maybeSingle()
      if (data) {
        setUpdate(data as AuthorUpdate)
        const flags = await getUserFlags(userId)
        const ids = flags?.read_update_ids ?? []
        if (!ids.includes(id)) await updateUserFlags(userId, { read_update_ids: [...ids, id] })
      }
      setLoading(false)
    }
    load()
  }, [id, user, isAdmin])

  return (
    <div className="pt-1 space-y-3">
      <Link href="/updates" className="-ml-2 inline-flex h-10 items-center gap-1 pr-2 text-sm font-medium text-link"><ChevronLeftIcon size={18} />All notes</Link>
      {loading ? (
        <div className="h-64 rounded-2xl bg-card animate-pulse" />
      ) : !update ? (
        <p className="rounded-2xl border border-line bg-card px-6 py-10 text-center text-sm text-muted">Note not found.</p>
      ) : (
        <AnimatedCard>
          <article className="flex flex-col gap-4 rounded-2xl border border-line bg-card px-5 py-5">
            <div>
              <p className="eyebrow text-accent">From George</p>
              <h1 className="mt-1.5 font-display text-[24px] font-semibold leading-[1.25] text-ink">{update.title}</h1>
              <p className="mt-1 text-xs text-muted">{new Date(update.published_at ?? update.created_at).toLocaleDateString('en-US', { month: 'long', day: 'numeric', year: 'numeric' })}</p>
            </div>
            <div className="reading-body whitespace-pre-wrap" style={{ fontSize: 'calc(var(--reading-size) - 1.5px)' }}>{update.body}</div>
          </article>
        </AnimatedCard>
      )}
    </div>
  )
}
