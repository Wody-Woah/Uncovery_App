'use client'

import { useEffect, useState } from 'react'
import Link from 'next/link'
import { supabase } from '@/lib/supabaseClient'
import { getTodayET, getETDateString } from '@/lib/getTodayET'
import { MONTHS } from '@/lib/constants'
import { computeDaysClean, dayOfYear, formatLongDate, getLocalDateString, greetingFor, isEvening } from '@/lib/dates'
import { computeStreak, STREAK_MILESTONES, type StreakMilestone } from '@/lib/streaks'
import { applyGraceIfNeeded } from '@/lib/grace'
import { formatCleanSince, nextMilestone, milestoneToday } from '@/lib/cleanTime'
import { getUserFlags, shownStreakMilestones, updateUserFlags, type UserFlags } from '@/lib/userFlags'
import { readMinutes, themeImageUrl } from '@/lib/devotionUtils'
import { useSession } from '@/components/SessionProvider'
import { useTheme } from '@/components/ThemeProvider'
import Avatar from '@/components/Avatar'
import AnimatedCard from '@/components/AnimatedCard'
import StreakMilestoneModal from '@/components/StreakMilestoneModal'
import { ArrowRightIcon, CheckIcon, ChevronRightIcon, HeartIcon } from '@/components/icons'

type DevotionPreview = { title: string; verse_reference: string; body: string; month: number; day: number }
type GroupActivity = {
  id: string
  name: string
  memberCount: number
  readToday: { user_id: string; display_name: string | null; avatar_url: string | null }[]
  last: { display_name: string; content: string } | null
}
type Update = { id: string; title: string }

const AVATAR_COLORS = ['#4f86c6', '#5aab7e', '#9b6bbf', '#d4a843', '#4eadb5', '#c95f7a']

function initials(name: string | null) {
  return (name ?? '?').split(' ').map((n) => n[0]).join('').toUpperCase().slice(0, 2) || '?'
}

export default function TodayHomePage() {
  const { user, profile } = useSession()
  const { resolved } = useTheme()
  const [ready, setReady] = useState(false)
  const [devotion, setDevotion] = useState<DevotionPreview | null>(null)
  const [themeTitle, setThemeTitle] = useState<string | null>(null)
  const [readToday, setReadToday] = useState(false)
  const [streak, setStreak] = useState(0)
  const [freezes, setFreezes] = useState(0)
  const [thisYear, setThisYear] = useState(0)
  const [cleanDate, setCleanDate] = useState<string | null>(null)
  const [group, setGroup] = useState<GroupActivity | null>(null)
  const [update, setUpdate] = useState<Update | null>(null)
  const [updateIsNew, setUpdateIsNew] = useState(false)
  const [checkedInToday, setCheckedInToday] = useState(false)
  const [milestone, setMilestone] = useState<StreakMilestone | null>(null)
  const [streakStart, setStreakStart] = useState<string | null>(null)
  const [flags, setFlags] = useState<UserFlags | null>(null)
  const [heroImgOk, setHeroImgOk] = useState(true)
  const { unreadByGroup } = useSession()

  const { month, day, year } = getTodayET()
  const todayET = getETDateString()
  const now = new Date()
  const hour = now.getHours()
  const evening = isEvening(hour)
  const todayLocal = getLocalDateString(now)

  useEffect(() => {
    if (user === undefined) return
    if (user === null) { window.location.href = '/login'; return }

    async function init(userId: string) {
      try {
        const f = await getUserFlags(userId)
        if (!f || !f.has_seen_welcome) { window.location.href = '/welcome'; return }
        if (!f.has_seen_onboarding) { window.location.href = '/onboarding'; return }
        setFlags(f)

        void supabase.rpc('record_user_activity').then(() => {})

        const [devRes, themeRes, readsRes, profileRes, memberRes, updateRes] = await Promise.all([
          supabase.from('devotions').select('title, verse_reference, body, month, day').eq('month', month).eq('day', day).eq('published', true).maybeSingle(),
          supabase.from('month_themes').select('theme_title').eq('month', month).maybeSingle(),
          supabase.from('devotion_reads').select('read_on').eq('user_id', userId).order('read_on', { ascending: false }).limit(800),
          supabase.from('profiles').select('clean_date, streak_freezes, grace_days_used, grace_awarded_on').eq('id', userId).maybeSingle(),
          supabase.from('group_members').select('group_id').eq('user_id', userId),
          supabase.from('author_updates').select('id, title').eq('published', true).order('pinned', { ascending: false }).order('published_at', { ascending: false, nullsFirst: false }).order('created_at', { ascending: false }).limit(1).maybeSingle(),
        ])

        setDevotion(devRes.data ?? null)
        setThemeTitle(themeRes.data?.theme_title ?? null)
        setCleanDate(profileRes.data?.clean_date ?? null)

        const reads = (readsRes.data ?? []).map((r: { read_on: string }) => r.read_on)
        setReadToday(reads.includes(todayET))
        setThisYear(reads.filter((d) => d.startsWith(`${year}-`)).length)

        // Grace days: spend one on yesterday if it was missed and the run would otherwise break.
        const grace = await applyGraceIfNeeded(userId, reads, {
          streak_freezes: profileRes.data?.streak_freezes ?? 0,
          grace_days_used: profileRes.data?.grace_days_used ?? [],
          grace_awarded_on: profileRes.data?.grace_awarded_on ?? null,
        }, todayET)
        setFreezes(grace.banked)
        const s = computeStreak(reads, grace.graceDays, todayET)
        setStreak(s.current)
        setStreakStart(s.start)

        const shown = shownStreakMilestones(f, s.start)
        const hit = STREAK_MILESTONES.find((m) => m.days === s.current && !shown.includes(m.days))
        if (hit) setMilestone(hit)

        if (updateRes.data) {
          setUpdate(updateRes.data)
          setUpdateIsNew(!(f.read_update_ids ?? []).includes(updateRes.data.id))
        }

        // Evening check-in state (table arrives with phase 3; ignore errors until then)
        try {
          const { data: ci } = await supabase.from('check_ins').select('id').eq('user_id', userId).eq('checkin_date', todayLocal).maybeSingle()
          setCheckedInToday(!!ci)
        } catch {}

        // Group activity: the group with the most recent message
        const groupIds = (memberRes.data ?? []).map((m: { group_id: string }) => m.group_id)
        if (groupIds.length > 0) {
          const { data: lastMsg } = await supabase
            .from('group_messages')
            .select('group_id, user_id, content')
            .in('group_id', groupIds)
            .order('created_at', { ascending: false })
            .limit(1)
            .maybeSingle()
          const gid = lastMsg?.group_id ?? groupIds[0]
          const [gRes, membersRes, readRes] = await Promise.all([
            supabase.from('groups').select('id, name').eq('id', gid).maybeSingle(),
            supabase.from('group_members').select('user_id').eq('group_id', gid),
            supabase.rpc('get_groups_read_today', { group_ids: [gid] }),
          ])
          if (gRes.data) {
            const readIds: string[] = ((readRes.data as { user_id: string }[] | null) ?? []).map((r) => r.user_id)
            const idsToName = Array.from(new Set([...readIds, ...(lastMsg ? [lastMsg.user_id] : [])]))
            const { data: profiles } = idsToName.length
              ? await supabase.from('profiles').select('id, display_name, avatar_url').in('id', idsToName)
              : { data: [] as { id: string; display_name: string | null; avatar_url: string | null }[] }
            const pmap = new Map((profiles ?? []).map((p) => [p.id, p]))
            setGroup({
              id: gRes.data.id,
              name: gRes.data.name,
              memberCount: membersRes.data?.length ?? 0,
              readToday: readIds.map((id) => ({ user_id: id, display_name: pmap.get(id)?.display_name ?? null, avatar_url: pmap.get(id)?.avatar_url ?? null })),
              last: lastMsg
                ? { display_name: lastMsg.user_id === userId ? 'You' : (pmap.get(lastMsg.user_id)?.display_name ?? 'Someone').split(' ')[0], content: lastMsg.content }
                : null,
            })
          }
        }
      } catch {
        // show whatever loaded
      } finally {
        setReady(true)
      }
    }
    init(user.id)
  // eslint-disable-next-line react-hooks/exhaustive-deps
  }, [user])

  // Clean-time milestone reached today → full-screen milestone (phase 3 route)
  useEffect(() => {
    if (!ready || !cleanDate || !flags || !user) return
    const hit = milestoneToday(cleanDate, todayLocal)
    if (!hit) return
    if ((flags.shown_clean_milestones ?? []).includes(hit.days)) return
    if (milestone) return // one celebration per load; the streak modal goes first
    window.location.href = `/milestone/${hit.days}`
  // eslint-disable-next-line react-hooks/exhaustive-deps
  }, [ready, cleanDate, flags, milestone])

  async function dismissMilestone() {
    if (!milestone || !user) return
    const shown = shownStreakMilestones(flags, streakStart)
    const next = { start: streakStart, days: [...shown, milestone.days] }
    setFlags((f) => (f ? { ...f, shown_streak_milestones: next } : f))
    setMilestone(null)
    await updateUserFlags(user.id, { shown_streak_milestones: next })
  }

  const firstName = (profile?.display_name ?? '').split(' ')[0]
  const greeting = `${greetingFor(hour)}${firstName ? `, ${firstName}` : ''}.`
  const minutes = devotion ? readMinutes(devotion.body) : 0
  const daysClean = cleanDate ? computeDaysClean(cleanDate, todayLocal) : null
  const next = cleanDate ? nextMilestone(cleanDate, todayLocal) : null
  const dark = resolved === 'dark'

  if (!ready) {
    return (
      <div className="space-y-3.5 pt-1 animate-pulse">
        <div className="space-y-2"><div className="h-3 w-36 rounded bg-card" /><div className="h-7 w-56 rounded bg-card" /></div>
        <div className="h-56 rounded-[20px] bg-card" />
        <div className="grid grid-cols-2 gap-3"><div className="h-24 rounded-2xl bg-card" /><div className="h-24 rounded-2xl bg-card" /></div>
        <div className="h-16 rounded-2xl bg-card" />
        <div className="h-16 rounded-2xl bg-card" />
      </div>
    )
  }

  const heroCard = devotion && (
    <Link href="/today/read" className="block rounded-[20px] overflow-hidden bg-navy text-white shadow-hero">
      <div className="relative h-[104px] bg-gradient-to-br from-[#2A5280] via-navy to-[#162845]">
        {heroImgOk && (
          // eslint-disable-next-line @next/next/no-img-element
          <img src={themeImageUrl(month)} alt="" onError={() => setHeroImgOk(false)} className="absolute inset-0 h-full w-full object-cover" />
        )}
        <div className="absolute inset-0 bg-gradient-to-b from-navy/30 via-navy/50 to-navy" />
        <svg width="100%" height="104" viewBox="0 0 390 104" preserveAspectRatio="none" aria-hidden className="absolute inset-0">
          <circle cx="300" cy="112" r="70" fill="#E0B35A" opacity=".18" />
          <circle cx="300" cy="112" r="42" fill="#E0B35A" opacity=".22" />
        </svg>
        <span className="absolute left-[18px] top-4 eyebrow text-white/75 tracking-[.14em]">
          Today{themeTitle ? ` · ${themeTitle}` : ''} · Day {dayOfYear(month, day)} of 365
        </span>
        <span className="absolute right-4 top-3.5 rounded-full border border-white/30 bg-white/15 px-2.5 py-1 text-[11px] font-semibold">{minutes} min</span>
      </div>
      <div className="px-[18px] pt-4 pb-[18px] flex flex-col gap-2.5">
        <div>
          <h2 className="font-display font-semibold text-[21px] leading-[1.25] text-white">{devotion.title}</h2>
          <p className="text-[13px] text-white/70 mt-0.5">{devotion.verse_reference}</p>
        </div>
        <span className="inline-flex h-11 items-center justify-center gap-2 rounded-xl bg-white text-navy font-semibold text-sm">
          Read today&apos;s devotion <ArrowRightIcon />
        </span>
      </div>
    </Link>
  )

  const readCard = devotion && (
    <Link href="/today/read" className="flex items-center gap-3 rounded-2xl bg-[#F7F1E6] px-3.5 py-3 text-[#1E3A52]">
      <span className="flex h-9 w-9 shrink-0 items-center justify-center rounded-xl bg-[#1E3A52]/10 text-[#1E3A52]"><CheckIcon /></span>
      <span className="flex min-w-0 flex-1 flex-col gap-0.5">
        <span className="text-sm font-semibold truncate">Read {evening ? 'this morning' : 'today'} · {devotion.title}</span>
        <span className="text-xs text-[#5F7F96]">Read it again, or revisit your note</span>
      </span>
      <ChevronRightIcon className="text-[#5F7F96] shrink-0" />
    </Link>
  )

  const checkInCard = checkedInToday ? (
    <div className="flex items-center gap-3 rounded-2xl border border-gold/40 bg-card px-3.5 py-3">
      <span className="flex h-9 w-9 shrink-0 items-center justify-center rounded-xl bg-gold/15 text-gold"><CheckIcon /></span>
      <span className="flex flex-col gap-0.5"><span className="text-sm font-semibold text-ink">Day closed</span><span className="text-xs text-muted">Your evening check-in is saved. Rest well.</span></span>
    </div>
  ) : (
    <Link href="/checkin" className="block rounded-[20px] overflow-hidden border border-gold/40 bg-card text-ink shadow-hero">
      <div className="px-[18px] pt-4 pb-[18px] flex flex-col gap-3">
        <div className="flex items-center justify-between">
          <span className="eyebrow tracking-[.14em] text-gold">Evening check-in</span>
          <span className="text-[11px] text-muted">10 seconds</span>
        </div>
        <h2 className="font-display font-semibold text-[21px] leading-[1.25]">How did today go?</h2>
        <p className="text-[13px] leading-[1.45] text-muted">Stayed clean, how you feel, one thing you&apos;re grateful for. Private, and it closes the day.</p>
        <span className="inline-flex h-11 items-center justify-center rounded-xl bg-gold text-[#1E2A3A] font-semibold text-sm">Close the day</span>
      </div>
    </Link>
  )

  return (
    <div className="space-y-3.5 pt-1">
      {milestone && <StreakMilestoneModal milestone={milestone} onDismiss={dismissMilestone} />}

      <div className="flex items-end justify-between gap-3">
        <div className="flex flex-col gap-0.5">
          <p className="text-xs font-medium uppercase tracking-[.12em] text-muted">{formatLongDate(now)}</p>
          <h1 className="font-display font-semibold text-[26px] leading-[1.2] text-ink">{greeting}</h1>
        </div>
        {!profile?.avatar_url && (
          <Link href="/profile" className="hidden md:block"><Avatar avatarUrl={null} displayName={profile?.display_name} size="md" /></Link>
        )}
      </div>

      {/* Evening leads with the check-in; the reading follows. */}
      {evening ? (
        <>
          <AnimatedCard delay={0}>{checkInCard}</AnimatedCard>
          <AnimatedCard delay={0.06}>{readToday ? readCard : heroCard}</AnimatedCard>
        </>
      ) : (
        <AnimatedCard delay={0}>{readToday ? readCard : heroCard}</AnimatedCard>
      )}

      {!devotion && (
        <div className="rounded-2xl border border-line bg-card p-6 text-center">
          <p className="text-sm text-muted">No devotion for today yet.</p>
          <Link href="/browse" className="text-sm font-semibold text-link mt-1 inline-block">Browse the calendar</Link>
        </div>
      )}

      {/* Streak and clean tiles */}
      <AnimatedCard delay={0.1}>
        <div className="grid grid-cols-2 gap-3">
          <Link href="/journey" className="flex flex-col gap-1.5 rounded-2xl border border-line bg-card px-4 py-3.5 text-ink">
            <span className="eyebrow text-muted">{evening ? 'Streak' : 'Reading streak'}</span>
            <span className="font-display text-[30px] font-semibold leading-none tabular">
              {streak} <span className="font-sans text-sm font-medium text-muted">{streak === 1 ? 'day' : 'days'}</span>
            </span>
            <span className={`text-xs font-medium ${readToday ? (dark ? 'text-gold' : 'text-steel') : 'text-link'}`}>
              {readToday ? 'Today counted' : freezes > 0 ? `${freezes} grace ${freezes === 1 ? 'day' : 'days'} saved` : 'Read today to keep it'}
            </span>
          </Link>

          {cleanDate && daysClean !== null ? (
            <Link href="/journey" className="flex flex-col gap-1.5 rounded-2xl border border-line bg-card px-4 py-3.5 text-ink">
              <span className="eyebrow text-muted">{evening ? 'Clean' : 'Days clean'}</span>
              <span className="font-display text-[30px] font-semibold leading-none tabular">{daysClean.toLocaleString()}</span>
              <span className={`text-xs font-medium ${evening ? 'text-muted' : 'text-sunrise'}`}>
                {evening ? `since ${formatCleanSince(cleanDate)}` : next ? `${next.daysAway} ${next.daysAway === 1 ? 'day' : 'days'} to ${next.label}` : `since ${formatCleanSince(cleanDate)}`}
              </span>
            </Link>
          ) : (
            <Link href={profile?.intent === 'recovery' || !profile?.intent ? '/profile' : '/journey'} className="flex flex-col gap-1.5 rounded-2xl border border-line bg-card px-4 py-3.5 text-ink">
              <span className="eyebrow text-muted">{profile?.intent === 'recovery' || !profile?.intent ? 'Days clean' : 'This year'}</span>
              <span className="font-display text-[30px] font-semibold leading-none tabular">
                {profile?.intent === 'recovery' || !profile?.intent ? '—' : thisYear}
              </span>
              <span className="text-xs font-medium text-link">
                {profile?.intent === 'recovery' || !profile?.intent ? 'Add your clean date' : 'days read'}
              </span>
            </Link>
          )}
        </div>
      </AnimatedCard>

      {/* Support strip */}
      <AnimatedCard delay={0.14}>
        <Link href="/support" className="flex items-center gap-3 rounded-2xl border border-sunrise/35 bg-card px-3.5 py-3 text-ink">
          <span className="flex h-9 w-9 shrink-0 items-center justify-center rounded-xl bg-sunrise/15 text-sunrise"><HeartIcon /></span>
          <span className="flex min-w-0 flex-1 flex-col gap-0.5">
            <span className="text-sm font-semibold">Having a hard moment?</span>
            <span className="text-xs text-muted">{evening ? 'Nights are the hard part. One tap, any time.' : 'Breathe, read, or reach someone. One tap.'}</span>
          </span>
          <ChevronRightIcon className="text-muted shrink-0" />
        </Link>
      </AnimatedCard>

      {/* Group activity */}
      <AnimatedCard delay={0.18}>
        {group ? (
          <Link href={`/groups/${group.id}`} className="flex items-center gap-3 rounded-2xl border border-line bg-card px-3.5 py-3 text-ink">
            <span className="flex shrink-0">
              {group.readToday.slice(0, 3).map((m, i) => (
                <span
                  key={m.user_id}
                  className={`flex h-7 w-7 items-center justify-center overflow-hidden rounded-full border-2 border-card text-[10px] font-semibold text-white ${i > 0 ? '-ml-2' : ''}`}
                  style={{ background: AVATAR_COLORS[i % AVATAR_COLORS.length] }}
                >
                  {m.avatar_url
                    // eslint-disable-next-line @next/next/no-img-element
                    ? <img src={m.avatar_url} alt="" className="h-full w-full object-cover" />
                    : initials(m.display_name)}
                </span>
              ))}
              {group.readToday.length === 0 && (
                <span className="flex h-7 w-7 items-center justify-center rounded-full border border-dashed border-line-strong text-[10px] text-muted">0</span>
              )}
            </span>
            <span className="flex min-w-0 flex-1 flex-col gap-0.5">
              <span className="text-sm font-semibold truncate">
                {group.name} · {group.readToday.length}{evening ? ` of ${group.memberCount}` : ''} read today
              </span>
              <span className="text-xs text-muted truncate">
                {group.last ? `${group.last.display_name}: “${group.last.content.replace(/\n+/g, ' ')}”` : 'Nobody has posted yet today. Say good morning.'}
              </span>
            </span>
            {(unreadByGroup[group.id] ?? 0) > 0 && (
              <span className="flex h-5 min-w-5 items-center justify-center rounded-full bg-sunrise px-1.5 text-[11px] font-bold text-white">{unreadByGroup[group.id]}</span>
            )}
          </Link>
        ) : (
          <Link href="/groups" className="flex items-center gap-3 rounded-2xl border border-line bg-card px-3.5 py-3 text-ink">
            <span className="flex min-w-0 flex-1 flex-col gap-0.5">
              <span className="text-sm font-semibold">You weren&apos;t meant to do this alone</span>
              <span className="text-xs text-muted">Join the community or start a small group.</span>
            </span>
            <ChevronRightIcon className="text-muted shrink-0" />
          </Link>
        )}
      </AnimatedCard>

      {/* From George */}
      {update && (
        <AnimatedCard delay={0.22}>
          <Link href={`/updates/${update.id}`} className="flex flex-col gap-2 rounded-2xl border border-line bg-card px-4 py-3.5 text-ink">
            <div className="flex items-center justify-between">
              <span className="eyebrow text-muted">From George</span>
              {updateIsNew && <span className="rounded-full bg-accent/15 px-2 py-0.5 text-[11px] font-semibold text-accent">New</span>}
            </div>
            <p className="font-display text-[15px] leading-[1.45]">{update.title}</p>
          </Link>
        </AnimatedCard>
      )}
    </div>
  )
}
