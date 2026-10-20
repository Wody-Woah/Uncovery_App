'use client'

import { useEffect, useState } from 'react'
import { supabase } from '@/lib/supabaseClient'
import { getLocalDateString } from '@/lib/dates'
import { formatHour, REMINDER_LOCAL_HOURS } from '@/lib/pushUtils'
import { useSession } from '@/components/SessionProvider'

type Intent = 'recovery' | 'supporting' | 'faith' | 'reading'

const INTENTS: { value: Intent; title: string; sub: string }[] = [
  { value: 'recovery', title: 'I’m in recovery', sub: 'Newly sober or years in. We’ll add a Days Clean counter.' },
  { value: 'supporting', title: 'I’m walking with someone who is', sub: 'A spouse, parent, sponsor, or friend.' },
  { value: 'faith', title: 'I’m rebuilding my faith', sub: 'Questioning, returning, or starting over.' },
  { value: 'reading', title: 'I just want a daily reading', sub: 'Keep it simple. One devotion a day.' },
]

const TOTAL_STEPS = 4

export default function OnboardingPage() {
  const { user } = useSession()
  const [ready, setReady] = useState(false)
  const [step, setStep] = useState(1)
  const [intent, setIntent] = useState<Intent>('recovery')
  const [displayName, setDisplayName] = useState('')
  const [cleanDate, setCleanDate] = useState('')
  const [reminderHour, setReminderHour] = useState(7)
  const [saving, setSaving] = useState(false)

  useEffect(() => {
    if (user === undefined) return
    if (user === null) { window.location.href = '/login'; return }
    async function init(userId: string) {
      const [{ data: flags }, { data: profile }] = await Promise.all([
        supabase.from('user_flags').select('has_seen_onboarding').eq('user_id', userId).maybeSingle(),
        supabase.from('profiles').select('display_name, clean_date, intent, reminder_hour').eq('id', userId).maybeSingle(),
      ])
      if (flags?.has_seen_onboarding) { window.location.href = '/today'; return }
      if (profile?.display_name) setDisplayName(profile.display_name)
      if (profile?.clean_date) setCleanDate(profile.clean_date)
      if (profile?.intent) setIntent(profile.intent as Intent)
      if (profile?.reminder_hour != null) setReminderHour(profile.reminder_hour)
      setReady(true)
    }
    init(user.id)
  }, [user])

  async function patch(fields: Record<string, unknown>) {
    if (!user) return
    await supabase.from('profiles').update({ ...fields, updated_at: new Date().toISOString() }).eq('id', user.id)
  }

  async function finish() {
    if (!user) return
    setSaving(true)
    await supabase.from('user_flags').upsert({ user_id: user.id, has_seen_onboarding: true }, { onConflict: 'user_id' })
    window.location.href = '/today/read'
  }

  async function next() {
    if (saving) return
    setSaving(true)
    try {
      if (step === 1) await patch({ intent })
      if (step === 2 && displayName.trim()) await patch({ display_name: displayName.trim() })
      if (step === 3 && cleanDate) await patch({ clean_date: cleanDate, show_clean_date_card: true })
      if (step === 4) {
        await patch({ reminder_hour: reminderHour, timezone: Intl.DateTimeFormat().resolvedOptions().timeZone })
        await finish()
        return
      }
    } finally {
      setSaving(false)
    }
    setStep((s) => Math.min(TOTAL_STEPS, s + 1))
  }

  const firstName = displayName.trim().split(' ')[0]
  const showCleanStep = intent === 'recovery'

  // Skip the clean-date step for people who are not in recovery themselves.
  useEffect(() => {
    if (step === 3 && !showCleanStep) setStep(4)
  }, [step, showCleanStep])

  if (!ready) {
    return (
      <div className="min-h-screen bg-ground px-6 pt-[60px] animate-pulse space-y-6">
        <div className="flex gap-1.5">{[0, 1, 2, 3].map((i) => <span key={i} className="h-1 w-7 rounded bg-card" />)}</div>
        <div className="space-y-2"><div className="h-3 w-24 rounded bg-card" /><div className="h-9 w-3/4 rounded bg-card" /></div>
        <div className="space-y-2.5">{[0, 1, 2, 3].map((i) => <div key={i} className="h-16 rounded-2xl bg-card" />)}</div>
      </div>
    )
  }

  const input = 'h-12 w-full rounded-xl border border-line-strong bg-card px-4 text-[15px] text-ink placeholder:text-muted/60 focus:outline-none focus:ring-2 focus:ring-accent/30'

  return (
    <div className="min-h-screen bg-ground text-ink">
      <div className="mx-auto flex min-h-screen max-w-reading flex-col px-6 pt-[60px] pb-8">
        <div className="flex items-center justify-between">
          <div className="flex gap-1.5" aria-label={`Step ${step} of ${TOTAL_STEPS}`}>
            {Array.from({ length: TOTAL_STEPS }, (_, i) => (
              <span key={i} className={`h-1 w-7 rounded-sm ${i < step ? 'bg-accent' : 'bg-accent/25'}`} />
            ))}
          </div>
          <button onClick={finish} className="flex h-11 items-center text-[13px] font-medium text-muted">Skip</button>
        </div>

        {step === 1 && (
          <>
            <div className="mt-9 flex flex-col gap-2">
              <p className="eyebrow text-[12px] text-accent">Welcome{firstName ? `, ${firstName}` : ''}</p>
              <h1 className="font-display text-[30px] font-semibold leading-[1.18]" style={{ textWrap: 'balance' }}>What brings you here?</h1>
              <p className="text-[15px] leading-[1.5] text-muted">We&apos;ll shape your first week around it. Nothing here is shared.</p>
            </div>
            <div className="mt-7 flex flex-1 flex-col gap-2.5">
              {INTENTS.map((opt) => {
                const active = intent === opt.value
                return (
                  <label key={opt.value} className={`flex cursor-pointer items-center gap-3.5 rounded-2xl bg-card px-4 py-3.5 ${active ? 'border-2 border-accent' : 'border border-line-strong'}`}>
                    <input type="radio" name="intent" value={opt.value} checked={active} onChange={() => setIntent(opt.value)} className="h-5 w-5 accent-[rgb(var(--c-accent))]" />
                    <span className="flex flex-col gap-0.5">
                      <span className="text-[15px] font-semibold">{opt.title}</span>
                      <span className="text-[12.5px] text-muted">{opt.sub}</span>
                    </span>
                  </label>
                )
              })}
            </div>
            <p className="mt-4 text-center text-xs text-muted">Next: your name{showCleanStep ? ', your clean date (optional)' : ''}, reminder time, then today&apos;s reading.</p>
          </>
        )}

        {step === 2 && (
          <>
            <div className="mt-9 flex flex-col gap-2">
              <p className="eyebrow text-[12px] text-accent">Step 2 of {TOTAL_STEPS}</p>
              <h1 className="font-display text-[30px] font-semibold leading-[1.18]">What should we call you?</h1>
              <p className="text-[15px] leading-[1.5] text-muted">This is how your name appears to others in groups. A first name or nickname is fine.</p>
            </div>
            <div className="mt-7 flex-1">
              <input type="text" value={displayName} onChange={(e) => setDisplayName(e.target.value)} onKeyDown={(e) => e.key === 'Enter' && next()} placeholder="Your first name or nickname" autoFocus className={input} />
            </div>
          </>
        )}

        {step === 3 && showCleanStep && (
          <>
            <div className="mt-9 flex flex-col gap-2">
              <p className="eyebrow text-[12px] text-accent">Step 3 of {TOTAL_STEPS}</p>
              <h1 className="font-display text-[30px] font-semibold leading-[1.18]">Do you have a clean date?</h1>
              <p className="text-[15px] leading-[1.5] text-muted">We&apos;ll count your days and mark the milestones. You can add or change this any time, and it is never shared.</p>
            </div>
            <div className="mt-7 flex-1 space-y-2">
              <input type="date" value={cleanDate} onChange={(e) => setCleanDate(e.target.value)} max={getLocalDateString()} className={input} />
              <p className="text-xs text-muted">Not sure, or not today? Skip this for now.</p>
            </div>
          </>
        )}

        {step === 4 && (
          <>
            <div className="mt-9 flex flex-col gap-2">
              <p className="eyebrow text-[12px] text-accent">Step {TOTAL_STEPS} of {TOTAL_STEPS}</p>
              <h1 className="font-display text-[30px] font-semibold leading-[1.18]">When do you usually have a quiet minute?</h1>
              <p className="text-[15px] leading-[1.5] text-muted">We&apos;ll offer a reminder at this time after your first reading. Nothing is sent until you say yes.</p>
            </div>
            <div className="mt-7 flex-1 space-y-2">
              <select value={reminderHour} onChange={(e) => setReminderHour(Number(e.target.value))} className={input}>
                {REMINDER_LOCAL_HOURS.map((h) => <option key={h} value={h}>{formatHour(h)}</option>)}
              </select>
              <p className="text-xs text-muted">Shown in your local time.</p>
            </div>
          </>
        )}

        <div className="mt-4 flex flex-col gap-2.5">
          <button onClick={next} disabled={saving} className="h-[50px] rounded-[14px] bg-navy text-[15px] font-semibold text-white disabled:opacity-60">
            {saving ? 'One moment…' : step === TOTAL_STEPS ? 'Start today’s reading' : 'Continue'}
          </button>
          {step > 1 && step < TOTAL_STEPS && (
            <button onClick={() => setStep((s) => Math.min(TOTAL_STEPS, s + 1))} className="h-10 text-sm font-medium text-muted">Skip for now</button>
          )}
        </div>
      </div>
    </div>
  )
}
