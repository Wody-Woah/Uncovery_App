'use client'

import { useEffect, useRef, useState } from 'react'
import Link from 'next/link'
import { useRouter } from 'next/navigation'
import { supabase } from '@/lib/supabaseClient'
import { vibrate } from '@/lib/platform'
import { useSession } from '@/components/SessionProvider'
import { BookIcon, ClockIcon, CloseIcon, GroupsIcon, TargetIcon } from '@/components/icons'

type Verse = { reference: string; text: string }
type Partner = { id: string; display_name: string | null }

const FALLBACK_VERSES: Verse[] = [
  { reference: 'Psalm 34:18', text: 'The Lord is close to the brokenhearted and saves those who are crushed in spirit.' },
  { reference: 'Isaiah 41:10', text: 'So do not fear, for I am with you; do not be dismayed, for I am your God. I will strengthen you and help you.' },
  { reference: 'Matthew 11:28', text: 'Come to me, all you who are weary and burdened, and I will give you rest.' },
  { reference: '1 Corinthians 10:13', text: 'God is faithful; he will not let you be tempted beyond what you can bear. But when you are tempted, he will also provide a way out.' },
]

const BREATH_SECONDS = 60
const TIMER_SECONDS = 20 * 60

type Mode = 'menu' | 'breathe' | 'verse' | 'timer' | 'timer-done'

export default function SupportPage() {
  const router = useRouter()
  const { user, profile } = useSession()
  const [mode, setMode] = useState<Mode>('menu')
  const [verses, setVerses] = useState<Verse[]>(FALLBACK_VERSES)
  const [verseIndex, setVerseIndex] = useState(0)
  const [partners, setPartners] = useState<Partner[]>([])
  const [told, setTold] = useState<'idle' | 'sending' | 'sent'>('idle')
  const [breathLeft, setBreathLeft] = useState(BREATH_SECONDS)
  const [phase, setPhase] = useState<'in' | 'hold' | 'out'>('in')
  const [timerLeft, setTimerLeft] = useState(TIMER_SECONDS)
  const timerRef = useRef<ReturnType<typeof setInterval> | null>(null)
  const [timerFeel, setTimerFeel] = useState<'better' | 'same' | 'worse' | null>(null)

  useEffect(() => {
    if (user === undefined) return
    if (user === null) { window.location.href = '/login'; return }
    const uid = user.id
    supabase.from('support_verses').select('reference, text').eq('active', true).order('sort_order').then(({ data }) => {
      if (data && data.length) { setVerses(data as Verse[]); setVerseIndex(Math.floor(Math.random() * data.length)) }
      else setVerseIndex(Math.floor(Math.random() * FALLBACK_VERSES.length))
    })
    supabase.from('profile_partners').select('partner_id').eq('user_id', uid).then(async ({ data }) => {
      const ids = (data ?? []).map((r: { partner_id: string }) => r.partner_id)
      if (!ids.length) return
      const { data: profiles } = await supabase.from('profiles').select('id, display_name').in('id', ids)
      setPartners((profiles ?? []) as Partner[])
    })
  }, [user])

  // Breathing: 4 in, 2 hold, 6 out — a 12-second cycle, five cycles in a minute.
  useEffect(() => {
    if (mode !== 'breathe') return
    setBreathLeft(BREATH_SECONDS)
    const start = Date.now()
    const tick = setInterval(() => {
      const elapsed = Math.floor((Date.now() - start) / 1000)
      const left = BREATH_SECONDS - elapsed
      setBreathLeft(Math.max(0, left))
      const t = elapsed % 12
      const next: 'in' | 'hold' | 'out' = t < 4 ? 'in' : t < 6 ? 'hold' : 'out'
      setPhase((p) => {
        if (p !== next) vibrate(next === 'hold' ? 30 : 60)
        return next
      })
      if (left <= 0) { clearInterval(tick); vibrate([80, 60, 80]) }
    }, 250)
    return () => clearInterval(tick)
  }, [mode])

  // 20-minute timer
  useEffect(() => {
    if (mode !== 'timer') return
    setTimerLeft(TIMER_SECONDS)
    const end = Date.now() + TIMER_SECONDS * 1000
    timerRef.current = setInterval(() => {
      const left = Math.max(0, Math.round((end - Date.now()) / 1000))
      setTimerLeft(left)
      if (left <= 0) { if (timerRef.current) clearInterval(timerRef.current); vibrate([120, 80, 120]); setMode('timer-done') }
    }, 500)
    return () => { if (timerRef.current) clearInterval(timerRef.current) }
  }, [mode])

  async function tellPartners() {
    if (!user || told !== 'idle' || partners.length === 0) return
    setTold('sending')
    await supabase.from('partner_alerts').insert(partners.map((p) => ({ user_id: user.id, partner_id: p.id, kind: 'support' })))
    const { data: { session } } = await supabase.auth.getSession()
    await fetch('/api/notify-partners', {
      method: 'POST',
      headers: { 'Content-Type': 'application/json', Authorization: `Bearer ${session?.access_token}` },
      body: JSON.stringify({ kind: 'support' }),
    }).catch(() => {})
    setTold('sent')
  }

  function close() {
    if (window.history.length > 1) router.back()
    else router.push('/today')
  }

  const firstName = (profile?.display_name ?? 'You').split(' ')[0]
  const partnerNames = partners.map((p) => (p.display_name ?? 'a partner').split(' ')[0])
  const partnerLine =
    partnerNames.length === 0 ? 'Pick partners in Settings first.'
    : `Sends “${firstName} is having a hard moment” to ${partnerNames.length === 1 ? partnerNames[0] : partnerNames.length === 2 ? `${partnerNames[0]} and ${partnerNames[1]}` : `${partnerNames.slice(0, -1).join(', ')} and ${partnerNames[partnerNames.length - 1]}`}.`

  const verse = verses[verseIndex] ?? FALLBACK_VERSES[0]
  const mm = String(Math.floor(timerLeft / 60)).padStart(2, '0')
  const ss = String(timerLeft % 60).padStart(2, '0')

  const topBar = (
    <div className="flex items-center justify-between">
      <button onClick={() => (mode === 'menu' ? close() : setMode('menu'))} aria-label={mode === 'menu' ? 'Close' : 'Back'} className="flex h-11 w-11 items-center justify-center rounded-xl border border-line bg-card text-ink"><CloseIcon /></button>
      <span className="text-xs text-muted">Nothing here is recorded unless you choose to.</span>
    </div>
  )

  const crisis = (
    <div className="mt-auto flex flex-col gap-2 rounded-2xl border border-sunrise/35 bg-sunrise/10 px-4 py-3.5">
      <span className="text-[13px] font-semibold text-ink">If you&apos;re in danger or thinking about hurting yourself</span>
      <div className="flex gap-2">
        <a href="tel:988" className="flex h-11 flex-1 items-center justify-center rounded-xl bg-sunrise text-sm font-semibold text-white">Call or text 988</a>
        <a href="tel:18006624357" className="flex h-11 flex-1 items-center justify-center rounded-xl border border-sunrise/40 bg-card text-center text-[13px] font-semibold leading-tight text-ink">SAMHSA<br />1-800-662-4357</a>
      </div>
      <span className="text-[11px] leading-[1.4] text-muted">The Uncovery is a devotional, not medical care. Talk to a doctor or counselor about treatment.</span>
    </div>
  )

  return (
    <div className="min-h-[100dvh] bg-ground text-ink">
      <div className="mx-auto flex min-h-[100dvh] max-w-reading flex-col px-5 pb-8 pt-[max(54px,env(safe-area-inset-top))]">
        {topBar}

        {mode === 'menu' && (
          <>
            <div className="mt-6 flex flex-col gap-2">
              <h1 className="font-display text-[30px] font-semibold leading-[1.18]" style={{ textWrap: 'balance' }}>You&apos;re still here. That counts.</h1>
              <p className="text-[15px] leading-[1.5] text-muted">Cravings crest and pass, usually in 15 to 20 minutes. Pick one thing to do while this one passes.</p>
            </div>
            <div className="mt-6 flex flex-1 flex-col gap-2.5">
              <button onClick={() => setMode('breathe')} className="flex items-center gap-3.5 rounded-2xl bg-navy p-4 text-left text-white">
                <span className="flex h-11 w-11 shrink-0 items-center justify-center rounded-[14px] bg-white/15"><TargetIcon /></span>
                <span className="flex flex-col gap-0.5"><span className="text-[15px] font-semibold">Breathe for 60 seconds</span><span className="text-[12.5px] text-white/70">Guided, no sound needed. A pulse on each breath where your phone allows it.</span></span>
              </button>
              <button onClick={() => setMode('verse')} className="flex items-center gap-3.5 rounded-2xl border border-line-strong bg-card p-4 text-left">
                <span className="flex h-11 w-11 shrink-0 items-center justify-center rounded-[14px] bg-accent/15 text-accent"><BookIcon /></span>
                <span className="flex flex-col gap-0.5"><span className="text-[15px] font-semibold">Read a verse for this moment</span><span className="text-[12.5px] text-muted">Hand-picked by George for hard hours.</span></span>
              </button>
              <button onClick={tellPartners} disabled={partners.length === 0 || told !== 'idle'} className="flex items-center gap-3.5 rounded-2xl border border-line-strong bg-card p-4 text-left disabled:opacity-80">
                <span className="flex h-11 w-11 shrink-0 items-center justify-center rounded-[14px] bg-accent/15 text-accent"><GroupsIcon /></span>
                <span className="flex flex-col gap-0.5">
                  <span className="text-[15px] font-semibold">{told === 'sent' ? 'Your partners have been told' : told === 'sending' ? 'Sending…' : 'Tell my accountability partners'}</span>
                  <span className="text-[12.5px] text-muted">{told === 'sent' ? 'They got a message to reach out. Stay here with us while they do.' : partnerLine}</span>
                </span>
              </button>
              {partners.length === 0 && <Link href="/settings" className="-mt-1 px-1 text-xs font-semibold text-link">Pick partners in Settings</Link>}
              <button onClick={() => setMode('timer')} className="flex items-center gap-3.5 rounded-2xl border border-line-strong bg-card p-4 text-left">
                <span className="flex h-11 w-11 shrink-0 items-center justify-center rounded-[14px] bg-accent/15 text-accent"><ClockIcon size={22} /></span>
                <span className="flex flex-col gap-0.5"><span className="text-[15px] font-semibold">Start a 20-minute timer</span><span className="text-[12.5px] text-muted">We&apos;ll check in when it ends.</span></span>
              </button>
              {crisis}
            </div>
          </>
        )}

        {mode === 'breathe' && (
          <div className="flex flex-1 flex-col items-center justify-center gap-8 text-center">
            <div className="relative flex h-64 w-64 items-center justify-center">
              <span className="absolute inset-0 rounded-full bg-accent/10" />
              <span
                className="rounded-full bg-navy shadow-hero"
                style={{
                  width: 120, height: 120,
                  transform: phase === 'in' ? 'scale(1.9)' : phase === 'hold' ? 'scale(1.9)' : 'scale(1)',
                  transition: phase === 'in' ? 'transform 4s ease-in-out' : phase === 'hold' ? 'transform 0.2s linear' : 'transform 6s ease-in-out',
                }}
              />
              <span className="absolute font-display text-xl font-semibold text-white">{phase === 'in' ? 'Breathe in' : phase === 'hold' ? 'Hold' : 'Let it out'}</span>
            </div>
            <div className="flex flex-col gap-1">
              <span className="font-display text-[40px] font-semibold tabular">{breathLeft > 0 ? breathLeft : 'Done'}</span>
              <span className="text-sm text-muted">{breathLeft > 0 ? 'In for four, hold for two, out for six.' : 'That was one full minute. The wave is already smaller than it was.'}</span>
            </div>
            {breathLeft === 0 && (
              <div className="flex w-full gap-2.5">
                <button onClick={() => setMode('breathe')} className="h-12 flex-1 rounded-xl border border-line-strong bg-card text-sm font-semibold">Another minute</button>
                <button onClick={() => setMode('menu')} className="h-12 flex-1 rounded-xl bg-navy text-sm font-semibold text-white">Back</button>
              </div>
            )}
          </div>
        )}

        {mode === 'verse' && (
          <div className="flex flex-1 flex-col justify-center gap-6">
            <blockquote className="flex flex-col gap-3 rounded-r-2xl bg-card px-5 py-5" style={{ borderLeft: '3px solid var(--c-verse-rule)' }}>
              <p className="font-display text-[22px] italic leading-[1.55]">{verse.text}</p>
              <cite className="not-italic eyebrow text-muted">{verse.reference}</cite>
            </blockquote>
            <p className="text-center text-sm text-muted">Read it twice. Slowly the second time.</p>
            <div className="flex gap-2.5">
              <button onClick={() => setVerseIndex((i) => (i + 1) % verses.length)} className="h-12 flex-1 rounded-xl border border-line-strong bg-card text-sm font-semibold">Another verse</button>
              <button onClick={() => setMode('menu')} className="h-12 flex-1 rounded-xl bg-navy text-sm font-semibold text-white">Back</button>
            </div>
          </div>
        )}

        {mode === 'timer' && (
          <div className="flex flex-1 flex-col items-center justify-center gap-6 text-center">
            <span className="eyebrow text-accent">While this one passes</span>
            <span className="font-display text-[72px] font-semibold tabular leading-none">{mm}:{ss}</span>
            <p className="max-w-xs text-sm leading-relaxed text-muted">Put the phone down if you can. Drink some water, step outside, text someone about nothing. We&apos;ll check in when it ends.</p>
            <button onClick={() => setMode('menu')} className="h-11 rounded-xl border border-line-strong bg-card px-5 text-sm font-semibold">Stop the timer</button>
          </div>
        )}

        {mode === 'timer-done' && (
          <div className="flex flex-1 flex-col justify-center gap-5">
            <div className="flex flex-col gap-2">
              <span className="eyebrow text-accent">Twenty minutes later</span>
              <h2 className="font-display text-[28px] font-semibold leading-[1.2]">How is it now, {firstName}?</h2>
            </div>
            <div className="grid grid-cols-3 gap-2.5">
              {([['better', 'Smaller'], ['same', 'The same'], ['worse', 'Worse']] as const).map(([v, l]) => (
                <button key={v} onClick={() => setTimerFeel(v)} className={`h-14 rounded-2xl text-sm ${timerFeel === v ? 'border-2 border-accent bg-accent/10 font-semibold' : 'border border-line-strong bg-card font-medium'}`}>{l}</button>
              ))}
            </div>
            {timerFeel === 'better' && <p className="rounded-2xl border border-line bg-card px-4 py-3.5 text-sm leading-relaxed">That is the wave passing. You just proved it does. Go eat something, and come back to the reading when you are ready.</p>}
            {timerFeel === 'same' && <p className="rounded-2xl border border-line bg-card px-4 py-3.5 text-sm leading-relaxed">Holding steady is still holding. Try the breathing, or tell your partners. Another twenty minutes is allowed.</p>}
            {timerFeel === 'worse' && <p className="rounded-2xl border border-line bg-card px-4 py-3.5 text-sm leading-relaxed">Then it is time to reach a person, not an app. Call your partner, your sponsor, or 988. You do not have to explain anything first.</p>}
            <div className="flex gap-2.5">
              <button onClick={() => setMode('timer')} className="h-12 flex-1 rounded-xl border border-line-strong bg-card text-sm font-semibold">Another 20</button>
              <button onClick={() => setMode('menu')} className="h-12 flex-1 rounded-xl bg-navy text-sm font-semibold text-white">Back</button>
            </div>
            {crisis}
          </div>
        )}
      </div>
    </div>
  )
}
