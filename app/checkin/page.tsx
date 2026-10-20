'use client'

import { useEffect, useMemo, useState } from 'react'
import Link from 'next/link'
import { useRouter } from 'next/navigation'
import { supabase } from '@/lib/supabaseClient'
import { addDays, getLocalDateString } from '@/lib/dates'
import { findSafetyMatch } from '@/lib/safetyPhrases'
import { useSession } from '@/components/SessionProvider'
import PinGate from '@/components/PinGate'
import SafetyCard from '@/components/SafetyCard'
import { CloseIcon } from '@/components/icons'

const MOODS = [
  { value: 1, label: 'Rough', color: '#B26A5C' },
  { value: 2, label: 'Low', color: '#C98A5E' },
  { value: 3, label: 'Okay', color: '#E0B35A' },
  { value: 4, label: 'Good', color: '#8FB38A' },
  { value: 5, label: 'Strong', color: '#6FA3C7' },
]

type Past = { checkin_date: string; mood: number }

function CheckInInner() {
  const router = useRouter()
  const { user, profile } = useSession()
  const [ready, setReady] = useState(false)
  const [existing, setExisting] = useState(false)
  const [stayedClean, setStayedClean] = useState<boolean | null>(null)
  const [mood, setMood] = useState<number | null>(null)
  const [gratitude, setGratitude] = useState('')
  const [note, setNote] = useState('')
  const [past, setPast] = useState<Past[]>([])
  const [saving, setSaving] = useState(false)
  const [saved, setSaved] = useState(false)
  const [offerReset, setOfferReset] = useState(false)
  const [saveError, setSaveError] = useState<string | null>(null)
  const today = getLocalDateString()
  const inRecovery = !!profile?.clean_date || profile?.intent === 'recovery' || !profile?.intent

  useEffect(() => {
    if (user === undefined) return
    if (user === null) { window.location.href = '/login'; return }
    const uid = user.id
    Promise.all([
      supabase.from('check_ins').select('stayed_clean, mood, gratitude, note').eq('user_id', uid).eq('checkin_date', today).maybeSingle(),
      supabase.from('check_ins').select('checkin_date, mood').eq('user_id', uid).gte('checkin_date', addDays(today, -14)).order('checkin_date'),
    ]).then(([todayRes, pastRes]) => {
      if (todayRes.data) {
        setExisting(true)
        setStayedClean(todayRes.data.stayed_clean)
        setMood(todayRes.data.mood)
        setGratitude(todayRes.data.gratitude ?? '')
        setNote(todayRes.data.note ?? '')
      }
      setPast((pastRes.data ?? []) as Past[])
      setReady(true)
    })
  }, [user, today])

  const safetyMatch = useMemo(() => findSafetyMatch(note) ?? findSafetyMatch(gratitude), [note, gratitude])

  const hint = useMemo(() => {
    const last7 = past.filter((p) => p.checkin_date !== today).slice(-7)
    if (last7.length < 3) return 'Three taps. Private. Over time you’ll see your own patterns.'
    const first = last7.slice(0, Math.floor(last7.length / 2))
    const second = last7.slice(Math.floor(last7.length / 2))
    const avg = (xs: Past[]) => xs.reduce((a, b) => a + b.mood, 0) / Math.max(1, xs.length)
    const trend = avg(second) - avg(first)
    const rough = last7.filter((p) => p.mood <= 2)
    let roughDay = ''
    if (rough.length >= 2) {
      const counts: Record<string, number> = {}
      rough.forEach((p) => { const d = new Date(p.checkin_date + 'T00:00:00').toLocaleDateString('en-US', { weekday: 'long' }); counts[d] = (counts[d] ?? 0) + 1 })
      const top = Object.entries(counts).sort((a, b) => b[1] - a[1])[0]
      if (top && top[1] >= 2) roughDay = ` Rough nights cluster on ${top[0]}s.`
    }
    const dir = trend > 0.3 ? 'trend upward' : trend < -0.3 ? 'have been heavier' : 'hold steady'
    return `Your last ${last7.length} evenings ${dir}.${roughDay}`
  }, [past, today])

  const sparkline = useMemo(() => {
    const pts = past.filter((p) => p.checkin_date !== today).slice(-7)
    if (pts.length < 2) return null
    const w = 40, h = 24
    return pts.map((p, i) => `${(i / (pts.length - 1)) * (w - 4) + 2},${h - 2 - ((p.mood - 1) / 4) * (h - 6)}`).join(' ')
  }, [past, today])

  async function save(resetClean = false) {
    if (!user || mood === null || saving) return
    setSaving(true)
    setSaveError(null)
    const { error } = await supabase.from('check_ins').upsert({
      user_id: user.id, checkin_date: today,
      stayed_clean: inRecovery ? stayedClean : null,
      mood, gratitude: gratitude.trim() || null, note: note.trim() || null,
    }, { onConflict: 'user_id,checkin_date' })
    if (error) {
      setSaveError('Could not save tonight\u2019s check-in. Check your connection and try again.')
      setSaving(false)
      setOfferReset(false)
      return
    }
    if (resetClean) {
      await supabase.from('profiles').update({ clean_date: today, show_clean_date_card: true, updated_at: new Date().toISOString() }).eq('id', user.id)
      await supabase.from('user_flags').upsert({ user_id: user.id, shown_clean_milestones: [] }, { onConflict: 'user_id' })
      window.dispatchEvent(new Event('uncovery:profile-changed'))
    }
    setSaving(false)
    setSaved(true)
    setOfferReset(false)
  }

  function closeDay() {
    if (mood === null) return
    if (inRecovery && stayedClean === false && profile?.clean_date) { setOfferReset(true); return }
    save(false)
  }

  function close() {
    if (window.history.length > 1) router.back()
    else router.push('/today')
  }

  const firstName = (profile?.display_name ?? '').split(' ')[0]
  const canSave = mood !== null && (!inRecovery || stayedClean !== null)
  const input = 'h-12 w-full rounded-[14px] border border-line-strong bg-card px-3.5 text-[15px] text-ink placeholder:text-muted/70 focus:outline-none focus:ring-2 focus:ring-accent/30'

  if (!ready) {
    return <div className="min-h-[100dvh] bg-ground px-5 pt-[54px] animate-pulse space-y-6"><div className="h-11 w-11 rounded-xl bg-card" /><div className="h-8 w-3/4 rounded bg-card" /><div className="h-12 rounded-2xl bg-card" /><div className="h-14 rounded-2xl bg-card" /></div>
  }

  if (saved) {
    return (
      <div className="min-h-[100dvh] bg-ground text-ink">
        <div className="mx-auto flex min-h-[100dvh] max-w-reading flex-col items-center justify-center gap-4 px-6 text-center">
          <span className="flex h-16 w-16 items-center justify-center rounded-full bg-gold/15 text-gold"><svg width="30" height="30" viewBox="0 0 24 24" fill="none" stroke="currentColor" strokeWidth="2.2" strokeLinecap="round" strokeLinejoin="round" aria-hidden><path d="M5 12l5 5L20 7" /></svg></span>
          <h1 className="font-display text-[28px] font-semibold leading-[1.2]">The day is closed.</h1>
          <p className="max-w-xs text-sm leading-relaxed text-muted">
            {stayedClean === false ? 'A slip is a day, not a verdict. Tomorrow’s reading is ready at 6 AM, and so is the support screen any time tonight.' : 'Thank you for being honest with yourself. Rest well. Tomorrow’s reading is ready at 6 AM.'}
          </p>
          <div className="flex w-full max-w-xs flex-col gap-2.5 pt-2">
            <Link href="/today" className="flex h-12 items-center justify-center rounded-[14px] bg-gold text-[15px] font-semibold text-[#1E2A3A]">Back to Today</Link>
            <Link href="/checkin/history" className="h-11 text-sm font-medium text-muted leading-[44px]">See your check-ins</Link>
          </div>
        </div>
      </div>
    )
  }

  return (
    <div className="min-h-[100dvh] bg-ground text-ink">
      <div className="mx-auto flex min-h-[100dvh] max-w-reading flex-col px-5 pb-8 pt-[max(54px,env(safe-area-inset-top))]">
        <div className="flex items-center justify-between">
          <button onClick={close} aria-label="Close" className="flex h-11 w-11 items-center justify-center rounded-xl border border-line bg-card"><CloseIcon /></button>
          <span className="eyebrow text-[12px] text-muted">Evening check-in</span>
          <span className="w-11" />
        </div>

        <div className="mt-7 flex flex-col gap-2">
          <h1 className="font-display text-[28px] font-semibold leading-[1.2]" style={{ textWrap: 'balance' }}>How did today go{firstName ? `, ${firstName}` : ''}?</h1>
          <p className="text-sm leading-[1.5] text-muted">{existing ? 'You already closed today. Change anything below and save again.' : 'Three taps. Private. Over time you’ll see your own patterns.'}</p>
        </div>

        <div className="mt-7 flex flex-1 flex-col gap-[22px]">
          {inRecovery && (
            <div className="flex flex-col gap-2.5">
              <span className="text-[13px] font-semibold">Did you stay clean today?</span>
              <div className="grid grid-cols-2 gap-2.5">
                <button onClick={() => setStayedClean(true)} className={`h-12 rounded-[14px] text-sm ${stayedClean === true ? 'border-2 border-gold bg-gold/15 font-semibold' : 'border border-line-strong bg-card font-medium'}`}>Yes</button>
                <button onClick={() => setStayedClean(false)} className={`h-12 rounded-[14px] text-sm ${stayedClean === false ? 'border-2 border-gold bg-gold/15 font-semibold' : 'border border-line-strong bg-card font-medium'}`}>I slipped</button>
              </div>
              <span className="text-[11.5px] leading-[1.4] text-muted">A slip resets the counter if you want it to. It never resets your worth, and the app will say so.</span>
            </div>
          )}

          <div className="flex flex-col gap-2.5">
            <span className="text-[13px] font-semibold">How are you feeling tonight?</span>
            <div className="grid grid-cols-5 gap-2">
              {MOODS.map((m) => (
                <button key={m.value} onClick={() => setMood(m.value)} aria-label={m.label} className={`flex h-14 flex-col items-center justify-center gap-1 rounded-[14px] text-[11px] ${mood === m.value ? 'border-2 border-gold bg-gold/15 font-semibold text-ink' : 'border border-line-strong bg-card font-medium text-muted'}`}>
                  <span className="h-3.5 w-3.5 rounded-full" style={{ background: m.color }} />{m.label}
                </button>
              ))}
            </div>
          </div>

          <div className="flex flex-col gap-2.5">
            <label htmlFor="grat" className="text-[13px] font-semibold">One thing you&apos;re grateful for</label>
            <input id="grat" value={gratitude} onChange={(e) => setGratitude(e.target.value)} placeholder="Even something small" className={input} />
          </div>

          <div className="flex flex-col gap-2.5">
            <label htmlFor="note" className="text-[13px] font-semibold">Anything you want to say about today? <span className="font-normal text-muted">(optional)</span></label>
            <textarea id="note" value={note} onChange={(e) => setNote(e.target.value)} rows={3} className="min-h-[84px] w-full resize-none rounded-[14px] border border-line-strong bg-card px-3.5 py-3 text-[15px] leading-[1.5] text-ink placeholder:text-muted/70 focus:outline-none focus:ring-2 focus:ring-accent/30" />
            {safetyMatch && <SafetyCard match={safetyMatch} />}
          </div>

          {!safetyMatch && (
            <div className="mt-auto flex items-center gap-3 rounded-[14px] border border-line bg-card px-3.5 py-3">
              {sparkline ? (
                <svg width="40" height="24" viewBox="0 0 40 24" aria-hidden><polyline points={sparkline} fill="none" stroke="#E0B35A" strokeWidth="2" strokeLinecap="round" strokeLinejoin="round" /></svg>
              ) : (
                <svg width="40" height="24" viewBox="0 0 40 24" aria-hidden><polyline points="2,18 8,14 14,16 20,8 26,10 32,5 38,7" fill="none" stroke="rgb(var(--c-muted))" strokeWidth="2" strokeLinecap="round" strokeLinejoin="round" opacity=".4" /></svg>
              )}
              <span className="text-xs leading-[1.4] text-ink/80">{hint}</span>
            </div>
          )}
        </div>

        {saveError && <p className="mt-3 rounded-xl bg-sunrise/15 px-3 py-2 text-xs text-ink">{saveError}</p>}
        {safetyMatch ? (
          <div className="mt-4 grid grid-cols-2 gap-2.5">
            <button onClick={closeDay} disabled={!canSave || saving} className="h-[50px] rounded-[14px] border border-line-strong bg-card text-sm font-semibold disabled:opacity-50">{saving ? 'Saving…' : 'Save and close'}</button>
            <Link href="/support" className="flex h-[50px] items-center justify-center rounded-[14px] bg-gold text-sm font-semibold text-[#1E2A3A]">Open support</Link>
          </div>
        ) : (
          <button onClick={closeDay} disabled={!canSave || saving} className="mt-4 h-[50px] rounded-[14px] bg-gold text-[15px] font-semibold text-[#1E2A3A] disabled:opacity-50">{saving ? 'Saving…' : 'Close the day'}</button>
        )}
      </div>

      {offerReset && (
        <div className="fixed inset-0 z-40 flex items-center justify-center bg-black/50 px-4" onClick={() => setOfferReset(false)}>
          <div className="w-full max-w-sm space-y-4 rounded-2xl border border-line bg-card p-6" onClick={(e) => e.stopPropagation()}>
            <div>
              <h2 className="font-display text-xl font-semibold">A slip is a day, not a verdict.</h2>
              <p className="mt-2 text-sm leading-relaxed text-muted">Some people restart their count after a slip; some keep the date and note the day. Both are honest. Nothing changes unless you choose it.</p>
            </div>
            <div className="flex flex-col gap-2">
              <button onClick={() => save(true)} disabled={saving} className="h-12 rounded-xl bg-steel text-sm font-semibold text-white disabled:opacity-60">Reset my clean date to today</button>
              <button onClick={() => save(false)} disabled={saving} className="h-12 rounded-xl border border-line-strong text-sm font-semibold disabled:opacity-60">Keep my date, just save tonight</button>
              <button onClick={() => setOfferReset(false)} className="h-10 text-sm text-muted">Go back</button>
            </div>
          </div>
        </div>
      )}
    </div>
  )
}

export default function CheckInPage() {
  return (
    <PinGate>
      <CheckInInner />
    </PinGate>
  )
}
