'use client'

import { useCallback, useEffect, useMemo, useRef, useState } from 'react'
import Link from 'next/link'
import { useRouter } from 'next/navigation'
import { supabase } from '@/lib/supabaseClient'
import { getTodayET, getETDateString } from '@/lib/getTodayET'
import { MONTHS } from '@/lib/constants'
import { dayOfYear } from '@/lib/dates'
import { readMinutes, splitParagraphs } from '@/lib/devotionUtils'
import { renderShareCard, sharePng } from '@/lib/shareImage'
import type { Devotion } from '@/lib/types'
import { useSession } from '@/components/SessionProvider'
import { useTheme } from '@/components/ThemeProvider'
import SafetyAwareTextarea from '@/components/SafetyAwareTextarea'
import { ArrowRightIcon, BookmarkIcon, ChevronLeftIcon, PlayIcon, StopIcon } from '@/components/icons'

type Props = {
  month: number
  day: number
  /** True when this is the book's day in Eastern Time: reading counts toward the streak. */
  isToday: boolean
}

type Highlight = { id: string; selected_text: string }

function renderWithHighlights(text: string, highlights: string[]) {
  if (highlights.length === 0) return text
  const parts: Array<{ t: string; mark: boolean }> = [{ t: text, mark: false }]
  for (const h of highlights) {
    if (!h) continue
    for (let i = 0; i < parts.length; i++) {
      const p = parts[i]
      if (p.mark) continue
      const idx = p.t.indexOf(h)
      if (idx === -1) continue
      const before = p.t.slice(0, idx)
      const after = p.t.slice(idx + h.length)
      const replacement: Array<{ t: string; mark: boolean }> = []
      if (before) replacement.push({ t: before, mark: false })
      replacement.push({ t: h, mark: true })
      if (after) replacement.push({ t: after, mark: false })
      parts.splice(i, 1, ...replacement)
      i += replacement.length - 1
    }
  }
  return parts.map((p, i) => (p.mark ? <mark key={i}>{p.t}</mark> : <span key={i}>{p.t}</span>))
}

export default function DevotionReader({ month, day, isToday }: Props) {
  const router = useRouter()
  const { user } = useSession()
  const { textSize, setTextSize } = useTheme()
  const [devotion, setDevotion] = useState<Devotion | null>(null)
  const [themeTitle, setThemeTitle] = useState<string | null>(null)
  const [loading, setLoading] = useState(true)
  const [notFound, setNotFound] = useState(false)
  const [bookmarked, setBookmarked] = useState(false)
  const [marked, setMarked] = useState(false)
  const [highlights, setHighlights] = useState<Highlight[]>([])
  const [progress, setProgress] = useState(0)
  const [speaking, setSpeaking] = useState(false)
  const [toolbar, setToolbar] = useState<{ x: number; y: number; text: string } | null>(null)
  const [noteFor, setNoteFor] = useState<string | null>(null)
  const [noteText, setNoteText] = useState('')
  const [savingNote, setSavingNote] = useState(false)
  const [toast, setToast] = useState<string | null>(null)
  const bodyRef = useRef<HTMLDivElement>(null)
  const sentinelRef = useRef<HTMLDivElement>(null)
  const markingRef = useRef(false)

  const { year } = getTodayET()
  const todayStr = getETDateString()

  useEffect(() => {
    if (user === undefined) return
    if (user === null) { window.location.href = '/login'; return }
    const userId = user.id
    async function load() {
      try {
        const [devRes, themeRes, bmRes, readRes, hlRes] = await Promise.all([
          supabase.from('devotions').select('*').eq('month', month).eq('day', day).eq('published', true).maybeSingle(),
          supabase.from('month_themes').select('theme_title').eq('month', month).maybeSingle(),
          supabase.from('bookmarks').select('month').eq('user_id', userId).eq('month', month).eq('day', day).maybeSingle(),
          supabase.from('devotion_reads').select('read_on').eq('user_id', userId).eq('month', month).eq('day', day).eq('year', year).maybeSingle(),
          supabase.from('devotion_notes').select('id, selected_text').eq('user_id', userId).eq('month', month).eq('day', day).not('selected_text', 'is', null),
        ])
        if (!devRes.data) { setNotFound(true); return }
        setDevotion(devRes.data as Devotion)
        setThemeTitle(themeRes.data?.theme_title ?? null)
        setBookmarked(!!bmRes.data)
        if (readRes.data && (!isToday || readRes.data.read_on === todayStr)) setMarked(true)
        setHighlights(((hlRes.data ?? []) as Highlight[]).filter((h) => h.selected_text))
      } catch {
        setNotFound(true)
      } finally {
        setLoading(false)
      }
    }
    load()
  // eslint-disable-next-line react-hooks/exhaustive-deps
  }, [user, month, day])

  // Reading progress from window scroll
  useEffect(() => {
    function onScroll() {
      const doc = document.documentElement
      const max = doc.scrollHeight - window.innerHeight
      setProgress(max <= 0 ? 1 : Math.min(1, Math.max(0, window.scrollY / max)))
    }
    onScroll()
    window.addEventListener('scroll', onScroll, { passive: true })
    window.addEventListener('resize', onScroll)
    return () => { window.removeEventListener('scroll', onScroll); window.removeEventListener('resize', onScroll) }
  }, [loading])

  useEffect(() => { window.scrollTo(0, 0) }, [month, day])

  // Mark as read when the end of the reading scrolls into view
  const markRead = useCallback(async () => {
    if (!user || marked || markingRef.current) return
    markingRef.current = true
    if (isToday) {
      const { error } = await supabase
        .from('devotion_reads')
        .upsert({ user_id: user.id, month, day, year, read_on: todayStr }, { onConflict: 'user_id,month,day,year' })
      if (!error) setMarked(true)
    } else {
      const { error } = await supabase.from('devotion_reads').insert({ user_id: user.id, month, day, year, read_on: todayStr })
      if (!error || error.code === '23505') setMarked(true)
    }
    markingRef.current = false
  }, [user, marked, isToday, month, day, year, todayStr])

  useEffect(() => {
    if (loading || marked) return
    const el = sentinelRef.current
    if (!el) return
    const observer = new IntersectionObserver((entries) => {
      if (entries[0].isIntersecting) { markRead(); observer.disconnect() }
    }, { threshold: 0.5 })
    observer.observe(el)
    return () => observer.disconnect()
  }, [loading, marked, markRead])

  // Selection toolbar
  useEffect(() => {
    function onSelection() {
      const sel = window.getSelection()
      const body = bodyRef.current
      if (!sel || sel.isCollapsed || !body || sel.rangeCount === 0) { setToolbar(null); return }
      const range = sel.getRangeAt(0)
      if (!body.contains(range.commonAncestorContainer)) { setToolbar(null); return }
      const text = sel.toString().trim()
      if (text.length < 3) { setToolbar(null); return }
      const rect = range.getBoundingClientRect()
      setToolbar({ x: rect.left + rect.width / 2, y: rect.top + window.scrollY - 52, text })
    }
    document.addEventListener('selectionchange', onSelection)
    return () => document.removeEventListener('selectionchange', onSelection)
  }, [])

  // Stop speech on unmount
  useEffect(() => () => { if (typeof speechSynthesis !== 'undefined') speechSynthesis.cancel() }, [])

  function showToast(msg: string) {
    setToast(msg)
    setTimeout(() => setToast(null), 2200)
  }

  async function toggleBookmark() {
    if (!user) return
    if (bookmarked) {
      setBookmarked(false)
      await supabase.from('bookmarks').delete().eq('user_id', user.id).eq('month', month).eq('day', day)
    } else {
      setBookmarked(true)
      const { error } = await supabase.from('bookmarks').insert({ user_id: user.id, month, day })
      if (error && error.code !== '23505') setBookmarked(false)
    }
  }

  async function saveHighlight(text: string) {
    if (!user) return
    const { data } = await supabase
      .from('devotion_notes')
      .insert({ user_id: user.id, month, day, note: null, selected_text: text })
      .select('id, selected_text')
      .single()
    if (data) setHighlights((h) => [...h, data as Highlight])
    window.getSelection()?.removeAllRanges()
    setToolbar(null)
    showToast('Highlighted')
  }

  async function saveNote() {
    if (!user || !noteFor || !noteText.trim()) return
    setSavingNote(true)
    const { data } = await supabase
      .from('devotion_notes')
      .insert({ user_id: user.id, month, day, note: noteText.trim(), selected_text: noteFor })
      .select('id, selected_text')
      .single()
    if (data) setHighlights((h) => [...h, data as Highlight])
    setSavingNote(false)
    setNoteFor(null)
    setNoteText('')
    showToast('Saved to your journal')
  }

  async function shareImage(quote: string) {
    if (!devotion) return
    try {
      const blob = await renderShareCard({ quote, title: devotion.title, reference: devotion.verse_reference })
      const result = await sharePng(blob, 'uncovery-devotion.png', `${devotion.title} — The Uncovery Devotional`)
      if (result === 'downloaded') showToast('Image saved')
    } catch {
      showToast('Could not create the image')
    }
    window.getSelection()?.removeAllRanges()
    setToolbar(null)
  }

  function toggleListen() {
    if (!devotion || typeof speechSynthesis === 'undefined') return
    if (speaking) { speechSynthesis.cancel(); setSpeaking(false); return }
    const text = [devotion.title, devotion.verse_text ?? '', devotion.verse_reference, devotion.body, devotion.prayer ? `A prayer. ${devotion.prayer}` : ''].filter(Boolean).join('. \n')
    const u = new SpeechSynthesisUtterance(text)
    u.rate = 0.95
    u.onend = () => setSpeaking(false)
    u.onerror = () => setSpeaking(false)
    speechSynthesis.cancel()
    speechSynthesis.speak(u)
    setSpeaking(true)
  }

  function cycleTextSize() {
    setTextSize(((textSize + 1) % 3) as 0 | 1 | 2)
  }

  function goBack() {
    if (window.history.length > 1) router.back()
    else router.push('/today')
  }

  const paragraphs = useMemo(() => (devotion ? splitParagraphs(devotion.body) : []), [devotion])
  const highlightTexts = highlights.map((h) => h.selected_text)
  const minutes = devotion ? readMinutes(devotion.body) : 0
  const minutesLeft = Math.max(0, Math.ceil(minutes * (1 - progress)))

  if (loading) {
    return (
      <div className="min-h-screen bg-paper animate-pulse">
        <div className="safe-top px-3.5 pb-2 flex items-center justify-between"><div className="h-10 w-10 rounded-xl bg-card" /><div className="h-3 w-36 rounded bg-card" /><div className="h-10 w-20 rounded-xl bg-card" /></div>
        <div className="px-6 pt-6 space-y-4"><div className="h-3 w-28 rounded bg-card" /><div className="h-8 w-3/4 rounded bg-card" /><div className="h-24 rounded-xl bg-card" /><div className="space-y-2">{[0, 1, 2, 3].map((i) => <div key={i} className="h-4 rounded bg-card" />)}</div></div>
      </div>
    )
  }

  if (notFound || !devotion) {
    return (
      <div className="min-h-screen bg-paper">
        <div className="safe-top px-3.5 pb-2 flex items-center">
          <button onClick={goBack} aria-label="Back" className="flex h-10 w-10 items-center justify-center rounded-xl text-ink"><ChevronLeftIcon /></button>
        </div>
        <div className="px-6 py-16 text-center text-sm text-muted">No devotion found for {MONTHS[month - 1]} {day}.</div>
      </div>
    )
  }

  return (
    <div className="min-h-screen bg-paper text-ink">
      {/* Top bar */}
      <div className="sticky top-0 z-20 bg-paper">
        <div className="mx-auto max-w-reading safe-top px-3.5 pb-2 flex items-center justify-between">
          <button onClick={goBack} aria-label="Back" className="flex h-10 w-10 items-center justify-center rounded-xl text-ink"><ChevronLeftIcon /></button>
          <span className="eyebrow text-[12px] text-muted">{MONTHS[month - 1]} {day} · Day {dayOfYear(month, day)}</span>
          <div className="flex gap-0.5">
            <button onClick={cycleTextSize} aria-label="Text size" className="h-10 w-10 rounded-xl font-display text-[17px] text-ink">Aa</button>
            <button onClick={toggleBookmark} aria-label={bookmarked ? 'Remove bookmark' : 'Save'} className={`flex h-10 w-10 items-center justify-center rounded-xl ${bookmarked ? 'text-accent' : 'text-ink'}`}>
              <BookmarkIcon filled={bookmarked} />
            </button>
          </div>
        </div>
        <div className="mx-auto max-w-reading px-5">
          <div className="h-[3px] overflow-hidden rounded-sm bg-steel/15">
            <div className="h-full transition-[width] duration-150" style={{ width: `${Math.round(progress * 100)}%`, background: 'var(--c-progress)' }} />
          </div>
        </div>
      </div>

      {/* Reading column */}
      <article className="mx-auto max-w-reading px-6 pt-6 pb-32 flex flex-col gap-[18px]">
        <div className="flex flex-col gap-2">
          <p className="eyebrow text-[12px] text-accent">{themeTitle ? `${themeTitle} · ` : ''}{MONTHS[month - 1]}</p>
          <h1 className="font-display font-semibold text-[28px] leading-[1.2] text-ink" style={{ textWrap: 'balance' }}>{devotion.title}</h1>
        </div>

        {devotion.verse_text && (
          <blockquote className="flex flex-col gap-1.5 rounded-r-xl bg-card px-4 py-3.5" style={{ borderLeft: '3px solid var(--c-verse-rule)' }}>
            <p className="font-display italic text-[16.5px] leading-[1.6] text-ink">{devotion.verse_text}</p>
            <cite className="not-italic eyebrow text-[12px] tracking-[.08em] text-muted">{devotion.verse_reference}</cite>
          </blockquote>
        )}
        {!devotion.verse_text && <p className="eyebrow text-[12px] text-muted">{devotion.verse_reference}</p>}

        <div ref={bodyRef} className="reading-body flex flex-col gap-3.5">
          {paragraphs.map((p, i) => (
            <p key={i}>{renderWithHighlights(p, highlightTexts)}</p>
          ))}
        </div>

        {devotion.prayer && (
          <div className="mt-2 flex flex-col gap-2 rounded-2xl border border-line bg-card px-[18px] py-4">
            <span className="eyebrow text-accent">Prayer</span>
            <p className="font-display italic text-[16px] leading-[1.7] text-ink">{devotion.prayer}</p>
          </div>
        )}

        {/* End-of-reading sentinel */}
        <div ref={sentinelRef} className="py-2 text-center">
          {marked ? (
            <Link href={`/reflect/${month}/${day}`} className="inline-flex h-12 w-full items-center justify-center gap-2 rounded-xl bg-navy text-white font-semibold text-sm">
              {isToday ? 'Reflect on today' : 'Reflect'} <ArrowRightIcon />
            </Link>
          ) : (
            <p className="text-xs text-muted/70">{isToday ? 'Read to the end to count today toward your streak.' : 'Read to the end to mark this day.'}</p>
          )}
        </div>
      </article>

      {/* Selection toolbar */}
      {toolbar && (
        <div
          className="absolute z-30 flex -translate-x-1/2 gap-0.5 rounded-xl bg-[#2B2A28] p-1.5 text-white shadow-[0_8px_24px_rgba(0,0,0,.25)]"
          style={{ left: Math.min(Math.max(toolbar.x, 130), window.innerWidth - 130), top: Math.max(toolbar.y, 8) }}
          onMouseDown={(e) => e.preventDefault()}
        >
          <button onClick={() => saveHighlight(toolbar.text)} className="flex items-center gap-1.5 rounded-lg px-3 py-2 text-xs font-semibold">
            <span className="inline-block h-3 w-3 rounded-full bg-[#FBE9A8]" />Highlight
          </button>
          <button onClick={() => { setNoteFor(toolbar.text); setToolbar(null); window.getSelection()?.removeAllRanges() }} className="rounded-lg px-3 py-2 text-xs font-semibold">Note</button>
          <button onClick={() => shareImage(toolbar.text)} className="rounded-lg px-3 py-2 text-xs font-semibold">Share image</button>
        </div>
      )}

      {/* Bottom reading bar */}
      <div className="fixed bottom-0 inset-x-0 z-20 border-t border-line bg-paper">
        <div className="mx-auto max-w-reading flex items-center justify-between gap-3 px-5 pt-3 pb-7">
          <div className="flex gap-2">
            <button onClick={toggleListen} aria-label={speaking ? 'Stop' : 'Listen'} className="flex h-11 items-center gap-2 rounded-xl border border-line-strong bg-card px-3.5 text-[13px] font-semibold text-ink">
              {speaking ? <StopIcon /> : <PlayIcon />}{speaking ? 'Stop' : 'Listen'}
            </button>
            <button onClick={() => shareImage(devotion.verse_text ?? devotion.title)} aria-label="Share" className="flex h-11 w-11 items-center justify-center rounded-xl border border-line-strong bg-card text-ink">
              <svg width="18" height="18" viewBox="0 0 24 24" fill="none" stroke="currentColor" strokeWidth="1.8" strokeLinecap="round" strokeLinejoin="round" aria-hidden><path d="M4 12v8a2 2 0 0 0 2 2h12a2 2 0 0 0 2-2v-8M16 6l-4-4-4 4M12 2v13" /></svg>
            </button>
          </div>
          {marked ? (
            <Link href={`/reflect/${month}/${day}`} className="flex h-11 items-center gap-2 rounded-xl bg-navy px-4 text-sm font-semibold text-white">Reflect <ArrowRightIcon /></Link>
          ) : (
            <span className="text-xs text-muted text-right">{minutesLeft} min left{isToday ? ' · counts toward your streak' : ''}</span>
          )}
        </div>
      </div>

      {/* Note sheet */}
      {noteFor && (
        <div className="fixed inset-0 z-40 flex items-end justify-center bg-black/35" onClick={() => setNoteFor(null)}>
          <div className="w-full max-w-reading rounded-t-2xl bg-card p-5 pb-8 space-y-3" onClick={(e) => e.stopPropagation()}>
            <p className="eyebrow text-accent">Note</p>
            <p className="border-l-2 border-line-strong pl-3 text-sm italic text-muted leading-relaxed line-clamp-3">{noteFor}</p>
            <SafetyAwareTextarea
              value={noteText}
              onChange={setNoteText}
              placeholder="What does this stir in you? Only you can see this."
              rows={4}
              autoFocus
            />
            <div className="flex gap-2.5">
              <button onClick={saveNote} disabled={savingNote || !noteText.trim()} className="h-11 flex-1 rounded-xl bg-steel text-sm font-semibold text-white disabled:opacity-50">{savingNote ? 'Saving…' : 'Save to journal'}</button>
              <button onClick={() => setNoteFor(null)} className="h-11 rounded-xl border border-line-strong bg-card px-4 text-sm font-semibold text-ink">Cancel</button>
            </div>
          </div>
        </div>
      )}

      {toast && (
        <div className="fixed bottom-24 left-1/2 z-50 -translate-x-1/2 rounded-full bg-[#2B2A28] px-4 py-2 text-xs font-semibold text-white shadow-lg">{toast}</div>
      )}
    </div>
  )
}
