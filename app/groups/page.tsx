'use client'

import { useEffect, useRef, useState } from 'react'
import Link from 'next/link'
import { supabase } from '@/lib/supabaseClient'
import { getTodayET } from '@/lib/getTodayET'
import { GENERIC_QUESTION } from '@/lib/devotionUtils'
import { useSession } from '@/components/SessionProvider'
import AnimatedCard from '@/components/AnimatedCard'
import { GlobeIcon, PlusIcon } from '@/components/icons'

type Group = { id: string; name: string; description: string | null; is_public?: boolean }
type LastMessage = { content: string; created_at: string; user_id: string | null; display_name: string; is_system: boolean }
type Member = { user_id: string; display_name: string | null; avatar_url: string | null }

const GROUP_COLORS = ['#4f86c6', '#e07b54', '#5aab7e', '#9b6bbf', '#d4a843', '#4eadb5', '#c95f7a', '#7a8fbf']

function groupColor(name: string) {
  let hash = 0
  for (let i = 0; i < name.length; i++) hash = name.charCodeAt(i) + ((hash << 5) - hash)
  return GROUP_COLORS[Math.abs(hash) % GROUP_COLORS.length]
}

function groupInitials(name: string) {
  const words = name.trim().split(/\s+/)
  if (words.length === 1) return words[0].slice(0, 2).toUpperCase()
  return (words[0][0] + words[1][0]).toUpperCase()
}

function formatMessageTime(iso: string): string {
  const date = new Date(iso)
  const diffMin = Math.floor((Date.now() - date.getTime()) / 60000)
  const diffHr = Math.floor(diffMin / 60)
  const diffDay = Math.floor(diffHr / 24)
  if (diffMin < 1) return 'now'
  if (diffMin < 60) return `${diffMin}m`
  if (diffHr < 24) return `${diffHr}h`
  if (diffDay === 1) return 'Yesterday'
  if (diffDay < 7) return date.toLocaleDateString('en-US', { weekday: 'short' })
  return date.toLocaleDateString('en-US', { month: 'short', day: 'numeric' })
}

function initials(name: string | null) {
  return (name ?? '?').split(' ').map((n) => n[0]).join('').toUpperCase().slice(0, 2) || '?'
}

const COMMUNITY_RULES = `This is an open community for anyone on the recovery journey. All are welcome here.

To keep this a safe space for everyone:
• Treat every member with kindness and respect
• No harassment, threats, or harmful content
• No sharing of personal contact information
• Keep conversations rooted in support and encouragement
• Lift one another up — we are all on this journey together

We have zero tolerance for objectionable content or abusive behavior. Members who do not follow these guidelines may be removed at any time, and reports are reviewed within 24 hours.`

export default function GroupsPage() {
  const { user, unreadByGroup } = useSession()
  const [groups, setGroups] = useState<Group[]>([])
  const [publicGroups, setPublicGroups] = useState<Group[]>([])
  const [publicCounts, setPublicCounts] = useState<Record<string, number>>({})
  const [loading, setLoading] = useState(true)
  const [lastMessages, setLastMessages] = useState<Record<string, LastMessage>>({})
  const [memberCounts, setMemberCounts] = useState<Record<string, number>>({})
  const [readToday, setReadToday] = useState<Record<string, Member[]>>({})
  const [question, setQuestion] = useState<string | null>(null)
  const [showRules, setShowRules] = useState<string | null>(null)
  const [showAdd, setShowAdd] = useState(false)
  const [joining, setJoining] = useState(false)
  const channelsRef = useRef<ReturnType<typeof supabase.channel>[]>([])
  const { month, day } = getTodayET()

  async function fetchLastMessages(uid: string, groupIds: string[]) {
    const results = await Promise.all(
      groupIds.map((gid) =>
        supabase.from('group_messages').select('group_id, content, created_at, user_id, is_system').eq('group_id', gid).order('created_at', { ascending: false }).limit(1).maybeSingle()
      )
    )
    const messages = results.map((r) => r.data).filter((m): m is NonNullable<typeof m> => !!m)
    const senderIds = Array.from(new Set(messages.map((m) => m.user_id).filter((x): x is string => !!x)))
    const nameMap: Record<string, string> = {}
    if (senderIds.length) {
      const { data: names } = await supabase.rpc('get_member_display_names', { member_ids: senderIds })
      ;(names ?? []).forEach((n: { id: string; display_name: string }) => { nameMap[n.id] = n.display_name })
    }
    const result: Record<string, LastMessage> = {}
    for (const m of messages) {
      result[m.group_id] = {
        content: m.content,
        created_at: m.created_at,
        user_id: m.user_id,
        is_system: !!m.is_system,
        display_name: m.is_system ? 'Today’s question' : m.user_id === uid ? 'You' : (nameMap[m.user_id ?? ''] ?? 'Someone').split(' ')[0],
      }
    }
    setLastMessages(result)
  }

  async function fetchReadToday(groupIds: string[]) {
    const [membersRes, readRes] = await Promise.all([
      supabase.from('group_members').select('group_id, user_id').in('group_id', groupIds),
      supabase.rpc('get_groups_read_today', { group_ids: groupIds }),
    ])
    const counts: Record<string, number> = {}
    ;(membersRes.data ?? []).forEach((m: { group_id: string }) => { counts[m.group_id] = (counts[m.group_id] ?? 0) + 1 })
    setMemberCounts(counts)
    const rows = ((readRes.data as { group_id: string; user_id: string }[] | null) ?? [])
    const ids = Array.from(new Set(rows.map((r) => r.user_id)))
    type P = { id: string; display_name: string | null; avatar_url: string | null }
    const profiles: P[] = ids.length ? ((await supabase.from('profiles').select('id, display_name, avatar_url').in('id', ids)).data ?? []) : []
    const pmap = new Map<string, P>(profiles.map((p) => [p.id, p]))
    const byGroup: Record<string, Member[]> = {}
    rows.forEach((r) => {
      const p = pmap.get(r.user_id)
      ;(byGroup[r.group_id] ??= []).push({ user_id: r.user_id, display_name: p?.display_name ?? null, avatar_url: p?.avatar_url ?? null })
    })
    setReadToday(byGroup)
  }

  useEffect(() => {
    if (user === undefined) return
    if (user === null) { window.location.href = '/login'; return }
    const uid = user.id
    async function init() {
      const [memberRows, allPublicRes, devRes] = await Promise.all([
        supabase.from('group_members').select('group_id').eq('user_id', uid),
        supabase.from('groups').select('id, name, description, is_public').eq('is_public', true),
        supabase.from('devotions').select('reflection_question').eq('month', month).eq('day', day).maybeSingle(),
      ])
      setQuestion(devRes.data?.reflection_question ?? GENERIC_QUESTION)

      const groupIds = (memberRows.data ?? []).map((r: { group_id: string }) => r.group_id)
      const joined = new Set(groupIds)
      const unjoined = (allPublicRes.data ?? []).filter((g: Group) => !joined.has(g.id))
      if (unjoined.length) {
        const pubIds = unjoined.map((g: Group) => g.id)
        const [{ data: bans }, { data: counts }] = await Promise.all([
          supabase.from('group_bans').select('group_id').eq('user_id', uid).in('group_id', pubIds),
          supabase.from('group_members').select('group_id').in('group_id', pubIds),
        ])
        const banned = new Set((bans ?? []).map((b: { group_id: string }) => b.group_id))
        setPublicGroups(unjoined.filter((g: Group) => !banned.has(g.id)))
        const c: Record<string, number> = {}
        ;(counts ?? []).forEach((m: { group_id: string }) => { c[m.group_id] = (c[m.group_id] ?? 0) + 1 })
        setPublicCounts(c)
      }

      if (groupIds.length === 0) { setLoading(false); return }
      const { data: groupsData } = await supabase.from('groups').select('id, name, description, is_public').in('id', groupIds).order('created_at', { ascending: false })
      setGroups((groupsData ?? []).sort((a: Group, b: Group) => (a.is_public === b.is_public ? 0 : a.is_public ? -1 : 1)))
      setLoading(false)

      fetchLastMessages(uid, groupIds)
      fetchReadToday(groupIds)

      channelsRef.current.forEach((ch) => supabase.removeChannel(ch))
      channelsRef.current = groupIds.map((gid) =>
        supabase.channel(`groups_page_${gid}`)
          .on('postgres_changes', { event: 'INSERT', schema: 'public', table: 'group_messages', filter: `group_id=eq.${gid}` }, () => fetchLastMessages(uid, groupIds))
          .subscribe()
      )
    }
    init()
    return () => { channelsRef.current.forEach((ch) => supabase.removeChannel(ch)) }
  // eslint-disable-next-line react-hooks/exhaustive-deps
  }, [user])

  async function joinPublic(groupId: string) {
    if (!user || joining) return
    setJoining(true)
    const { data: ban } = await supabase.from('group_bans').select('id').eq('group_id', groupId).eq('user_id', user.id).maybeSingle()
    if (ban) { setJoining(false); setShowRules(null); return }
    await supabase.from('group_members').insert({ group_id: groupId, user_id: user.id, role: 'member' })
    await supabase.from('group_read_receipts').upsert({ user_id: user.id, group_id: groupId, last_read_at: new Date().toISOString() }, { onConflict: 'user_id,group_id' })
    window.dispatchEvent(new CustomEvent('uncovery:groups-changed'))
    setShowRules(null)
    setJoining(false)
    window.location.href = `/groups/${groupId}`
  }

  if (loading) {
    return (
      <div className="pt-1 space-y-3 animate-pulse">
        <div className="flex items-end justify-between"><div className="space-y-2"><div className="h-7 w-28 rounded bg-card" /><div className="h-3 w-44 rounded bg-card" /></div><div className="h-11 w-11 rounded-[14px] bg-card" /></div>
        <div className="h-20 rounded-2xl bg-card" />
        {[0, 1].map((i) => <div key={i} className="h-28 rounded-2xl bg-card" />)}
      </div>
    )
  }

  return (
    <div className="pt-1 space-y-3">
      <div className="flex items-end justify-between pb-1">
        <div className="flex flex-col gap-0.5">
          <h1 className="font-display text-[26px] font-semibold leading-[1.2] text-ink">Groups</h1>
          <p className="text-[13px] text-muted">Read together. Reflect together.</p>
        </div>
        <button onClick={() => setShowAdd(true)} aria-label="New group or join with code" className="flex h-11 w-11 items-center justify-center rounded-[14px] bg-steel text-white"><PlusIcon /></button>
      </div>

      {/* Today's question banner */}
      {question && groups.length > 0 && (
        <AnimatedCard delay={0}>
          <div className="flex flex-col gap-1.5 rounded-2xl bg-navy px-4 py-3.5 text-white">
            <span className="eyebrow text-white/70">Posted to every group at 6 AM</span>
            <p className="font-display text-[15.5px] leading-[1.45]">Today&apos;s question: {question.charAt(0).toLowerCase() + question.slice(1)}</p>
          </div>
        </AnimatedCard>
      )}

      {/* Group cards */}
      {groups.length === 0 ? (
        <AnimatedCard>
          <div className="flex flex-col gap-2 rounded-2xl border border-line bg-card px-6 py-8">
            <p className="font-display text-lg font-semibold text-ink">You weren&apos;t meant to do this alone.</p>
            <p className="text-sm leading-relaxed text-muted">Start a private group for friends, family or a recovery circle, or join the open community below. Every morning the day&apos;s question lands in the chat.</p>
          </div>
        </AnimatedCard>
      ) : (
        groups.map((g, i) => {
          const last = lastMessages[g.id]
          const readers = readToday[g.id] ?? []
          const total = memberCounts[g.id] ?? 0
          const unread = unreadByGroup[g.id] ?? 0
          const community = g.is_public === true
          return (
            <AnimatedCard key={g.id} delay={0.05 + i * 0.05}>
              <Link href={`/groups/${g.id}`} className={`flex flex-col gap-2.5 rounded-2xl px-4 py-3.5 ${community ? 'bg-gradient-to-br from-[#2A5280] to-navy text-white' : 'border border-line bg-card text-ink'}`}>
                <div className="flex items-center gap-3">
                  <span className={`flex h-11 w-11 shrink-0 items-center justify-center rounded-[14px] text-sm font-bold text-white ${community ? 'bg-white/15' : ''}`} style={community ? undefined : { background: groupColor(g.name) }}>
                    {community ? <GlobeIcon /> : groupInitials(g.name)}
                  </span>
                  <span className="flex min-w-0 flex-1 flex-col gap-0.5">
                    <span className="text-[15px] font-semibold">{g.name}</span>
                    <span className={`truncate text-[12.5px] ${community ? 'text-white/75' : 'text-muted'}`}>
                      {last ? (
                        <><strong className={`font-semibold ${community ? 'text-white' : 'text-ink'}`}>{last.display_name}:</strong> {last.content.replace(/\n+/g, ' ')}</>
                      ) : g.description ?? 'No messages yet.'}
                    </span>
                  </span>
                  <span className="flex flex-col items-end gap-1">
                    {last && <span className={`text-[11px] ${community ? 'text-white/70' : 'text-muted'}`}>{formatMessageTime(last.created_at)}</span>}
                    {unread > 0 && <span className="flex h-5 min-w-5 items-center justify-center rounded-full bg-sunrise px-1.5 text-[11px] font-bold text-white">{unread > 99 ? '99+' : unread}</span>}
                  </span>
                </div>
                <div className={`flex items-center gap-2 border-t pt-2.5 ${community ? 'border-white/15' : 'border-line'}`}>
                  {readers.length > 0 ? (
                    <>
                      <span className="flex">
                        {readers.slice(0, 3).map((m, j) => (
                          <span key={m.user_id} className={`flex h-[22px] w-[22px] items-center justify-center overflow-hidden rounded-full border-2 text-[8px] font-semibold text-white ${community ? 'border-navy' : 'border-card'} ${j > 0 ? '-ml-[7px]' : ''}`} style={{ background: GROUP_COLORS[(j + 2) % GROUP_COLORS.length] }}>
                            {m.avatar_url
                              // eslint-disable-next-line @next/next/no-img-element
                              ? <img src={m.avatar_url} alt="" className="h-full w-full object-cover" />
                              : initials(m.display_name)}
                          </span>
                        ))}
                      </span>
                      <span className={`text-xs font-medium ${community ? 'text-white/85' : 'text-link'}`}>{readers.length} of {total} read today&apos;s devotion</span>
                    </>
                  ) : (
                    <span className={`text-xs ${community ? 'text-white/70' : 'text-muted'}`}>Nobody has read yet today. Be the first.</span>
                  )}
                </div>
              </Link>
            </AnimatedCard>
          )
        })
      )}

      {/* Open community */}
      {publicGroups.length > 0 && (
        <>
          <p className="eyebrow pt-1.5 text-muted">Open community</p>
          {publicGroups.map((g, i) => (
            <AnimatedCard key={g.id} delay={0.1 + i * 0.05}>
              <button onClick={() => setShowRules(g.id)} className="flex w-full items-center gap-3 rounded-2xl bg-gradient-to-br from-[#2A5280] to-navy px-4 py-3.5 text-left text-white">
                <span className="flex h-11 w-11 shrink-0 items-center justify-center rounded-[14px] bg-white/15"><GlobeIcon /></span>
                <span className="flex min-w-0 flex-1 flex-col gap-0.5">
                  <span className="text-[15px] font-semibold">{g.name}</span>
                  <span className="text-[12.5px] text-white/75">{publicCounts[g.id] ?? 0} members · moderated daily</span>
                </span>
                <span className="rounded-full bg-white px-3 py-1.5 text-xs font-semibold text-navy">Join</span>
              </button>
            </AnimatedCard>
          ))}
        </>
      )}

      <p className="pb-2 text-xs leading-[1.5] text-muted">Long-press any message to react, report, or block someone. Reports are reviewed within 24 hours.</p>

      {/* Add sheet */}
      {showAdd && (
        <div className="fixed inset-0 z-40 flex items-end justify-center bg-black/35" onClick={() => setShowAdd(false)}>
          <div className="w-full max-w-reading space-y-2 rounded-t-2xl bg-card p-5 pb-8" onClick={(e) => e.stopPropagation()}>
            <Link href="/groups/new" className="flex h-12 items-center rounded-xl bg-steel px-4 text-sm font-semibold text-white">Create a group</Link>
            <Link href="/groups/join" className="flex h-12 items-center rounded-xl border border-line-strong px-4 text-sm font-semibold text-ink">Join with a code</Link>
            <button onClick={() => setShowAdd(false)} className="h-11 w-full text-sm text-muted">Cancel</button>
          </div>
        </div>
      )}

      {/* Community rules */}
      {showRules && (
        <div className="fixed inset-0 z-[60] flex items-center justify-center bg-black/50 px-4" onClick={() => setShowRules(null)}>
          <div className="w-full max-w-sm overflow-hidden rounded-2xl border border-line bg-card" onClick={(e) => e.stopPropagation()}>
            <div className="border-b border-line px-6 pb-4 pt-6">
              <p className="eyebrow text-accent">Before you join</p>
              <h2 className="mt-1 font-display text-lg font-semibold text-ink">Community guidelines</h2>
            </div>
            <div className="max-h-64 overflow-y-auto px-6 py-4">
              {COMMUNITY_RULES.split('\n').map((line, i) => (
                <p key={i} className={`text-sm leading-relaxed text-ink ${line === '' ? 'mt-3' : ''}`}>{line}</p>
              ))}
            </div>
            <div className="space-y-2 px-6 pb-6 pt-2">
              <button onClick={() => joinPublic(showRules)} disabled={joining} className="h-12 w-full rounded-xl bg-steel text-sm font-semibold text-white disabled:opacity-60">{joining ? 'Joining…' : 'I agree — join the community'}</button>
              <button onClick={() => setShowRules(null)} className="h-10 w-full text-sm text-muted">Cancel</button>
            </div>
          </div>
        </div>
      )}
    </div>
  )
}
