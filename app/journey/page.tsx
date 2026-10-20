'use client'

import { useEffect, useState } from 'react'
import Link from 'next/link'
import { supabase } from '@/lib/supabaseClient'
import { getTodayET, getETDateString } from '@/lib/getTodayET'
import { computeCleanBreakdown, computeDaysClean, getLocalDateString, addDays } from '@/lib/dates'
import { computeStreak, currentWeekDays, perfectWeeks } from '@/lib/streaks'
import { CLEAN_BADGES, formatCleanSince, nextMilestone } from '@/lib/cleanTime'
import { useSession } from '@/components/SessionProvider'
import AnimatedCard from '@/components/AnimatedCard'
import { CalendarIcon, GroupsIcon, LogoMark, NoteIcon, StarIcon, CheckIcon, HeartIcon, BookIcon, SunIcon } from '@/components/icons'

type Badge = { key: string; label: string; earned: boolean; icon: JSX.Element }

const DOW = ['M', 'T', 'W', 'T', 'F', 'S', 'S']

export default function JourneyPage() {
  const { user, profile } = useSession()
  const [ready, setReady] = useState(false)
  const [reads, setReads] = useState<string[]>([])
  const [uniqueDays, setUniqueDays] = useState(0)
  const [totalDevotions, setTotalDevotions] = useState(365)
  const [noteCount, setNoteCount] = useState(0)
  const [groupCount, setGroupCount] = useState(0)
  const [checkinStreak, setCheckinStreak] = useState(0)
  const [checkinTotal, setCheckinTotal] = useState(0)
  const [graceDays, setGraceDays] = useState<string[]>([])
  const [freezes, setFreezes] = useState(0)
  const [cleanDate, setCleanDate] = useState<string | null>(null)
  const [dailySpend, setDailySpend] = useState<number | null>(null)
  const [memberSince, setMemberSince] = useState<string | null>(null)

  const todayET = getETDateString()
  const { year } = getTodayET()
  const todayLocal = getLocalDateString()

  useEffect(() => {
    if (user === undefined) return
    if (user === null) { window.location.href = '/login'; return }
    const userId = user.id
    setMemberSince(user.created_at ? new Date(user.created_at).toLocaleDateString('en-US', { month: 'long' }) : null)
    async function load() {
      try {
        const [readsRes, devCountRes, notesRes, groupsRes, profileRes] = await Promise.all([
          supabase.from('devotion_reads').select('read_on, month, day').eq('user_id', userId).order('read_on', { ascending: false }).limit(2000),
          supabase.from('devotions').select('*', { count: 'exact', head: true }).eq('published', true),
          supabase.from('devotion_notes').select('*', { count: 'exact', head: true }).eq('user_id', userId),
          supabase.from('group_members').select('*', { count: 'exact', head: true }).eq('user_id', userId),
          supabase.from('profiles').select('clean_date, daily_spend, streak_freezes, grace_days_used').eq('id', userId).maybeSingle(),
        ])
        const rows = (readsRes.data ?? []) as { read_on: string; month: number; day: number }[]
        setReads(rows.map((r) => r.read_on))
        setUniqueDays(new Set(rows.map((r) => `${r.month}-${r.day}`)).size)
        setTotalDevotions(devCountRes.count || 365)
        setNoteCount(notesRes.count ?? 0)
        setGroupCount(groupsRes.count ?? 0)
        setCleanDate(profileRes.data?.clean_date ?? null)
        setDailySpend(profileRes.data?.daily_spend ?? null)
        setFreezes(profileRes.data?.streak_freezes ?? 0)
        setGraceDays(profileRes.data?.grace_days_used ?? [])

        try {
          const { data: ci } = await supabase.from('check_ins').select('checkin_date').eq('user_id', userId).order('checkin_date', { ascending: false }).limit(400)
          const dates = (ci ?? []).map((c: { checkin_date: string }) => c.checkin_date)
          setCheckinTotal(dates.length)
          const set = new Set(dates)
          let run = 0
          let cursor = set.has(todayLocal) ? todayLocal : addDays(todayLocal, -1)
          while (set.has(cursor)) { run++; cursor = addDays(cursor, -1) }
          setCheckinStreak(run)
        } catch {}
      } catch {
        // show what loaded
      } finally {
        setReady(true)
      }
    }
    load()
  // eslint-disable-next-line react-hooks/exhaustive-deps
  }, [user])

  const streak = computeStreak(reads, graceDays, todayET)
  const readSet = new Set(reads)
  const graceSet = new Set(graceDays)
  const week = currentWeekDays(todayET)
  const thisYear = reads.filter((d) => d.startsWith(`${year}-`)).length
  const weeks = perfectWeeks(reads)
  const daysClean = cleanDate ? computeDaysClean(cleanDate, todayLocal) : null
  const breakdown = cleanDate ? computeCleanBreakdown(cleanDate, todayLocal) : null
  const next = cleanDate ? nextMilestone(cleanDate, todayLocal) : null
  const saved = cleanDate && dailySpend && daysClean !== null ? Math.round(daysClean * Number(dailySpend)) : null
  const graceUsedThisWeek = week.find((d) => graceSet.has(d) && !readSet.has(d))
  const readsInRun = (() => { let n = 0; let c = readSet.has(todayET) ? todayET : addDays(todayET, -1); while (readSet.has(c)) { n++; c = addDays(c, -1) }; return n })()
  const nextGraceAt = readsInRun > 0 ? Math.ceil((readsInRun + 1) / 7) * 7 : 7

  const badges: Badge[] = [
    { key: 'first-day', label: 'First day', earned: reads.length > 0, icon: <LogoMark size={22} /> },
    { key: 'first-note', label: 'First note', earned: noteCount > 0, icon: <NoteIcon size={22} /> },
    { key: 'group', label: 'Joined a group', earned: groupCount > 0, icon: <GroupsIcon size={22} /> },
    { key: 'week', label: '7-day streak', earned: streak.longest >= 7, icon: <SunIcon size={22} /> },
    { key: 'month', label: '30-day streak', earned: streak.longest >= 30, icon: <StarIcon size={22} /> },
    { key: 'perfect', label: 'Perfect week', earned: weeks >= 1, icon: <CheckIcon size={22} /> },
    { key: 'hundred', label: '100 days read', earned: uniqueDays >= 100, icon: <BookIcon size={22} /> },
    { key: 'checkin', label: 'First check-in', earned: checkinTotal > 0, icon: <HeartIcon size={22} /> },
    { key: 'checkin-week', label: '7 check-ins', earned: checkinStreak >= 7, icon: <HeartIcon size={22} /> },
    { key: 'clean-30', label: '30 days clean', earned: (daysClean ?? 0) >= 30, icon: <StarIcon size={22} /> },
    { key: 'clean-90', label: '90 days clean', earned: (daysClean ?? 0) >= 90, icon: <StarIcon size={22} /> },
    { key: 'clean-year', label: '1 year clean', earned: (daysClean ?? 0) >= 365, icon: <StarIcon size={22} /> },
  ]
  const earned = badges.filter((b) => b.earned).length

  if (!ready) {
    return (
      <div className="pt-1 space-y-3 animate-pulse">
        <div className="flex items-end justify-between"><div className="h-7 w-40 rounded bg-card" /><div className="h-4 w-20 rounded bg-card" /></div>
        <div className="h-40 rounded-[18px] bg-card" />
        <div className="h-44 rounded-2xl bg-card" />
        <div className="grid grid-cols-3 gap-2.5">{[0, 1, 2].map((i) => <div key={i} className="h-20 rounded-xl bg-card" />)}</div>
      </div>
    )
  }

  return (
    <div className="pt-1 space-y-3">
      <div className="flex items-end justify-between pb-1">
        <h1 className="font-display text-[26px] font-semibold leading-[1.2] text-ink">Your journey</h1>
        <Link href="/browse" className="flex h-11 items-center gap-1.5 text-[13px] font-semibold text-ink"><CalendarIcon />Calendar</Link>
      </div>

      {/* Clean time */}
      {cleanDate && daysClean !== null && breakdown ? (
        <AnimatedCard delay={0}>
          <Link href="/profile" className="block overflow-hidden rounded-[18px] bg-navy text-white shadow-hero">
            <div className="relative flex flex-col gap-3 px-[18px] py-4">
              <svg viewBox="0 0 390 150" preserveAspectRatio="none" aria-hidden className="absolute inset-0 h-full w-full"><circle cx="330" cy="150" r="90" fill="#E0B35A" opacity=".14" /><circle cx="330" cy="150" r="52" fill="#E0B35A" opacity=".2" /></svg>
              <div className="relative flex items-start justify-between">
                <div className="flex flex-col gap-0.5">
                  <span className="eyebrow text-white/70">Clean since {formatCleanSince(cleanDate)}</span>
                  <span className="font-display text-[44px] font-semibold leading-none tabular">{daysClean.toLocaleString()} <span className="font-sans text-[15px] font-medium text-white/70">days</span></span>
                  <span className="text-[12.5px] text-white/75">
                    {breakdown.years > 0 ? `${breakdown.years} ${breakdown.years === 1 ? 'year' : 'years'}, ` : ''}{breakdown.months} {breakdown.months === 1 ? 'month' : 'months'}, {breakdown.weeks} {breakdown.weeks === 1 ? 'week' : 'weeks'}, {breakdown.days} {breakdown.days === 1 ? 'day' : 'days'}
                  </span>
                </div>
                {saved !== null && (
                  <div className="flex flex-col items-end gap-0.5">
                    <span className="eyebrow text-white/70">Saved</span>
                    <span className="font-display text-[22px] font-semibold tabular">${saved.toLocaleString()}</span>
                  </div>
                )}
              </div>
              <div className="relative flex items-center gap-1.5">
                {CLEAN_BADGES.map((b) => {
                  const hit = daysClean >= b.days
                  return (
                    <span key={b.days} className={`flex h-7 w-7 items-center justify-center rounded-full text-[9px] font-bold ${hit ? 'bg-gold text-[#1E2A3A]' : 'border-[1.5px] border-dashed border-white/50 text-white/70'}`}>{b.label}</span>
                  )
                })}
                {next && <span className="ml-auto text-[11px] font-semibold text-gold">{next.daysAway} {next.daysAway === 1 ? 'day' : 'days'} to {next.label}</span>}
              </div>
            </div>
          </Link>
        </AnimatedCard>
      ) : (
        (profile?.intent === 'recovery' || !profile?.intent) && (
          <AnimatedCard delay={0}>
            <Link href="/profile" className="flex items-center justify-between rounded-[18px] border border-dashed border-line-strong bg-card px-[18px] py-4 text-ink">
              <span className="flex flex-col gap-0.5"><span className="text-sm font-semibold">Add your clean date</span><span className="text-xs text-muted">Count your days and mark the milestones. Never shared.</span></span>
              <span className="text-xs font-semibold text-link">Add</span>
            </Link>
          </AnimatedCard>
        )
      )}

      {/* Streak */}
      <AnimatedCard delay={0.06}>
        <div className="flex flex-col gap-3 rounded-2xl border border-line bg-card px-4 py-3.5">
          <div className="flex items-start justify-between">
            <div className="flex flex-col gap-0.5">
              <span className="eyebrow text-muted">Reading streak</span>
              <span className="font-display text-[34px] font-semibold leading-none tabular text-ink">{streak.current} <span className="font-sans text-sm font-medium text-muted">{streak.current === 1 ? 'day' : 'days'}</span></span>
            </div>
            <div className="flex gap-3.5">
              <span className="flex flex-col items-end gap-0.5"><span className="eyebrow text-muted">Best</span><span className="font-display text-xl font-semibold text-ink">{Math.max(streak.longest, streak.current)}</span></span>
              <span className="flex flex-col items-end gap-0.5"><span className="eyebrow text-muted">Grace</span><span className="font-display text-xl font-semibold text-accent">{freezes}</span></span>
            </div>
          </div>
          {freezes > 0 && (
            <div className="flex items-center gap-2.5 rounded-xl border border-gold/35 bg-gold/10 px-3 py-2.5">
              <StarIcon size={18} className="shrink-0 text-gold" />
              <span className="text-[12.5px] leading-[1.4] text-ink"><strong className="font-semibold">{freezes} grace {freezes === 1 ? 'day' : 'days'} saved.</strong> Miss a day and it&apos;s used for you. You earn one every 7 days.</span>
            </div>
          )}
          <div className="grid grid-cols-7 gap-1.5">
            {week.map((d, i) => {
              const isToday = d === todayET
              const read = readSet.has(d)
              const grace = !read && graceSet.has(d)
              const future = d > todayET
              return (
                <span key={d} className={`flex flex-col items-center gap-1 text-[10px] ${isToday ? 'font-semibold text-ink' : 'text-muted'}`}>
                  {DOW[i]}
                  {read ? (
                    <span className="h-[26px] w-[26px] rounded-full bg-accent" />
                  ) : grace ? (
                    <span className="flex h-[26px] w-[26px] items-center justify-center rounded-full border-2 border-dashed border-accent text-[9px] font-bold text-accent">G</span>
                  ) : isToday ? (
                    <span className="h-[26px] w-[26px] rounded-full border-2 border-accent" />
                  ) : (
                    <span className={`h-[26px] w-[26px] rounded-full ${future ? 'border border-line' : 'border border-line-strong bg-ground'}`} />
                  )}
                </span>
              )
            })}
          </div>
          <span className="text-[11.5px] text-muted">
            {graceUsedThisWeek
              ? `${new Date(graceUsedThisWeek + 'T00:00:00').toLocaleDateString('en-US', { weekday: 'long' })} used your grace day. You earn another at ${nextGraceAt} days.`
              : readSet.has(todayET)
                ? `Today counted. ${freezes < 2 ? `You earn a grace day at ${nextGraceAt} days.` : 'Two grace days banked, the most you can hold.'}`
                : 'Today is still open.'}
          </span>
        </div>
      </AnimatedCard>

      {/* Secondary metrics */}
      <AnimatedCard delay={0.1}>
        <div className="grid grid-cols-3 gap-2.5">
          {[
            { n: thisYear, label: 'days read\nthis year' },
            { n: weeks, label: 'perfect\nweeks' },
            { n: checkinStreak, label: 'check-ins\nin a row' },
          ].map((m) => (
            <div key={m.label} className="flex flex-col items-center gap-0.5 rounded-xl border border-line bg-card p-3 text-center">
              <span className="font-display text-[22px] font-semibold tabular text-ink">{m.n}</span>
              <span className="whitespace-pre-line text-[10.5px] leading-[1.3] text-muted">{m.label}</span>
            </div>
          ))}
        </div>
      </AnimatedCard>

      {/* Through the book */}
      <AnimatedCard delay={0.14}>
        <div className="flex flex-col gap-2 rounded-xl border border-line bg-card px-4 py-3.5">
          <div className="flex justify-between text-xs"><span className="text-muted">Through the book</span><span className="font-semibold tabular text-ink">{uniqueDays} / {totalDevotions}</span></div>
          <div className="h-1.5 overflow-hidden rounded-sm bg-steel/15">
            <div className="h-full rounded-sm bg-link transition-[width] duration-500" style={{ width: `${Math.min(100, (uniqueDays / totalDevotions) * 100)}%` }} />
          </div>
        </div>
      </AnimatedCard>

      {/* Badges */}
      <AnimatedCard delay={0.18}>
        <div className="flex flex-col gap-2.5 pb-2">
          <div className="flex items-center justify-between">
            <span className="eyebrow text-muted">Badges · {earned} of {badges.length}</span>
            {memberSince && <span className="text-xs text-muted">Member since {memberSince}</span>}
          </div>
          <div className="grid grid-cols-4 gap-2.5">
            {badges.map((b) => (
              <div key={b.key} className="flex flex-col items-center gap-1.5">
                <span className={`flex h-[52px] w-[52px] items-center justify-center rounded-full ${b.earned ? 'border border-[#C9A046]/70 bg-gold/20 text-[#9A7420] [html[data-theme=dark]_&]:text-gold' : 'border border-dashed border-line-strong bg-card text-muted/70'}`}>
                  {b.icon}
                </span>
                <span className={`text-center text-[10px] ${b.earned ? 'text-ink/80' : 'text-muted'}`}>{b.label}</span>
              </div>
            ))}
          </div>
        </div>
      </AnimatedCard>
    </div>
  )
}
