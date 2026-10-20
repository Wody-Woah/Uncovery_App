import { supabase } from './supabaseClient'
import { GRACE_EARN_EVERY, GRACE_MAX_BANKED, graceDayToSpend } from './streaks'
import { addDays } from './dates'

export type GraceState = {
  streak_freezes: number | null
  grace_days_used: string[] | null
  grace_awarded_on: string | null
}

/**
 * Grace days ("streak freezes").
 * - Earn 1 for every 7 consecutive READ days (awarded on the day the 7th read lands), banked up to 2.
 * - When yesterday was missed and a day is banked, spend it on yesterday so the streak survives.
 * The bank (profiles.streak_freezes), the covered days (profiles.grace_days_used) and the last
 * award day (profiles.grace_awarded_on) live on the profile so every device agrees.
 * Idempotent: safe to call on every home-screen load.
 */
export async function applyGraceIfNeeded(
  userId: string,
  reads: string[],
  state: GraceState,
  todayStr: string,
): Promise<{ banked: number; graceDays: string[]; spentOn: string | null }> {
  let bank = state.streak_freezes ?? 0
  const graceDays = [...(state.grace_days_used ?? [])]
  let awardedOn = state.grace_awarded_on
  let spentOn: string | null = null

  // Spend on yesterday if it was missed and the run would otherwise break.
  const toSpend = graceDayToSpend(reads, graceDays, bank, todayStr)
  if (toSpend) {
    bank -= 1
    graceDays.push(toSpend)
    spentOn = toSpend
  }

  // Earn: consecutive READ days ending today, in blocks of 7, once per day.
  const readSet = new Set(reads)
  if (readSet.has(todayStr) && awardedOn !== todayStr && bank < GRACE_MAX_BANKED) {
    let runReads = 0
    let cursor = todayStr
    while (readSet.has(cursor)) { runReads++; cursor = addDays(cursor, -1) }
    if (runReads > 0 && runReads % GRACE_EARN_EVERY === 0) {
      bank += 1
      awardedOn = todayStr
    }
  }

  const changed = bank !== (state.streak_freezes ?? 0) || spentOn || awardedOn !== state.grace_awarded_on
  if (changed) {
    await supabase
      .from('profiles')
      .update({ streak_freezes: bank, grace_days_used: graceDays, grace_awarded_on: awardedOn, updated_at: new Date().toISOString() })
      .eq('id', userId)
  }

  return { banked: bank, graceDays, spentOn }
}
