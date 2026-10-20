'use client'

import { createContext, useCallback, useContext, useEffect, useMemo, useRef, useState, type ReactNode } from 'react'
import { supabase } from '@/lib/supabaseClient'
import type { User } from '@supabase/supabase-js'

export type Profile = {
  id: string
  display_name: string | null
  avatar_url: string | null
  bio: string | null
  clean_date: string | null
  intent: string | null
  theme_mode: string | null
  daily_spend: number | null
  streak_freezes: number | null
  grace_days_used: string[] | null
  grace_awarded_on: string | null
  reminder_hour: number | null
  evening_checkin_hour: number | null
  missed_day_nudge: boolean | null
}

type SessionContextValue = {
  /** undefined = still resolving, null = signed out */
  user: User | null | undefined
  profile: Profile | null
  isAdmin: boolean
  refreshProfile: () => Promise<void>
  /** Unread group messages, total and per group. */
  unreadTotal: number
  unreadByGroup: Record<string, number>
  refreshUnread: () => Promise<void>
}

const SessionContext = createContext<SessionContextValue>({
  user: undefined,
  profile: null,
  isAdmin: false,
  refreshProfile: async () => {},
  unreadTotal: 0,
  unreadByGroup: {},
  refreshUnread: async () => {},
})

const PROFILE_COLUMNS =
  'id, display_name, avatar_url, bio, clean_date, intent, theme_mode, daily_spend, streak_freezes, grace_days_used, grace_awarded_on, reminder_hour, evening_checkin_hour, missed_day_nudge'

export function SessionProvider({ children }: { children: ReactNode }) {
  const [user, setUser] = useState<User | null | undefined>(undefined)
  const [profile, setProfile] = useState<Profile | null>(null)
  const [isAdmin, setIsAdmin] = useState(false)
  const [unreadByGroup, setUnreadByGroup] = useState<Record<string, number>>({})
  const channelsRef = useRef<ReturnType<typeof supabase.channel>[]>([])
  const userIdRef = useRef<string | null>(null)

  const loadProfile = useCallback(async (userId: string) => {
    const [profileRes, adminRes] = await Promise.all([
      supabase.from('profiles').select(PROFILE_COLUMNS).eq('id', userId).maybeSingle(),
      supabase.from('admins').select('user_id').eq('user_id', userId).maybeSingle(),
    ])
    if (profileRes.data) setProfile(profileRes.data as Profile)
    setIsAdmin(!!adminRes.data)
  }, [])

  const loadUnread = useCallback(async (userId: string) => {
    const [receiptsRes, membershipsRes] = await Promise.all([
      supabase.from('group_read_receipts').select('group_id, last_read_at').eq('user_id', userId),
      supabase.from('group_members').select('group_id').eq('user_id', userId),
    ])
    const memberIds = new Set((membershipsRes.data ?? []).map((m: { group_id: string }) => m.group_id))
    const receipts = (receiptsRes.data ?? []).filter((r: { group_id: string }) => memberIds.has(r.group_id))
    const counts = await Promise.all(
      receipts.map(async (r: { group_id: string; last_read_at: string }) => {
        const { count } = await supabase
          .from('group_messages')
          .select('id', { count: 'exact', head: true })
          .eq('group_id', r.group_id)
          .neq('user_id', userId)
          .gt('created_at', r.last_read_at)
        return [r.group_id, count ?? 0] as const
      })
    )
    setUnreadByGroup(Object.fromEntries(counts))
  }, [])

  const setupChannels = useCallback(async (userId: string) => {
    channelsRef.current.forEach((ch) => supabase.removeChannel(ch))
    channelsRef.current = []
    const { data: memberships } = await supabase.from('group_members').select('group_id').eq('user_id', userId)
    channelsRef.current = (memberships ?? []).map(({ group_id }) =>
      supabase
        .channel(`session_unread_${group_id}`)
        .on('postgres_changes', { event: 'INSERT', schema: 'public', table: 'group_messages', filter: `group_id=eq.${group_id}` }, () => loadUnread(userId))
        .subscribe()
    )
  }, [loadUnread])

  useEffect(() => {
    function onSignedIn(u: User) {
      userIdRef.current = u.id
      setUser(u)
      loadProfile(u.id)
      loadUnread(u.id)
      setupChannels(u.id)
    }
    function onSignedOut() {
      userIdRef.current = null
      setUser(null)
      setProfile(null)
      setIsAdmin(false)
      setUnreadByGroup({})
      channelsRef.current.forEach((ch) => supabase.removeChannel(ch))
      channelsRef.current = []
    }
    supabase.auth.getUser().then(({ data: { user } }) => (user ? onSignedIn(user) : onSignedOut()))
    const { data: { subscription } } = supabase.auth.onAuthStateChange((_event, session) => {
      const u = session?.user ?? null
      if (u && u.id !== userIdRef.current) onSignedIn(u)
      if (!u) onSignedOut()
    })
    return () => {
      subscription.unsubscribe()
      channelsRef.current.forEach((ch) => supabase.removeChannel(ch))
    }
  }, [loadProfile, loadUnread, setupChannels])

  // A group was opened: clear its badge immediately, then reconcile with the server.
  useEffect(() => {
    function handleGroupRead(e: Event) {
      const { groupId } = (e as CustomEvent).detail ?? {}
      if (groupId) setUnreadByGroup((prev) => ({ ...prev, [groupId]: 0 }))
      if (userIdRef.current) loadUnread(userIdRef.current)
    }
    function handleProfileChanged() {
      if (userIdRef.current) loadProfile(userIdRef.current)
    }
    window.addEventListener('uncovery:group-read', handleGroupRead)
    window.addEventListener('uncovery:groups-changed', handleGroupRead)
    window.addEventListener('uncovery:profile-changed', handleProfileChanged)
    return () => {
      window.removeEventListener('uncovery:group-read', handleGroupRead)
      window.removeEventListener('uncovery:groups-changed', handleGroupRead)
      window.removeEventListener('uncovery:profile-changed', handleProfileChanged)
    }
  }, [loadUnread, loadProfile])

  const refreshProfile = useCallback(async () => {
    if (userIdRef.current) await loadProfile(userIdRef.current)
  }, [loadProfile])

  const refreshUnread = useCallback(async () => {
    if (userIdRef.current) await loadUnread(userIdRef.current)
  }, [loadUnread])

  const unreadTotal = useMemo(() => Object.values(unreadByGroup).reduce((a, b) => a + b, 0), [unreadByGroup])

  const value = useMemo(
    () => ({ user, profile, isAdmin, refreshProfile, unreadTotal, unreadByGroup, refreshUnread }),
    [user, profile, isAdmin, refreshProfile, unreadTotal, unreadByGroup, refreshUnread]
  )

  return <SessionContext.Provider value={value}>{children}</SessionContext.Provider>
}

export function useSession() {
  return useContext(SessionContext)
}
