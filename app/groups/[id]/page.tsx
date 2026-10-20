'use client'

import { useCallback, useEffect, useMemo, useRef, useState } from 'react'
import Link from 'next/link'
import { useParams, useRouter } from 'next/navigation'
import { supabase } from '@/lib/supabaseClient'
import { getTodayET } from '@/lib/getTodayET'
import { EMOJIS } from '@/lib/constants'
import { GENERIC_QUESTION } from '@/lib/devotionUtils'
import { findSafetyMatch } from '@/lib/safetyPhrases'
import { useSession } from '@/components/SessionProvider'
import Avatar from '@/components/Avatar'
import SafetyCard from '@/components/SafetyCard'
import { ChevronLeftIcon, SendIcon } from '@/components/icons'

type Group = { id: string; name: string; created_by: string; is_public: boolean }
type Message = {
  id: string
  user_id: string | null
  content: string
  created_at: string
  updated_at: string | null
  is_system: boolean
  month: number
  day: number
}
type Profile = { display_name: string | null; avatar_url: string | null }
type ReactionCounts = Record<string, { count: number; userReacted: boolean }>
type ReactionsMap = Record<string, ReactionCounts>

const PAGE_SIZE = 50
const QUICK_EMOJIS = ['🙏', '❤️', '👍', '🕊️', '✝️', '💪']
const REPORT_REASONS = ['Harassment', 'Spam', 'Inappropriate content', 'Harmful language', 'Other']

function buildReactionsMap(rows: Array<{ message_id: string; user_id: string; emoji: string }>, uid: string): ReactionsMap {
  const map: ReactionsMap = {}
  rows.forEach(({ message_id, user_id, emoji }) => {
    map[message_id] ??= {}
    map[message_id][emoji] ??= { count: 0, userReacted: false }
    map[message_id][emoji].count++
    if (user_id === uid) map[message_id][emoji].userReacted = true
  })
  return map
}

function formatTime(iso: string) {
  const d = new Date(iso)
  const time = d.toLocaleTimeString('en-US', { hour: 'numeric', minute: '2-digit' })
  if (d.toDateString() === new Date().toDateString()) return time
  return `${d.toLocaleDateString('en-US', { month: 'short', day: 'numeric' })} · ${time}`
}

export default function GroupChatPage() {
  const { id } = useParams<{ id: string }>()
  const router = useRouter()
  const { user } = useSession()
  const uidRef = useRef<string | null>(null)
  const [group, setGroup] = useState<Group | null>(null)
  const [messages, setMessages] = useState<Message[]>([])
  const [profiles, setProfiles] = useState<Record<string, Profile>>({})
  const profilesRef = useRef<Record<string, Profile>>({})
  const [members, setMembers] = useState<string[]>([])
  const [readToday, setReadToday] = useState<number>(0)
  const [reactions, setReactions] = useState<ReactionsMap>({})
  const [blocked, setBlocked] = useState<Set<string>>(new Set())
  const blockedRef = useRef<Set<string>>(new Set())
  const [question, setQuestion] = useState<string>(GENERIC_QUESTION)
  const [devotionTitle, setDevotionTitle] = useState<string | null>(null)
  const [text, setText] = useState('')
  const [sending, setSending] = useState(false)
  const [sendError, setSendError] = useState<string | null>(null)
  const [loading, setLoading] = useState(true)
  const [hasMore, setHasMore] = useState(true)
  const [loadingMore, setLoadingMore] = useState(false)
  const [sheet, setSheet] = useState<Message | null>(null)
  const [confirmDelete, setConfirmDelete] = useState(false)
  const [editingId, setEditingId] = useState<string | null>(null)
  const [editText, setEditText] = useState('')
  const [replyTo, setReplyTo] = useState<Message | null>(null)
  const [reporting, setReporting] = useState<Message | null>(null)
  const [reportReason, setReportReason] = useState<string | null>(null)
  const [reportNote, setReportNote] = useState('')
  const [reportState, setReportState] = useState<'idle' | 'sending' | 'done'>('idle')
  const [blockTarget, setBlockTarget] = useState<string | null>(null)
  const [toast, setToast] = useState<string | null>(null)
  const listRef = useRef<HTMLDivElement>(null)
  const textareaRef = useRef<HTMLTextAreaElement>(null)
  const longPress = useRef<ReturnType<typeof setTimeout> | null>(null)
  const pressMoved = useRef(false)
  const { month, day } = getTodayET()

  useEffect(() => { profilesRef.current = profiles }, [profiles])
  useEffect(() => { blockedRef.current = blocked }, [blocked])

  const coarse = typeof window !== 'undefined' && window.matchMedia('(pointer: coarse)').matches

  function showToast(msg: string) { setToast(msg); setTimeout(() => setToast(null), 2200) }

  const scrollToBottom = useCallback((smooth = false) => {
    const el = listRef.current
    if (el) el.scrollTo({ top: el.scrollHeight, behavior: smooth ? 'smooth' : 'auto' })
  }, [])

  async function ensureProfiles(ids: string[]) {
    const missing = ids.filter((x) => x && !profilesRef.current[x])
    if (!missing.length) return
    const { data } = await supabase.from('profiles').select('id, display_name, avatar_url').in('id', missing)
    const next = { ...profilesRef.current }
    ;(data ?? []).forEach((p: { id: string; display_name: string | null; avatar_url: string | null }) => { next[p.id] = { display_name: p.display_name, avatar_url: p.avatar_url } })
    profilesRef.current = next
    setProfiles(next)
  }

  async function loadReactions(ids: string[]) {
    if (!ids.length || !uidRef.current) return
    const { data } = await supabase.from('group_message_reactions').select('message_id, user_id, emoji').in('message_id', ids)
    if (data) setReactions((prev) => ({ ...prev, ...buildReactionsMap(data, uidRef.current!) }))
  }

  // Initial load
  useEffect(() => {
    if (user === undefined) return
    if (user === null) { window.location.href = '/login'; return }
    uidRef.current = user.id
    async function init(uid: string) {
      const { data: membership } = await supabase.from('group_members').select('role').eq('group_id', id).eq('user_id', uid).maybeSingle()
      if (!membership) { router.replace('/groups'); return }

      // Make sure today's question is in the chat, then load everything.
      await supabase.rpc('post_daily_question', { p_group_id: id }).then(() => {}, () => {})

      const [groupRes, membersRes, msgRes, devRes, blockedRes, readRes] = await Promise.all([
        supabase.from('groups').select('id, name, created_by, is_public').eq('id', id).maybeSingle(),
        supabase.from('group_members').select('user_id').eq('group_id', id),
        supabase.from('group_messages').select('id, user_id, content, created_at, updated_at, is_system, month, day').eq('group_id', id).order('created_at', { ascending: false }).limit(PAGE_SIZE),
        supabase.from('devotions').select('title, reflection_question').eq('month', month).eq('day', day).maybeSingle(),
        supabase.from('blocked_users').select('blocked_id').eq('user_id', uid),
        supabase.rpc('get_groups_read_today', { group_ids: [id] }),
      ])
      if (!groupRes.data) { router.replace('/groups'); return }
      setGroup(groupRes.data as Group)
      const memberIds = (membersRes.data ?? []).map((m: { user_id: string }) => m.user_id)
      setMembers(memberIds)
      setReadToday(((readRes.data as { user_id: string }[] | null) ?? []).length)
      if (devRes.data) { setDevotionTitle(devRes.data.title); if (devRes.data.reflection_question) setQuestion(devRes.data.reflection_question) }
      const blockedSet = new Set<string>((blockedRes.data ?? []).map((b: { blocked_id: string }) => b.blocked_id))
      setBlocked(blockedSet)
      blockedRef.current = blockedSet

      const page = ((msgRes.data ?? []) as Message[]).filter((m) => !m.user_id || !blockedSet.has(m.user_id)).reverse()
      setHasMore((msgRes.data ?? []).length === PAGE_SIZE)
      await ensureProfiles(Array.from(new Set([...memberIds, ...page.map((m) => m.user_id).filter((x): x is string => !!x)])))
      setMessages(page)
      await loadReactions(page.map((m) => m.id))
      setLoading(false)

      supabase.from('group_read_receipts').upsert({ user_id: uid, group_id: id, last_read_at: new Date().toISOString() }, { onConflict: 'user_id,group_id' })
        .then(() => window.dispatchEvent(new CustomEvent('uncovery:group-read', { detail: { groupId: id } })))
    }
    init(user.id)
  // eslint-disable-next-line react-hooks/exhaustive-deps
  }, [user, id])

  useEffect(() => { if (!loading) scrollToBottom() }, [loading, scrollToBottom])

  // Realtime
  useEffect(() => {
    if (!id) return
    const channel = supabase
      .channel(`chat_${id}`)
      .on('postgres_changes', { event: 'INSERT', schema: 'public', table: 'group_messages', filter: `group_id=eq.${id}` }, async (payload) => {
        const m = payload.new as Message
        if (m.user_id && blockedRef.current.has(m.user_id)) return
        if (m.user_id) await ensureProfiles([m.user_id])
        const el = listRef.current
        const nearBottom = el ? el.scrollHeight - el.scrollTop - el.clientHeight < 120 : true
        setMessages((prev) => (prev.some((x) => x.id === m.id) ? prev : [...prev, m]))
        if (nearBottom) setTimeout(() => scrollToBottom(true), 50)
        if (uidRef.current) {
          supabase.from('group_read_receipts').upsert({ user_id: uidRef.current, group_id: id, last_read_at: new Date().toISOString() }, { onConflict: 'user_id,group_id' }).then(() => {})
        }
      })
      .on('postgres_changes', { event: 'UPDATE', schema: 'public', table: 'group_messages', filter: `group_id=eq.${id}` }, (payload) => {
        const u = payload.new as Message
        setMessages((prev) => prev.map((m) => (m.id === u.id ? { ...m, content: u.content, updated_at: u.updated_at } : m)))
      })
      .on('postgres_changes', { event: 'DELETE', schema: 'public', table: 'group_messages' }, (payload) => {
        const d = payload.old as { id: string }
        setMessages((prev) => prev.filter((m) => m.id !== d.id))
      })
      .on('postgres_changes', { event: '*', schema: 'public', table: 'group_message_reactions' }, async (payload) => {
        const mid = (payload.new as { message_id?: string })?.message_id ?? (payload.old as { message_id?: string })?.message_id
        if (!mid || !uidRef.current) return
        const { data } = await supabase.from('group_message_reactions').select('message_id, user_id, emoji').eq('message_id', mid)
        setReactions((prev) => ({ ...prev, [mid]: buildReactionsMap(data ?? [], uidRef.current!)[mid] ?? {} }))
      })
      .subscribe()
    return () => { supabase.removeChannel(channel) }
  }, [id, scrollToBottom])

  // Cursor pagination on scroll-up
  async function loadOlder() {
    if (loadingMore || !hasMore || messages.length === 0) return
    setLoadingMore(true)
    const el = listRef.current
    const prevHeight = el?.scrollHeight ?? 0
    const oldest = messages[0].created_at
    const { data } = await supabase
      .from('group_messages')
      .select('id, user_id, content, created_at, updated_at, is_system, month, day')
      .eq('group_id', id)
      .lt('created_at', oldest)
      .order('created_at', { ascending: false })
      .limit(PAGE_SIZE)
    const page = ((data ?? []) as Message[]).filter((m) => !m.user_id || !blocked.has(m.user_id)).reverse()
    setHasMore((data ?? []).length === PAGE_SIZE)
    await ensureProfiles(page.map((m) => m.user_id).filter((x): x is string => !!x))
    setMessages((prev) => [...page, ...prev])
    await loadReactions(page.map((m) => m.id))
    requestAnimationFrame(() => { if (el) el.scrollTop = el.scrollHeight - prevHeight })
    setLoadingMore(false)
  }

  function onListScroll() {
    const el = listRef.current
    if (el && el.scrollTop < 80) loadOlder()
  }

  // Composer
  function autoGrow() {
    const ta = textareaRef.current
    if (!ta) return
    ta.style.height = 'auto'
    ta.style.height = `${Math.min(ta.scrollHeight, 160)}px`
  }

  async function send() {
    if (!user || !text.trim() || sending) return
    setSending(true)
    setSendError(null)
    const quote = replyTo ? `> ${replyTo.is_system ? 'Today’s question' : (profiles[replyTo.user_id ?? '']?.display_name ?? 'Someone').split(' ')[0]}: ${replyTo.content.replace(/\n+/g, ' ').slice(0, 140)}\n\n` : ''
    const { data, error } = await supabase
      .from('group_messages')
      .insert({ group_id: id, user_id: user.id, content: quote + text.trim(), month, day })
      .select('id, user_id, content, created_at, updated_at, is_system, month, day')
      .single()
    if (error) {
      setSendError(error.message.includes('UNCOVERY_BLOCKED_TERM')
        ? 'That message includes language we don’t allow here. Edit it and try again.'
        : 'Could not send. Check your connection and try again.')
    } else if (data) {
      setMessages((prev) => (prev.some((m) => m.id === data.id) ? prev : [...prev, data as Message]))
      setText('')
      setReplyTo(null)
      requestAnimationFrame(() => { autoGrow(); scrollToBottom(true) })
    }
    setSending(false)
  }

  function onComposerKey(e: React.KeyboardEvent<HTMLTextAreaElement>) {
    if (e.key === 'Enter' && !e.shiftKey && !coarse) { e.preventDefault(); send() }
  }

  // Reactions
  async function toggleReaction(messageId: string, emoji: string) {
    if (!user) return
    const already = reactions[messageId]?.[emoji]?.userReacted ?? false
    setReactions((prev) => {
      const next = { ...prev }
      const r = { ...(next[messageId] ?? {}) }
      const cur = r[emoji] ?? { count: 0, userReacted: false }
      if (already) {
        if (cur.count - 1 <= 0) delete r[emoji]
        else r[emoji] = { count: cur.count - 1, userReacted: false }
      } else {
        r[emoji] = { count: cur.count + 1, userReacted: true }
      }
      next[messageId] = r
      return next
    })
    setSheet(null)
    if (already) await supabase.from('group_message_reactions').delete().eq('message_id', messageId).eq('user_id', user.id).eq('emoji', emoji)
    else await supabase.from('group_message_reactions').insert({ message_id: messageId, user_id: user.id, emoji })
  }

  // Long press
  function pressStart(m: Message) {
    if (m.is_system) return
    pressMoved.current = false
    longPress.current = setTimeout(() => { if (!pressMoved.current) { setSheet(m); setConfirmDelete(false) } }, 450)
  }
  function pressEnd() { if (longPress.current) { clearTimeout(longPress.current); longPress.current = null } }

  async function saveEdit(mid: string) {
    if (!user || !editText.trim()) return
    const now = new Date().toISOString()
    const { error } = await supabase.from('group_messages').update({ content: editText.trim(), updated_at: now }).eq('id', mid).eq('user_id', user.id)
    if (!error) setMessages((prev) => prev.map((m) => (m.id === mid ? { ...m, content: editText.trim(), updated_at: now } : m)))
    setEditingId(null)
  }

  async function deleteMessage(mid: string) {
    if (!user) return
    await supabase.from('group_messages').delete().eq('id', mid)
    setMessages((prev) => prev.filter((m) => m.id !== mid))
    setSheet(null)
    setConfirmDelete(false)
  }

  async function copyMessage(m: Message) {
    try { await navigator.clipboard.writeText(m.content); showToast('Copied') } catch {}
    setSheet(null)
  }

  async function submitReport() {
    if (!user || !reporting || !reportReason) return
    setReportState('sending')
    await supabase.from('group_reports').insert({
      group_id: id, reporter_user_id: user.id, reported_user_id: reporting.user_id, message_id: reporting.id,
      message_content: reporting.content, reason: reportReason, reason_note: reportNote.trim() || null, status: 'pending',
    })
    setReportState('done')
    setTimeout(() => { setReporting(null); setReportReason(null); setReportNote(''); setReportState('idle') }, 1800)
  }

  async function blockUser(targetId: string) {
    if (!user) return
    await supabase.from('blocked_users').insert({ user_id: user.id, blocked_id: targetId })
    const next = new Set(blocked); next.add(targetId)
    setBlocked(next)
    blockedRef.current = next
    setMessages((prev) => prev.filter((m) => m.user_id !== targetId))
    setBlockTarget(null)
    setSheet(null)
    showToast('Blocked. You won’t see their messages.')
  }

  const safetyMatch = useMemo(() => findSafetyMatch(text), [text])
  const todaysQuestion = messages.filter((m) => m.is_system && m.month === month && m.day === day).pop()
  const nameOf = (uid: string | null) => (uid ? profiles[uid]?.display_name ?? 'Member' : 'Uncovery')
  const firstName = (uid: string | null) => nameOf(uid).split(' ')[0]

  if (loading) {
    return (
      <div className="flex h-[100dvh] flex-col bg-ground">
        <div className="flex items-center gap-2.5 border-b border-line bg-nav px-3 pb-2.5 safe-top animate-pulse"><div className="h-10 w-10 rounded-xl bg-card" /><div className="flex-1 space-y-1.5"><div className="h-4 w-32 rounded bg-card" /><div className="h-3 w-40 rounded bg-card" /></div></div>
        <div className="flex-1 space-y-3 p-4 animate-pulse"><div className="h-16 rounded-[14px] bg-card" />{[0, 1, 2].map((i) => <div key={i} className={`h-14 w-2/3 rounded-2xl bg-card ${i % 2 ? 'ml-auto' : ''}`} />)}</div>
      </div>
    )
  }

  return (
    <div className="relative flex h-[100dvh] flex-col bg-ground text-ink">
      {/* Sticky header */}
      <div className="flex items-center gap-2.5 border-b border-line bg-nav px-3 pb-2.5 pt-[max(54px,env(safe-area-inset-top))]">
        <Link href="/groups" aria-label="Back to groups" className="flex h-10 w-10 items-center justify-center rounded-xl text-ink"><ChevronLeftIcon /></Link>
        <Link href={`/groups/${id}/members`} className="flex min-w-0 flex-1 flex-col gap-0.5">
          <span className="truncate text-[15px] font-semibold">{group?.name}</span>
          <span className="text-xs font-medium text-link">{readToday} of {members.length} read today · {members.length} {members.length === 1 ? 'member' : 'members'}</span>
        </Link>
        <Link href={`/groups/${id}/members`} aria-label="Members" className="flex h-10 items-center">
          {members.slice(0, 3).map((uid, i) => (
            <span key={uid} className={`rounded-full border-2 border-nav ${i > 0 ? '-ml-2' : ''}`}>
              <Avatar avatarUrl={profiles[uid]?.avatar_url} displayName={profiles[uid]?.display_name} size="xs" />
            </span>
          ))}
        </Link>
      </div>

      {/* Messages */}
      <div ref={listRef} onScroll={onListScroll} className="flex-1 overflow-y-auto px-4 pb-3 pt-3">
        <div className="mx-auto flex max-w-reading flex-col gap-3">
          {/* Daily question, pinned */}
          <div className="sticky top-0 z-10 flex flex-col gap-1 rounded-[14px] bg-navy px-3.5 py-3 text-white shadow-md">
            <span className="text-[10px] font-semibold uppercase tracking-[.12em] text-white/65">Today&apos;s question{devotionTitle ? ` · ${devotionTitle}` : ''}</span>
            <p className="font-display text-[14.5px] leading-[1.4]">{todaysQuestion?.content ?? question}</p>
          </div>

          {loadingMore && <p className="text-center text-xs text-muted">Loading earlier messages…</p>}
          {!hasMore && messages.length > 0 && <p className="text-center text-[11px] text-muted">This is the beginning of the group.</p>}

          {messages.length === 0 && (
            <div className="flex flex-col items-center gap-1.5 py-10 text-center">
              <p className="text-sm font-medium">Be the first to share</p>
              <p className="max-w-[240px] text-xs leading-relaxed text-muted">What did today&apos;s devotion stir in you? Your reflection might be exactly what someone else needs to hear.</p>
            </div>
          )}

          {messages.map((m) => {
            if (m.is_system) {
              if (m.month === month && m.day === day) return null // already pinned at the top
              return (
                <div key={m.id} className="mx-auto max-w-[90%] rounded-xl border border-line bg-card px-3 py-2 text-center">
                  <span className="text-[10px] font-semibold uppercase tracking-[.12em] text-muted">Question · {new Date(m.created_at).toLocaleDateString('en-US', { month: 'short', day: 'numeric' })}</span>
                  <p className="font-display text-[13.5px] leading-[1.4] text-ink">{m.content}</p>
                </div>
              )
            }
            const own = m.user_id === user?.id
            const r = reactions[m.id] ?? {}
            const hasReactions = Object.keys(r).length > 0
            const lines = m.content.split('\n')
            const quoted = lines[0].startsWith('> ') ? lines[0].slice(2) : null
            const body = quoted ? lines.slice(1).join('\n').trim() : m.content
            return (
              <div key={m.id} className={`flex items-end gap-2 ${own ? 'flex-row-reverse' : ''}`}>
                {!own && <span className="mb-5 shrink-0"><Avatar avatarUrl={profiles[m.user_id ?? '']?.avatar_url} displayName={nameOf(m.user_id)} size="xs" /></span>}
                <div className={`flex max-w-[78%] flex-col gap-[3px] ${own ? 'items-end' : 'items-start'}`}>
                  <span className="px-1 text-[11px] text-muted">{own ? 'You' : firstName(m.user_id)} · {formatTime(m.created_at)}{m.updated_at ? ' · edited' : ''}</span>
                  {editingId === m.id ? (
                    <div className="w-full space-y-2">
                      <textarea value={editText} onChange={(e) => setEditText(e.target.value)} autoFocus rows={3} className="w-full resize-none rounded-xl border border-line-strong bg-card px-3 py-2 text-sm text-ink focus:outline-none focus:ring-2 focus:ring-accent/30" />
                      <div className="flex justify-end gap-2">
                        <button onClick={() => setEditingId(null)} className="h-9 rounded-lg border border-line-strong px-3 text-xs font-semibold">Cancel</button>
                        <button onClick={() => saveEdit(m.id)} className="h-9 rounded-lg bg-steel px-3 text-xs font-semibold text-white">Save</button>
                      </div>
                    </div>
                  ) : (
                    <div
                      className={`select-none whitespace-pre-wrap px-[13px] py-2.5 text-[14.5px] leading-[1.45] ${own ? 'rounded-[16px_16px_4px_16px] bg-steel text-white' : 'rounded-[16px_16px_16px_4px] border border-line bg-card text-ink'} ${sheet?.id === m.id ? 'ring-2 ring-accent/40' : ''}`}
                      onTouchStart={() => pressStart(m)}
                      onTouchMove={() => { pressMoved.current = true; pressEnd() }}
                      onTouchEnd={pressEnd}
                      onMouseDown={() => pressStart(m)}
                      onMouseUp={pressEnd}
                      onMouseLeave={pressEnd}
                      onContextMenu={(e) => { e.preventDefault(); setSheet(m) }}
                    >
                      {quoted && <span className={`mb-1.5 block border-l-2 pl-2 text-xs ${own ? 'border-white/40 text-white/80' : 'border-line-strong text-muted'}`}>{quoted}</span>}
                      {body}
                    </div>
                  )}
                  {hasReactions && (
                    <div className="flex flex-wrap gap-1 px-1">
                      {Object.entries(r).map(([emoji, { count, userReacted }]) => (
                        <button key={emoji} onClick={() => toggleReaction(m.id, emoji)} className={`rounded-full border px-2 py-0.5 text-xs ${userReacted ? 'border-accent/50 bg-accent/10 font-semibold text-ink' : 'border-line-strong bg-card text-ink'}`}>{emoji} {count}</button>
                      ))}
                    </div>
                  )}
                </div>
              </div>
            )
          })}
        </div>
      </div>

      {/* Composer */}
      <div className="border-t border-line bg-nav px-3 pb-[max(28px,env(safe-area-inset-bottom))] pt-2.5">
        <div className="mx-auto flex max-w-reading flex-col gap-2">
          {safetyMatch && <SafetyCard match={safetyMatch} compact />}
          {replyTo && (
            <div className="flex items-center gap-2 rounded-xl border border-line bg-card px-3 py-2 text-xs">
              <span className="min-w-0 flex-1 truncate text-muted">Replying to <strong className="text-ink">{replyTo.is_system ? 'today’s question' : firstName(replyTo.user_id)}</strong>: {replyTo.content.replace(/\n+/g, ' ')}</span>
              <button onClick={() => setReplyTo(null)} className="text-muted">×</button>
            </div>
          )}
          {sendError && <p className="rounded-xl bg-sunrise/15 px-3 py-2 text-xs text-ink">{sendError}</p>}
          <div className="flex items-end gap-2">
            <label htmlFor="msg" className="sr-only">Message</label>
            <textarea
              id="msg"
              ref={textareaRef}
              rows={1}
              value={text}
              onChange={(e) => { setText(e.target.value); setSendError(null); autoGrow() }}
              onKeyDown={onComposerKey}
              placeholder="Share your thoughts…"
              className="min-h-[44px] flex-1 resize-none rounded-[14px] border border-line-strong bg-card px-3.5 py-3 text-[14.5px] leading-[1.4] text-ink placeholder:text-muted/70 focus:outline-none focus:ring-2 focus:ring-accent/30"
            />
            <button onClick={send} disabled={sending || !text.trim()} aria-label="Send" className="flex h-11 w-11 shrink-0 items-center justify-center rounded-[14px] bg-steel text-white disabled:opacity-50"><SendIcon /></button>
          </div>
        </div>
      </div>

      {/* Long-press sheet */}
      {sheet && (
        <div className="absolute inset-0 z-30 flex flex-col justify-end bg-[rgba(20,28,40,.35)] px-3 pb-6" onClick={() => { setSheet(null); setConfirmDelete(false) }}>
          <div className="mx-auto w-full max-w-reading" onClick={(e) => e.stopPropagation()}>
            <div className="overflow-hidden rounded-[18px] bg-card shadow-[0_16px_40px_rgba(0,0,0,.3)]">
              <div className="flex justify-around border-b border-line px-2.5 py-3 text-[22px]">
                {QUICK_EMOJIS.map((e) => <button key={e} onClick={() => toggleReaction(sheet.id, e)} className="rounded-lg px-1">{e}</button>)}
                <details className="relative self-center">
                  <summary className="cursor-pointer list-none text-sm text-muted">more</summary>
                  <div className="absolute bottom-8 right-0 grid w-56 grid-cols-6 gap-1 rounded-xl border border-line bg-card p-2 text-xl shadow-lg">
                    {EMOJIS.map((e) => <button key={e} onClick={() => toggleReaction(sheet.id, e)} className="rounded-lg py-1">{e}</button>)}
                  </div>
                </details>
              </div>
              {confirmDelete ? (
                <>
                  <p className="border-b border-line px-[18px] py-[15px] text-[15px] font-medium">Delete this message?</p>
                  <button onClick={() => deleteMessage(sheet.id)} className="w-full border-b border-line px-[18px] py-[15px] text-left text-[15px] font-medium text-[#B3382C]">Delete</button>
                  <button onClick={() => setConfirmDelete(false)} className="w-full px-[18px] py-[15px] text-left text-[15px] font-medium">Back</button>
                </>
              ) : (
                <>
                  <button onClick={() => { setReplyTo(sheet); setSheet(null); textareaRef.current?.focus() }} className="w-full border-b border-line px-[18px] py-[15px] text-left text-[15px] font-medium">Reply</button>
                  <button onClick={() => copyMessage(sheet)} className="w-full border-b border-line px-[18px] py-[15px] text-left text-[15px] font-medium">Copy</button>
                  {sheet.user_id === user?.id ? (
                    <>
                      <button onClick={() => { setEditingId(sheet.id); setEditText(sheet.content); setSheet(null) }} className="w-full border-b border-line px-[18px] py-[15px] text-left text-[15px] font-medium">Edit</button>
                      <button onClick={() => setConfirmDelete(true)} className="w-full px-[18px] py-[15px] text-left text-[15px] font-medium text-[#B3382C]">Delete</button>
                    </>
                  ) : (
                    <>
                      <button onClick={() => { setReporting(sheet); setSheet(null) }} className="w-full border-b border-line px-[18px] py-[15px] text-left text-[15px] font-medium text-[#B3382C]">Report message</button>
                      <button onClick={() => setBlockTarget(sheet.user_id)} className="w-full px-[18px] py-[15px] text-left text-[15px] font-medium text-[#B3382C]">Block {firstName(sheet.user_id)}</button>
                    </>
                  )}
                </>
              )}
            </div>
            <button onClick={() => { setSheet(null); setConfirmDelete(false) }} className="mt-2 h-[50px] w-full rounded-[18px] bg-card text-[15px] font-semibold shadow-[0_16px_40px_rgba(0,0,0,.3)]">Cancel</button>
          </div>
        </div>
      )}

      {/* Block confirm */}
      {blockTarget && (
        <div className="absolute inset-0 z-40 flex items-center justify-center bg-black/40 px-4" onClick={() => setBlockTarget(null)}>
          <div className="w-full max-w-sm space-y-4 rounded-2xl border border-line bg-card p-6" onClick={(e) => e.stopPropagation()}>
            <div>
              <h2 className="text-base font-semibold">Block {nameOf(blockTarget)}?</h2>
              <p className="mt-1 text-sm text-muted">You won&apos;t see their messages anywhere in the app. They are not told. You can unblock them in Settings → Blocked people.</p>
            </div>
            <div className="flex items-center gap-3">
              <button onClick={() => blockUser(blockTarget)} className="rounded-lg bg-[#B3382C] px-4 py-2 text-sm font-medium text-white">Block</button>
              <button onClick={() => setBlockTarget(null)} className="text-sm text-muted">Cancel</button>
            </div>
          </div>
        </div>
      )}

      {/* Report modal */}
      {reporting && (
        <div className="absolute inset-0 z-40 flex items-center justify-center bg-black/50 px-4" onClick={() => { setReporting(null); setReportReason(null); setReportNote('') }}>
          <div className="w-full max-w-sm space-y-4 rounded-2xl border border-line bg-card p-6" onClick={(e) => e.stopPropagation()}>
            {reportState === 'done' ? (
              <div className="py-2 text-center"><p className="text-sm font-semibold">Report submitted</p><p className="mt-1 text-xs text-muted">Thank you. We review every report within 24 hours.</p></div>
            ) : (
              <>
                <div>
                  <h2 className="text-base font-semibold">Report this message?</h2>
                  <p className="mt-2 line-clamp-2 rounded-lg bg-ground px-3 py-2 text-sm italic text-muted">&ldquo;{reporting.content}&rdquo;</p>
                </div>
                <div className="space-y-1.5">
                  {REPORT_REASONS.map((r) => (
                    <button key={r} onClick={() => setReportReason(r)} className={`w-full rounded-lg border px-3 py-2.5 text-left text-sm ${reportReason === r ? 'border-accent bg-accent/10 font-medium' : 'border-line-strong'}`}>{r}</button>
                  ))}
                </div>
                <textarea value={reportNote} onChange={(e) => setReportNote(e.target.value)} placeholder="Anything else we should know (optional)" rows={2} className="w-full resize-none rounded-lg border border-line-strong bg-ground px-3 py-2 text-sm text-ink focus:outline-none" />
                <div className="flex items-center gap-3">
                  <button onClick={submitReport} disabled={!reportReason || reportState === 'sending'} className="rounded-lg bg-sunrise px-4 py-2 text-sm font-medium text-white disabled:opacity-50">{reportState === 'sending' ? 'Submitting…' : 'Submit report'}</button>
                  <button onClick={() => { setReporting(null); setReportReason(null); setReportNote('') }} className="text-sm text-muted">Cancel</button>
                </div>
              </>
            )}
          </div>
        </div>
      )}

      {toast && <div className="absolute bottom-28 left-1/2 z-50 -translate-x-1/2 rounded-full bg-[#2B2A28] px-4 py-2 text-xs font-semibold text-white shadow-lg">{toast}</div>}
    </div>
  )
}
