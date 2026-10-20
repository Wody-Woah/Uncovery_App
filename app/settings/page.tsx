'use client'

import { useEffect, useRef, useState } from 'react'
import Link from 'next/link'
import { supabase } from '@/lib/supabaseClient'
import { urlBase64ToUint8Array, localToUtc, formatHour, REMINDER_LOCAL_HOURS } from '@/lib/pushUtils'
import { useSession } from '@/components/SessionProvider'
import { useTheme, type TextSize } from '@/components/ThemeProvider'
import Avatar from '@/components/Avatar'
import { ChevronRightIcon, ClockIcon, MoonIcon, SunIcon } from '@/components/icons'
import { isLockEnabled, setLockPin, clearLock } from '@/lib/pinLock'
import { isNative } from '@/lib/platform'

type Partner = { id: string; display_name: string | null; avatar_url: string | null }
type Candidate = Partner & { group: string }

const EVENING_HOURS = Array.from({ length: 6 }, (_, i) => i + 18) // 6 PM – 11 PM

function Toggle({ on, onChange, label }: { on: boolean; onChange: (v: boolean) => void; label: string }) {
  return (
    <button type="button" role="switch" aria-checked={on} aria-label={label} onClick={() => onChange(!on)} className={`relative inline-block h-[26px] w-11 shrink-0 rounded-full transition-colors ${on ? 'bg-accent' : 'bg-steel/25'}`}>
      <span className={`absolute top-[3px] h-5 w-5 rounded-full bg-white transition-all ${on ? 'right-[3px]' : 'left-[3px]'}`} />
    </button>
  )
}

export default function SettingsPage() {
  const { user, profile, isAdmin, refreshProfile } = useSession()
  const { mode, setMode, textSize, setTextSize } = useTheme()
  const [ready, setReady] = useState(false)
  const [memberSince, setMemberSince] = useState<string | null>(null)
  const [reminderHour, setReminderHour] = useState(7)
  const [eveningHour, setEveningHour] = useState(21)
  const [missedNudge, setMissedNudge] = useState(true)
  const [notifSupported, setNotifSupported] = useState(false)
  const [notifPermission, setNotifPermission] = useState<NotificationPermission>('default')
  const [notifEnabled, setNotifEnabled] = useState(false)
  const [notifBusy, setNotifBusy] = useState(false)
  const endpointRef = useRef<string | null>(null)
  const [partners, setPartners] = useState<Partner[]>([])
  const [showPartnerPicker, setShowPartnerPicker] = useState(false)
  const [candidates, setCandidates] = useState<Candidate[]>([])
  const [lockOn, setLockOn] = useState(false)
  const [showPinSetup, setShowPinSetup] = useState(false)
  const [pin, setPin] = useState('')
  const [pinConfirm, setPinConfirm] = useState('')
  const [pinError, setPinError] = useState<string | null>(null)
  const [blockedCount, setBlockedCount] = useState(0)
  const [installPrompt, setInstallPrompt] = useState<{ prompt: () => void; userChoice: Promise<{ outcome: string }> } | null>(null)
  const [isInstalled, setIsInstalled] = useState(false)
  const [isIOS, setIsIOS] = useState(false)
  const [showSignOut, setShowSignOut] = useState(false)
  const native = isNative()

  useEffect(() => {
    if (user === undefined) return
    if (user === null) { window.location.href = '/login'; return }
    const userId = user.id
    setMemberSince(user.created_at ? new Date(user.created_at).toLocaleDateString('en-US', { month: 'long' }) : null)
    setLockOn(isLockEnabled())
    async function load() {
      const [pRes, partnersRes] = await Promise.all([
        supabase.from('profiles').select('reminder_hour, evening_checkin_hour, missed_day_nudge').eq('id', userId).maybeSingle(),
        supabase.from('profile_partners').select('partner_id').eq('user_id', userId),
      ])
      if (pRes.data) {
        setReminderHour(pRes.data.reminder_hour ?? 7)
        setEveningHour(pRes.data.evening_checkin_hour ?? 21)
        setMissedNudge(pRes.data.missed_day_nudge ?? true)
      }
      const ids = (partnersRes.data ?? []).map((r: { partner_id: string }) => r.partner_id)
      if (ids.length) {
        const { data } = await supabase.from('profiles').select('id, display_name, avatar_url').in('id', ids)
        setPartners((data ?? []) as Partner[])
      }
      try {
        const { count } = await supabase.from('blocked_users').select('*', { count: 'exact', head: true }).eq('user_id', userId)
        setBlockedCount(count ?? 0)
      } catch {}
      setReady(true)
    }
    load()
  }, [user])

  // Push state
  useEffect(() => {
    if (!user) return
    const supported = typeof window !== 'undefined' && 'Notification' in window && 'serviceWorker' in navigator && 'PushManager' in window
    setNotifSupported(supported)
    if (!supported) return
    setNotifPermission(Notification.permission)
    navigator.serviceWorker.ready.then(async (reg) => {
      const sub = await reg.pushManager.getSubscription()
      setNotifEnabled(!!sub)
      if (sub) endpointRef.current = sub.endpoint
    })
  }, [user])

  // PWA install
  useEffect(() => {
    setIsInstalled(window.matchMedia('(display-mode: standalone)').matches)
    setIsIOS(/iphone|ipad|ipod/i.test(navigator.userAgent))
    const handler = (e: Event) => { e.preventDefault(); setInstallPrompt(e as unknown as { prompt: () => void; userChoice: Promise<{ outcome: string }> }) }
    window.addEventListener('beforeinstallprompt', handler)
    return () => window.removeEventListener('beforeinstallprompt', handler)
  }, [])

  async function patchProfile(fields: Record<string, unknown>) {
    if (!user) return
    await supabase.from('profiles').update({ ...fields, updated_at: new Date().toISOString() }).eq('id', user.id)
    window.dispatchEvent(new Event('uncovery:profile-changed'))
  }

  async function changeReminderHour(h: number) {
    setReminderHour(h)
    await patchProfile({ reminder_hour: h })
    if (user && endpointRef.current) {
      await supabase.from('push_subscriptions').update({ reminder_hour: localToUtc(h) }).eq('user_id', user.id).eq('endpoint', endpointRef.current)
    }
  }

  async function togglePush() {
    if (!user || notifBusy) return
    setNotifBusy(true)
    try {
      const reg = await navigator.serviceWorker.register('/sw.js')
      await navigator.serviceWorker.ready
      const { data: { session } } = await supabase.auth.getSession()
      if (notifEnabled) {
        const sub = await reg.pushManager.getSubscription()
        if (sub) {
          await sub.unsubscribe()
          await fetch('/api/subscribe', { method: 'DELETE', headers: { 'Content-Type': 'application/json', Authorization: `Bearer ${session?.access_token}` }, body: JSON.stringify({ endpoint: sub.endpoint }) })
        }
        endpointRef.current = null
        setNotifEnabled(false)
      } else {
        const permission = await Notification.requestPermission()
        setNotifPermission(permission)
        if (permission === 'granted') {
          const sub = await reg.pushManager.subscribe({ userVisibleOnly: true, applicationServerKey: urlBase64ToUint8Array(process.env.NEXT_PUBLIC_VAPID_PUBLIC_KEY!) })
          await fetch('/api/subscribe', { method: 'POST', headers: { 'Content-Type': 'application/json', Authorization: `Bearer ${session?.access_token}` }, body: JSON.stringify({ subscription: sub.toJSON(), reminderHour: localToUtc(reminderHour) }) })
          endpointRef.current = sub.endpoint
          setNotifEnabled(true)
        }
      }
    } catch {}
    setNotifBusy(false)
  }

  async function openPartnerPicker() {
    if (!user) return
    setShowPartnerPicker(true)
    const { data: memberships } = await supabase.from('group_members').select('group_id').eq('user_id', user.id)
    const ids = (memberships ?? []).map((m: { group_id: string }) => m.group_id)
    if (!ids.length) { setCandidates([]); return }
    const [groupsRes, membersRes] = await Promise.all([
      supabase.from('groups').select('id, name').in('id', ids),
      supabase.from('group_members').select('group_id, user_id').in('group_id', ids).neq('user_id', user.id),
    ])
    const gname = new Map((groupsRes.data ?? []).map((g: { id: string; name: string }) => [g.id, g.name]))
    const seen = new Map<string, string>()
    ;(membersRes.data ?? []).forEach((m: { group_id: string; user_id: string }) => { if (!seen.has(m.user_id)) seen.set(m.user_id, gname.get(m.group_id) ?? '') })
    const userIds = Array.from(seen.keys())
    if (!userIds.length) { setCandidates([]); return }
    const { data: profiles } = await supabase.from('profiles').select('id, display_name, avatar_url').in('id', userIds)
    setCandidates(((profiles ?? []) as Partner[]).map((p) => ({ ...p, group: seen.get(p.id) ?? '' })).sort((a, b) => (a.display_name ?? '').localeCompare(b.display_name ?? '')))
  }

  async function addPartner(c: Candidate) {
    if (!user || partners.length >= 3 || partners.some((p) => p.id === c.id)) return
    setPartners((p) => [...p, c])
    await supabase.from('profile_partners').insert({ user_id: user.id, partner_id: c.id })
  }

  async function removePartner(id: string) {
    if (!user) return
    setPartners((p) => p.filter((x) => x.id !== id))
    await supabase.from('profile_partners').delete().eq('user_id', user.id).eq('partner_id', id)
  }

  function toggleLock(on: boolean) {
    if (on) { setPin(''); setPinConfirm(''); setPinError(null); setShowPinSetup(true) }
    else { clearLock(); setLockOn(false) }
  }

  async function savePin() {
    if (!/^\d{4,6}$/.test(pin)) { setPinError('Use 4 to 6 digits.'); return }
    if (pin !== pinConfirm) { setPinError('The two PINs do not match.'); return }
    await setLockPin(pin)
    setLockOn(true)
    setShowPinSetup(false)
  }

  async function handleInstall() {
    if (!installPrompt) return
    installPrompt.prompt()
    const { outcome } = await installPrompt.userChoice
    if (outcome === 'accepted') { setInstallPrompt(null); setIsInstalled(true) }
  }

  async function signOut() {
    await supabase.auth.signOut()
    window.location.href = '/login'
  }

  if (!ready) {
    return (
      <div className="pt-1 space-y-2.5 animate-pulse">
        <div className="flex items-center gap-3.5 pb-2"><div className="h-[52px] w-[52px] rounded-full bg-card" /><div className="space-y-2"><div className="h-5 w-40 rounded bg-card" /><div className="h-3 w-32 rounded bg-card" /></div></div>
        {[0, 1, 2, 3].map((i) => <div key={i} className="h-28 rounded-2xl bg-card" />)}
      </div>
    )
  }

  const row = 'flex items-center justify-between gap-3 py-2.5'
  const sectionTitle = 'eyebrow text-muted'
  const card = 'flex flex-col rounded-2xl border border-line bg-card px-4 py-3.5'

  return (
    <div className="pt-1 space-y-2.5">
      {/* Profile header */}
      <Link href="/profile" className="flex items-center gap-3.5 pb-1.5">
        <Avatar avatarUrl={profile?.avatar_url} displayName={profile?.display_name} size="lg" />
        <div className="flex flex-1 flex-col gap-0.5">
          <h1 className="font-display text-[22px] font-semibold leading-[1.2] text-ink">{profile?.display_name ?? 'Your profile'}</h1>
          <span className="text-[12.5px] text-muted">{memberSince ? `Member since ${memberSince} · ` : ''}<span className="text-link">Edit profile</span></span>
        </div>
        <ChevronRightIcon className="text-muted" />
      </Link>

      {/* Appearance */}
      <div className={`${card} gap-2.5`}>
        <span className={sectionTitle}>Appearance</span>
        <div className="grid grid-cols-3 gap-2">
          {([
            ['clock', 'Follow the clock', <ClockIcon key="c" />],
            ['light', 'Light', <SunIcon key="l" size={18} />],
            ['dark', 'Dark', <MoonIcon key="d" size={18} />],
          ] as const).map(([value, label, icon]) => {
            const active = mode === value
            return (
              <button key={value} onClick={() => setMode(value)} className={`flex h-[60px] flex-col items-center justify-center gap-1 rounded-xl text-xs ${active ? 'border-2 border-accent bg-accent/10 font-semibold text-ink' : 'border border-line-strong bg-card font-medium text-ink'}`}>
                {icon}{label}
              </button>
            )
          })}
        </div>
        <span className="text-xs text-muted">Light from 5 AM, dark from 7 PM. Your phone&apos;s setting is respected either way.</span>
        <div className="flex items-center justify-between border-t border-line pt-2.5">
          <span className="text-sm font-medium text-ink">Reading text size</span>
          <span className="flex gap-1.5">
            {([0, 1, 2] as TextSize[]).map((s) => (
              <button key={s} onClick={() => setTextSize(s)} aria-label={['Small', 'Medium', 'Large'][s]} className={`flex h-9 w-9 items-center justify-center rounded-[10px] font-display text-ink ${textSize === s ? 'border-2 border-accent bg-accent/10' : 'border border-line-strong'}`} style={{ fontSize: [13, 16, 20][s] }}>A</button>
            ))}
          </span>
        </div>
      </div>

      {/* Reminders */}
      <div className={`${card} gap-0.5`}>
        <span className={`${sectionTitle} mb-1.5`}>Reminders</span>
        <div className={`${row} border-b border-line`}>
          <span className="flex flex-col"><span className="text-sm font-medium text-ink">Morning reading</span><span className="text-xs text-muted">Title and verse of the day</span></span>
          <select value={reminderHour} onChange={(e) => changeReminderHour(Number(e.target.value))} className="rounded-lg border border-line-strong bg-card px-2 py-1.5 text-[13px] font-semibold text-link">
            {REMINDER_LOCAL_HOURS.map((h) => <option key={h} value={h}>{formatHour(h)}</option>)}
          </select>
        </div>
        <div className={`${row} border-b border-line`}>
          <span className="flex flex-col"><span className="text-sm font-medium text-ink">Evening check-in</span><span className="text-xs text-muted">How did today go?</span></span>
          <select value={eveningHour} onChange={(e) => { setEveningHour(Number(e.target.value)); patchProfile({ evening_checkin_hour: Number(e.target.value) }) }} className="rounded-lg border border-line-strong bg-card px-2 py-1.5 text-[13px] font-semibold text-link">
            {EVENING_HOURS.map((h) => <option key={h} value={h}>{formatHour(h)}</option>)}
          </select>
        </div>
        <div className={`${row} border-b border-line`}>
          <span className="flex flex-col"><span className="text-sm font-medium text-ink">Missed-day nudge</span><span className="text-xs text-muted">Only on days you haven&apos;t read, at 8 PM</span></span>
          <Toggle on={missedNudge} onChange={(v) => { setMissedNudge(v); patchProfile({ missed_day_nudge: v }) }} label="Missed-day nudge" />
        </div>
        <div className={row}>
          <span className="flex flex-col">
            <span className="text-sm font-medium text-ink">Push notifications</span>
            <span className="text-xs text-muted">
              {!notifSupported ? (isIOS && !isInstalled ? 'Add the app to your Home Screen first.' : 'Not available in this browser.') : notifPermission === 'denied' ? 'Blocked in your device settings.' : notifEnabled ? 'On for this device' : 'Deliver the reminders above'}
            </span>
          </span>
          <Toggle on={notifEnabled} onChange={togglePush} label="Push notifications" />
        </div>
      </div>

      {/* Partners */}
      <div className={`${card} gap-2.5`}>
        <div className="flex items-center justify-between">
          <span className={sectionTitle}>Accountability partners</span>
          {partners.length < 3 && <button onClick={openPartnerPicker} className="text-[12.5px] font-semibold text-link">Add</button>}
        </div>
        {partners.length === 0 ? (
          <p className="text-xs text-muted">Pick up to three people from your groups. They get a message when you tap &ldquo;Tell my partners&rdquo; on the support screen.</p>
        ) : (
          <div className="flex flex-wrap gap-2">
            {partners.map((p) => (
              <span key={p.id} className="flex items-center gap-2 rounded-full border border-line-strong py-1 pl-1 pr-3 text-[13px] font-medium text-ink">
                <Avatar avatarUrl={p.avatar_url} displayName={p.display_name} size="xs" />
                {(p.display_name ?? 'Partner').split(' ')[0]}
                <button onClick={() => removePartner(p.id)} aria-label={`Remove ${p.display_name}`} className="ml-0.5 text-muted">×</button>
              </span>
            ))}
          </div>
        )}
      </div>

      {/* Privacy and account */}
      <div className={`${card} gap-0.5`}>
        <span className={`${sectionTitle} mb-1.5`}>Privacy and account</span>
        <div className={`${row} border-b border-line`}>
          <span className="text-sm font-medium text-ink">{native ? 'Lock journal and check-ins with Face ID' : 'Lock journal and check-ins with a PIN'}</span>
          <Toggle on={lockOn} onChange={toggleLock} label="Lock journal" />
        </div>
        <Link href="/settings/blocked" className={`${row} border-b border-line`}>
          <span className="text-sm font-medium text-ink">Blocked people</span>
          <span className="text-[13px] text-muted">{blockedCount}</span>
        </Link>
        <Link href="/delete-account" className={row}>
          <span className="text-sm font-medium text-[#B3382C]">Delete my account</span>
          <ChevronRightIcon className="text-muted" />
        </Link>
      </div>

      {/* More */}
      <div className={`${card} gap-0.5`}>
        <span className={`${sectionTitle} mb-1.5`}>From George, the book, about</span>
        {[
          ['/updates', 'Notes from George'],
          ['/book', 'The book'],
          ['/bookmarks', 'Bookmarks'],
          ['/search', 'Search the devotions'],
          ['/privacy', 'Privacy policy'],
          ['/terms', 'Terms of service'],
          ...(isAdmin ? [['/admin', 'Admin']] : []),
        ].map(([href, label]) => (
          <Link key={href} href={href} className={`${row} border-b border-line`}>
            <span className="text-sm font-medium text-ink">{label}</span>
            <ChevronRightIcon className="text-muted" />
          </Link>
        ))}
        <a href="mailto:george@rootawakeningfarm.org" className={`${row} border-b border-line`}>
          <span className="text-sm font-medium text-ink">Contact</span>
          <span className="text-[13px] text-muted">george@rootawakeningfarm.org</span>
        </a>
        <button onClick={() => setShowSignOut(true)} className={`${row} text-left`}>
          <span className="text-sm font-medium text-ink">Sign out</span>
        </button>
      </div>

      {/* Install (web only) */}
      {!native && !isInstalled && (
        <div className={`${card} gap-2`}>
          <span className={sectionTitle}>Install app</span>
          {isIOS ? (
            <p className="text-sm text-ink">In Safari, tap <strong>Share</strong>, then <strong>Add to Home Screen</strong>.</p>
          ) : installPrompt ? (
            <button onClick={handleInstall} className="h-11 rounded-xl bg-steel text-sm font-semibold text-white">Add to Home Screen</button>
          ) : (
            <p className="text-sm text-muted">Open this page in Chrome on Android or Safari on iPhone to install.</p>
          )}
        </div>
      )}

      <p className="pb-2 text-center text-[11px] text-muted">The Uncovery Devotional · Free, no subscription. The support tools will never be paywalled.</p>

      {/* Partner picker */}
      {showPartnerPicker && (
        <div className="fixed inset-0 z-40 flex items-end justify-center bg-black/35" onClick={() => setShowPartnerPicker(false)}>
          <div className="w-full max-w-reading rounded-t-2xl bg-card p-5 pb-8 space-y-3 max-h-[80vh] overflow-y-auto" onClick={(e) => e.stopPropagation()}>
            <p className="eyebrow text-accent">Pick a partner</p>
            {candidates.length === 0 ? (
              <p className="text-sm text-muted">Partners come from your groups. <Link href="/groups" className="text-link underline">Join or create a group</Link> first.</p>
            ) : (
              <div className="divide-y divide-line">
                {candidates.map((c) => {
                  const picked = partners.some((p) => p.id === c.id)
                  return (
                    <button key={c.id} onClick={() => addPartner(c)} disabled={picked || partners.length >= 3} className="flex w-full items-center gap-3 py-3 text-left disabled:opacity-50">
                      <Avatar avatarUrl={c.avatar_url} displayName={c.display_name} size="sm" />
                      <span className="flex flex-1 flex-col"><span className="text-[15px] font-medium text-ink">{c.display_name ?? 'Member'}</span><span className="text-xs text-muted">{c.group}</span></span>
                      <span className="text-xs font-semibold text-link">{picked ? 'Added' : 'Add'}</span>
                    </button>
                  )
                })}
              </div>
            )}
            <button onClick={() => setShowPartnerPicker(false)} className="h-11 w-full rounded-xl border border-line-strong text-sm font-semibold text-ink">Done</button>
          </div>
        </div>
      )}

      {/* PIN setup */}
      {showPinSetup && (
        <div className="fixed inset-0 z-40 flex items-center justify-center bg-black/40 px-4" onClick={() => setShowPinSetup(false)}>
          <div className="w-full max-w-sm rounded-2xl border border-line bg-card p-6 space-y-3" onClick={(e) => e.stopPropagation()}>
            <h2 className="text-base font-semibold text-ink">Set a PIN</h2>
            <p className="text-xs text-muted">Your journal and check-ins will ask for it on this device. In the App Store app this becomes Face ID.</p>
            <input type="password" inputMode="numeric" value={pin} onChange={(e) => setPin(e.target.value.replace(/\D/g, ''))} placeholder="4 to 6 digits" className="h-12 w-full rounded-xl border border-line-strong bg-ground px-4 text-ink" />
            <input type="password" inputMode="numeric" value={pinConfirm} onChange={(e) => setPinConfirm(e.target.value.replace(/\D/g, ''))} placeholder="Again" className="h-12 w-full rounded-xl border border-line-strong bg-ground px-4 text-ink" />
            {pinError && <p className="text-xs text-[#B3382C]">{pinError}</p>}
            <div className="flex gap-2.5">
              <button onClick={savePin} className="h-11 flex-1 rounded-xl bg-steel text-sm font-semibold text-white">Turn on</button>
              <button onClick={() => setShowPinSetup(false)} className="h-11 rounded-xl border border-line-strong px-4 text-sm font-semibold text-ink">Cancel</button>
            </div>
          </div>
        </div>
      )}

      {showSignOut && (
        <div className="fixed inset-0 z-40 flex items-center justify-center bg-black/40 px-4" onClick={() => setShowSignOut(false)}>
          <div className="w-full max-w-sm rounded-2xl border border-line bg-card p-6 space-y-4" onClick={(e) => e.stopPropagation()}>
            <div><h2 className="text-base font-semibold text-ink">Sign out?</h2><p className="mt-1 text-sm text-muted">Your streak and notes stay with your account.</p></div>
            <div className="flex items-center gap-3">
              <button onClick={signOut} className="rounded-lg bg-steel px-4 py-2 text-sm font-medium text-white">Sign out</button>
              <button onClick={() => setShowSignOut(false)} className="text-sm text-muted">Cancel</button>
            </div>
          </div>
        </div>
      )}
    </div>
  )
}
