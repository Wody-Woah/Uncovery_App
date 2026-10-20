'use client'

import { useEffect, useState } from 'react'
import Link from 'next/link'
import { useParams, useRouter } from 'next/navigation'
import { supabase } from '@/lib/supabaseClient'
import { getTodayET, getETDateString } from '@/lib/getTodayET'
import { MONTHS } from '@/lib/constants'
import { computeStreak } from '@/lib/streaks'
import { GENERIC_QUESTION } from '@/lib/devotionUtils'
import { getUserFlags, updateUserFlags } from '@/lib/userFlags'
import { urlBase64ToUint8Array, localToUtc } from '@/lib/pushUtils'
import { useSession } from '@/components/SessionProvider'
import SafetyAwareTextarea from '@/components/SafetyAwareTextarea'
import { CheckIcon, ChevronLeftIcon, GroupsIcon } from '@/components/icons'

type Group = { id: string; name: string }

export default function ReflectPage() {
  const params = useParams()
  const router = useRouter()
  const { user, profile } = useSession()
  const month = Number(params.month)
  const day = Number(params.day)
  const today = getTodayET()
  const isToday = month === today.month && day === today.day
  const todayStr = getETDateString()

  const [ready, setReady] = useState(false)
  const [title, setTitle] = useState('')
  const [prayer, setPrayer] = useState<string | null>(null)
  const [question, setQuestion] = useState(GENERIC_QUESTION)
  const [streak, setStreak] = useState(0)
  const [best, setBest] = useState(0)
  const [text, setText] = useState('')
  const [saving, setSaving] = useState(false)
  const [saved, setSaved] = useState(false)
  const [groups, setGroups] = useState<Group[]>([])
  const [groupReadCount, setGroupReadCount] = useState<{ name: string; count: number } | null>(null)
  const [showGroupPicker, setShowGroupPicker] = useState(false)
  const [sharing, setSharing] = useState<string | null>(null)
  const [sharedTo, setSharedTo] = useState<string | null>(null)
  const [showNotifAsk, setShowNotifAsk] = useState(false)
  const [notifBusy, setNotifBusy] = useState(false)
  const [notifDone, setNotifDone] = useState(false)

  useEffect(() => {
    if (user === undefined) return
    if (user === null) { window.location.href = '/login'; return }
    const userId = user.id
    async function load() {
      try {
        const [devRes, readsRes, memberRes, profileRes, flags] = await Promise.all([
          supabase.from('devotions').select('title, prayer, reflection_question').eq('month', month).eq('day', day).maybeSingle(),
          supabase.from('devotion_reads').select('read_on').eq('user_id', userId).order('read_on', { ascending: false }).limit(800),
          supabase.from('group_members').select('group_id').eq('user_id', userId),
          supabase.from('profiles').select('grace_days_used').eq('id', userId).maybeSingle(),
          getUserFlags(userId),
        ])
        if (devRes.data) {
          setTitle(devRes.data.title)
          setPrayer(devRes.data.prayer)
          if (devRes.data.reflection_question) setQuestion(devRes.data.reflection_question)
        }
        const reads = (readsRes.data ?? []).map((r: { read_on: string }) => r.read_on)
        const s = computeStreak(reads, profileRes.data?.grace_days_used ?? [], todayStr)
        setStreak(s.current)
        setBest(s.longest)

        const ids = (memberRes.data ?? []).map((m: { group_id: string }) => m.group_id)
        if (ids.length) {
          const [gRes, readRes] = await Promise.all([
            supabase.from('groups').select('id, name').in('id', ids),
            supabase.rpc('get_groups_read_today', { group_ids: ids }),
          ])
          const gs = (gRes.data ?? []) as Group[]
          setGroups(gs)
          if (gs.length) {
            const counts: Record<string, number> = {}
            ;((readRes.data as { group_id: string }[] | null) ?? []).forEach((r) => { counts[r.group_id] = (counts[r.group_id] ?? 0) + 1 })
            const top = gs.map((g) => ({ name: g.name, count: counts[g.id] ?? 0 })).sort((a, b) => b.count - a.count)[0]
            setGroupReadCount(top)
          }
        }

        // One-time notification ask after the first completed read
        const supported = typeof window !== 'undefined' && 'Notification' in window && 'serviceWorker' in navigator && 'PushManager' in window
        if (isToday && supported && Notification.permission === 'default' && flags && !flags.notif_prompt_seen) {
          setShowNotifAsk(true)
        }
      } catch {
        // show what loaded
      } finally {
        setReady(true)
      }
    }
    load()
  // eslint-disable-next-line react-hooks/exhaustive-deps
  }, [user, month, day])

  async function saveToJournal() {
    if (!user || !text.trim() || saving) return
    setSaving(true)
    const { error } = await supabase.from('devotion_notes').insert({
      user_id: user.id, month, day, note: text.trim(), selected_text: question,
    })
    setSaving(false)
    if (!error) setSaved(true)
  }

  async function shareWithGroup(groupId: string) {
    if (!user || sharing) return
    setSharing(groupId)
    const body = text.trim()
      ? `Today’s question: “${question}”\n\n${text.trim()}`
      : `Today’s question: “${question}”\n\nWhat do you think?`
    const { error } = await supabase.from('group_messages').insert({ group_id: groupId, user_id: user.id, content: body, month, day })
    setSharing(null)
    if (!error) {
      const g = groups.find((x) => x.id === groupId)
      setSharedTo(g?.name ?? 'your group')
      setShowGroupPicker(false)
    }
  }

  async function enableReminder() {
    if (!user || notifBusy) return
    setNotifBusy(true)
    try {
      const reg = await navigator.serviceWorker.register('/sw.js')
      await navigator.serviceWorker.ready
      const permission = await Notification.requestPermission()
      if (permission === 'granted') {
        const sub = await reg.pushManager.subscribe({ userVisibleOnly: true, applicationServerKey: urlBase64ToUint8Array(process.env.NEXT_PUBLIC_VAPID_PUBLIC_KEY!) })
        const { data: { session } } = await supabase.auth.getSession()
        const hour = profile?.reminder_hour ?? new Date().getHours()
        await fetch('/api/subscribe', {
          method: 'POST',
          headers: { 'Content-Type': 'application/json', Authorization: `Bearer ${session?.access_token}` },
          body: JSON.stringify({ subscription: sub.toJSON(), reminderHour: localToUtc(hour) }),
        })
        setNotifDone(true)
      }
    } catch {}
    await updateUserFlags(user.id, { notif_prompt_seen: true })
    setNotifBusy(false)
    if (Notification.permission !== 'granted') setShowNotifAsk(false)
  }

  async function dismissNotifAsk() {
    if (user) await updateUserFlags(user.id, { notif_prompt_seen: true })
    setShowNotifAsk(false)
  }

  const nowHour = new Date().getHours()
  const reminderHour = profile?.reminder_hour ?? nowHour
  const reminderLabel = new Date(2000, 0, 1, reminderHour).toLocaleTimeString('en-US', { hour: 'numeric' })

  if (!ready) {
    return (
      <div className="mx-auto max-w-reading px-5 safe-top animate-pulse space-y-4">
        <div className="h-10 w-10 rounded-xl bg-card" />
        <div className="h-20 rounded-[18px] bg-card" />
        <div className="h-28 rounded-2xl bg-card" />
        <div className="h-48 rounded-2xl bg-card" />
      </div>
    )
  }

  return (
    <div className="min-h-screen bg-paper text-ink">
      <div className="mx-auto max-w-reading safe-top px-3.5 pb-2 flex items-center justify-between">
        <button onClick={() => router.back()} aria-label="Back to devotion" className="flex h-10 w-10 items-center justify-center rounded-xl text-ink"><ChevronLeftIcon /></button>
        <span className="eyebrow text-[12px] text-muted">Reflect</span>
        <span className="w-10" />
      </div>

      <div className="mx-auto max-w-reading px-5 pt-2.5 pb-10 flex flex-col gap-4">
        {/* Completion */}
        <div className="flex items-center gap-3.5 rounded-[18px] bg-navy px-[18px] py-4 text-white">
          <span className="flex h-[46px] w-[46px] shrink-0 items-center justify-center rounded-full border border-gold/60 bg-gold/20 text-gold"><CheckIcon size={22} /></span>
          <span className="flex flex-col gap-0.5">
            <span className="font-display text-lg font-semibold">
              {isToday ? `Day ${streak}. You showed up.` : `${MONTHS[month - 1]} ${day}. Read.`}
            </span>
            <span className="text-[12.5px] text-white/70">
              {isToday
                ? `Personal best is ${Math.max(best, streak)} days. Tomorrow’s reading is ready at 6 AM.`
                : title ? `“${title}” is now part of your year.` : 'Another page in the book.'}
            </span>
          </span>
        </div>

        {/* One-time reminder ask */}
        {showNotifAsk && (
          <div className="flex flex-col gap-3 rounded-2xl border border-gold/50 bg-card px-[18px] py-4">
            <span className="eyebrow text-accent">Tomorrow</span>
            {notifDone ? (
              <p className="text-sm text-ink">Reminder set for {reminderLabel}. You can change it in Settings.</p>
            ) : (
              <>
                <p className="font-display text-[16px] leading-[1.4]">Want a reminder tomorrow around {reminderLabel}?</p>
                <p className="text-xs text-muted">Title and verse of the day, nothing else. Change or turn it off any time in Settings.</p>
                <div className="flex gap-2.5">
                  <button onClick={enableReminder} disabled={notifBusy} className="h-11 flex-1 rounded-xl bg-steel text-sm font-semibold text-white disabled:opacity-60">{notifBusy ? 'One moment…' : 'Yes, remind me'}</button>
                  <button onClick={dismissNotifAsk} className="h-11 rounded-xl border border-line-strong px-4 text-sm font-semibold text-ink">Not now</button>
                </div>
              </>
            )}
          </div>
        )}

        {/* Prayer */}
        {prayer && (
          <div className="flex flex-col gap-2 rounded-2xl border border-line bg-card px-[18px] py-4">
            <span className="eyebrow text-accent">Prayer</span>
            <p className="font-display italic text-[16px] leading-[1.7]">{prayer}</p>
          </div>
        )}

        {/* Today's question */}
        <div className="flex flex-col gap-3 rounded-2xl border border-line bg-card px-[18px] py-4">
          <span className="eyebrow text-accent">Today&apos;s question</span>
          <p className="font-display text-[17px] font-medium leading-[1.5]">{question}</p>
          {saved ? (
            <div className="rounded-xl bg-ground px-3 py-3 text-sm">
              <p className="text-ink whitespace-pre-wrap">{text}</p>
              <Link href="/journal" className="mt-2 inline-block text-xs font-semibold text-link">Saved · open your journal</Link>
            </div>
          ) : (
            <SafetyAwareTextarea value={text} onChange={setText} placeholder="Write a few honest lines. Only you can see this." rows={3} />
          )}
          <div className="flex gap-2.5">
            {!saved && (
              <button onClick={saveToJournal} disabled={saving || !text.trim()} className="h-11 flex-1 rounded-xl bg-steel text-sm font-semibold text-white disabled:opacity-50">
                {saving ? 'Saving…' : 'Save to journal'}
              </button>
            )}
            {groups.length > 0 && (
              <button onClick={() => setShowGroupPicker(true)} className={`flex h-11 items-center justify-center gap-1.5 rounded-xl border border-line-strong bg-card px-3.5 text-[13px] font-semibold text-ink ${saved ? 'flex-1' : ''}`}>
                <GroupsIcon size={16} />{sharedTo ? `Shared with ${sharedTo}` : 'Share with group'}
              </button>
            )}
          </div>
        </div>

        {/* Next steps */}
        <div className="grid grid-cols-2 gap-3">
          <Link href="/checkin" className="flex flex-col gap-1 rounded-2xl border border-line bg-card p-3.5 text-ink">
            <span className="text-[13px] font-semibold">Evening check-in</span>
            <span className="text-xs text-muted">10 seconds, tonight at {new Date(2000, 0, 1, profile?.evening_checkin_hour ?? 21).toLocaleTimeString('en-US', { hour: 'numeric' })}</span>
          </Link>
          <Link href="/groups" className="flex flex-col gap-1 rounded-2xl border border-line bg-card p-3.5 text-ink">
            <span className="text-[13px] font-semibold">Talk it over</span>
            <span className="text-xs text-muted">
              {groupReadCount ? `${groupReadCount.count} in ${groupReadCount.name} read today` : 'Find your people in Groups'}
            </span>
          </Link>
        </div>
      </div>

      {/* Group picker */}
      {showGroupPicker && (
        <div className="fixed inset-0 z-40 flex items-end justify-center bg-black/35" onClick={() => setShowGroupPicker(false)}>
          <div className="w-full max-w-reading rounded-t-2xl bg-card p-5 pb-8 space-y-3" onClick={(e) => e.stopPropagation()}>
            <p className="eyebrow text-accent">Share with</p>
            <p className="text-xs text-muted">Posts today&apos;s question{text.trim() ? ' and your reflection' : ''} to the group.</p>
            <div className="divide-y divide-line">
              {groups.map((g) => (
                <button key={g.id} onClick={() => shareWithGroup(g.id)} disabled={!!sharing} className="flex w-full items-center justify-between py-3.5 text-left text-[15px] font-medium text-ink disabled:opacity-60">
                  {g.name}
                  <span className="text-xs text-muted">{sharing === g.id ? 'Posting…' : 'Post'}</span>
                </button>
              ))}
            </div>
            <button onClick={() => setShowGroupPicker(false)} className="h-11 w-full rounded-xl border border-line-strong text-sm font-semibold text-ink">Cancel</button>
          </div>
        </div>
      )}
    </div>
  )
}
