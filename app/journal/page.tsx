'use client'

import { useEffect, useState } from 'react'
import Link from 'next/link'
import { supabase } from '@/lib/supabaseClient'
import { MONTHS } from '@/lib/constants'
import { getTodayET } from '@/lib/getTodayET'
import { GENERIC_QUESTION } from '@/lib/devotionUtils'
import { useSession } from '@/components/SessionProvider'
import AnimatedCard from '@/components/AnimatedCard'
import PinGate from '@/components/PinGate'
import SafetyAwareTextarea from '@/components/SafetyAwareTextarea'
import { BookmarkIcon, ChevronRightIcon, HeartIcon, PlusIcon } from '@/components/icons'

type JournalNote = {
  id: string
  month: number
  day: number
  note: string | null
  selected_text: string | null
  created_at: string
}

function JournalInner() {
  const { user } = useSession()
  const [ready, setReady] = useState(false)
  const [notes, setNotes] = useState<JournalNote[]>([])
  const [question, setQuestion] = useState(GENERIC_QUESTION)
  const [showNew, setShowNew] = useState(false)
  const [newText, setNewText] = useState('')
  const [saving, setSaving] = useState(false)
  const [editingId, setEditingId] = useState<string | null>(null)
  const [editText, setEditText] = useState('')
  const [confirmDeleteId, setConfirmDeleteId] = useState<string | null>(null)
  const [checkinCount, setCheckinCount] = useState<number | null>(null)
  const { month, day } = getTodayET()

  useEffect(() => {
    if (user === undefined) return
    if (user === null) { window.location.href = '/login'; return }
    const userId = user.id
    async function load() {
      const [notesRes, devRes] = await Promise.all([
        supabase.from('devotion_notes').select('id, month, day, note, selected_text, created_at').eq('user_id', userId).order('created_at', { ascending: false }),
        supabase.from('devotions').select('reflection_question').eq('month', month).eq('day', day).maybeSingle(),
      ])
      setNotes((notesRes.data ?? []) as JournalNote[])
      if (devRes.data?.reflection_question) setQuestion(devRes.data.reflection_question)
      try {
        const { count } = await supabase.from('check_ins').select('*', { count: 'exact', head: true }).eq('user_id', userId)
        setCheckinCount(count ?? 0)
      } catch {}
      setReady(true)
    }
    load()
  // eslint-disable-next-line react-hooks/exhaustive-deps
  }, [user])

  async function saveNew() {
    if (!user || !newText.trim() || saving) return
    setSaving(true)
    // Entries are tagged with the book's day (ET) so they line up with the devotion they belong to.
    const { data } = await supabase
      .from('devotion_notes')
      .insert({ user_id: user.id, month, day, note: newText.trim(), selected_text: question })
      .select('id, month, day, note, selected_text, created_at')
      .single()
    if (data) setNotes((prev) => [data as JournalNote, ...prev])
    setNewText('')
    setShowNew(false)
    setSaving(false)
  }

  async function saveEdit(id: string) {
    if (!editText.trim()) return
    await supabase.from('devotion_notes').update({ note: editText.trim() }).eq('id', id)
    setNotes((prev) => prev.map((n) => (n.id === id ? { ...n, note: editText.trim() } : n)))
    setEditingId(null)
  }

  async function remove(id: string) {
    await supabase.from('devotion_notes').delete().eq('id', id)
    setNotes((prev) => prev.filter((n) => n.id !== id))
    setConfirmDeleteId(null)
  }

  if (!ready) {
    return <div className="pt-1 space-y-3 animate-pulse"><div className="h-7 w-32 rounded bg-card" /><div className="h-12 rounded-2xl bg-card" />{[0, 1, 2].map((i) => <div key={i} className="h-28 rounded-2xl bg-card" />)}</div>
  }

  return (
    <div className="pt-1 space-y-3">
      <div className="flex items-end justify-between pb-1">
        <div className="flex flex-col gap-0.5">
          <h1 className="font-display text-[26px] font-semibold leading-[1.2] text-ink">Journal</h1>
          <p className="text-[13px] text-muted">Private. Only you can see this.</p>
        </div>
        <button onClick={() => setShowNew(true)} aria-label="New entry" className="flex h-11 w-11 items-center justify-center rounded-[14px] bg-steel text-white"><PlusIcon /></button>
      </div>

      {/* New entry seeded with today's question */}
      {showNew && (
        <AnimatedCard>
          <div className="flex flex-col gap-3 rounded-2xl border border-line bg-card px-4 py-4">
            <span className="eyebrow text-accent">Today&apos;s question</span>
            <p className="font-display text-[16px] leading-[1.5] text-ink">{question}</p>
            <SafetyAwareTextarea value={newText} onChange={setNewText} rows={5} autoFocus placeholder="Write a few honest lines…" />
            <div className="flex gap-2.5">
              <button onClick={saveNew} disabled={saving || !newText.trim()} className="h-11 flex-1 rounded-xl bg-steel text-sm font-semibold text-white disabled:opacity-50">{saving ? 'Saving…' : 'Save entry'}</button>
              <button onClick={() => { setShowNew(false); setNewText('') }} className="h-11 rounded-xl border border-line-strong px-4 text-sm font-semibold text-ink">Cancel</button>
            </div>
          </div>
        </AnimatedCard>
      )}

      {/* Shortcuts */}
      <div className="grid grid-cols-2 gap-2.5">
        <Link href="/checkin/history" className="flex items-center gap-2.5 rounded-2xl border border-line bg-card px-3.5 py-3 text-ink">
          <span className="flex h-8 w-8 items-center justify-center rounded-lg bg-gold/15 text-gold"><HeartIcon size={16} /></span>
          <span className="flex flex-col"><span className="text-[13px] font-semibold">Check-ins</span><span className="text-[11px] text-muted">{checkinCount === null ? 'Evening history' : `${checkinCount} so far`}</span></span>
        </Link>
        <Link href="/bookmarks" className="flex items-center gap-2.5 rounded-2xl border border-line bg-card px-3.5 py-3 text-ink">
          <span className="flex h-8 w-8 items-center justify-center rounded-lg bg-accent/15 text-accent"><BookmarkIcon size={16} /></span>
          <span className="flex flex-col"><span className="text-[13px] font-semibold">Bookmarks</span><span className="text-[11px] text-muted">Saved devotions</span></span>
        </Link>
      </div>

      {notes.length === 0 && !showNew ? (
        <AnimatedCard>
          <div className="flex flex-col gap-3 rounded-2xl border border-line bg-card px-6 py-10 text-center">
            <h2 className="font-display text-xl font-semibold text-ink">A place for what stirs</h2>
            <p className="text-sm leading-relaxed text-muted">Highlight a line while reading, answer the day&apos;s question after it, or tap + to write anything. Nothing here is visible to anyone else.</p>
          </div>
        </AnimatedCard>
      ) : (
        <ul className="space-y-2.5">
          {notes.map((n, index) => (
            <li key={n.id}>
              <AnimatedCard delay={Math.min(index, 8) * 0.05}>
                <div className="flex flex-col gap-2.5 rounded-2xl border border-line bg-card px-4 py-4">
                  <div className="flex items-center justify-between gap-2">
                    <Link href={`/devotion/${n.month}/${n.day}`} className="flex items-center gap-1 eyebrow text-accent">{MONTHS[n.month - 1]} {n.day}<ChevronRightIcon size={12} /></Link>
                    <span className="text-[11px] text-muted">{new Date(n.created_at).toLocaleDateString('en-US', { month: 'short', day: 'numeric', year: 'numeric' })}</span>
                  </div>
                  {n.selected_text && (
                    <p className={`border-l-2 border-line-strong pl-3 text-[13px] leading-relaxed text-muted ${n.note ? 'italic' : 'font-display text-[15px] text-ink'}`}>{n.selected_text}</p>
                  )}
                  {editingId === n.id ? (
                    <div className="space-y-2">
                      <SafetyAwareTextarea value={editText} onChange={setEditText} rows={4} autoFocus />
                      <div className="flex justify-end gap-2">
                        <button onClick={() => setEditingId(null)} className="h-9 rounded-lg border border-line-strong px-3 text-xs font-semibold text-ink">Cancel</button>
                        <button onClick={() => saveEdit(n.id)} className="h-9 rounded-lg bg-steel px-3 text-xs font-semibold text-white">Save</button>
                      </div>
                    </div>
                  ) : (
                    n.note && <p className="whitespace-pre-wrap text-[15px] leading-relaxed text-ink">{n.note}</p>
                  )}
                  {editingId !== n.id && (
                    <div className="flex items-center gap-3 pt-0.5 text-xs">
                      {n.note && <button onClick={() => { setEditingId(n.id); setEditText(n.note ?? '') }} className="font-semibold text-link">Edit</button>}
                      {confirmDeleteId === n.id ? (
                        <span className="ml-auto flex items-center gap-2"><span className="text-muted">Delete?</span><button onClick={() => remove(n.id)} className="font-semibold text-[#B3382C]">Yes</button><button onClick={() => setConfirmDeleteId(null)} className="text-muted">No</button></span>
                      ) : (
                        <button onClick={() => setConfirmDeleteId(n.id)} className="ml-auto text-muted">Delete</button>
                      )}
                    </div>
                  )}
                </div>
              </AnimatedCard>
            </li>
          ))}
        </ul>
      )}
    </div>
  )
}

export default function JournalPage() {
  return (
    <PinGate>
      <JournalInner />
    </PinGate>
  )
}
