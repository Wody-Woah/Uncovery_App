import { supabase } from './supabaseClient'

export type UserFlags = {
  has_seen_welcome: boolean
  has_seen_onboarding: boolean
  shown_streak_milestones: { start?: string | null; days?: number[] } | null
  shown_clean_milestones: number[] | null
  read_update_ids: string[] | null
  notif_prompt_seen: boolean
}

export async function getUserFlags(userId: string): Promise<UserFlags | null> {
  const { data } = await supabase.from('user_flags').select('*').eq('user_id', userId).maybeSingle()
  return (data as UserFlags | null) ?? null
}

export async function updateUserFlags(userId: string, patch: Partial<UserFlags>) {
  await supabase.from('user_flags').upsert({ user_id: userId, ...patch }, { onConflict: 'user_id' })
}

/** Streak milestones are scoped to the current run so they fire again after a rebuilt streak. */
export function shownStreakMilestones(flags: UserFlags | null, streakStart: string | null): number[] {
  const v = flags?.shown_streak_milestones
  if (v && v.start === streakStart && Array.isArray(v.days)) return v.days
  return []
}
