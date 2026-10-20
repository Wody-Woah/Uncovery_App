import { addDays, computeDaysClean, getLocalDateString, parseLocalDate } from './dates'

export type CleanMilestone = {
  /** Days clean at which the milestone fires (calendar-month milestones are resolved per user). */
  days: number
  label: string      // "7 months"
  short: string      // "7mo" for badge circles
  src: string | null // existing badge art where we have it
}

/** Fixed-day badges shown on the clean-time card. */
export const CLEAN_BADGES = [
  { days: 1,   label: '1',   src: '/badges/badge-01.png' },
  { days: 7,   label: '7',   src: '/badges/badge-07.png' },
  { days: 30,  label: '30',  src: '/badges/badge-30.png' },
  { days: 60,  label: '60',  src: '/badges/badge-60.png' },
  { days: 90,  label: '90',  src: '/badges/badge-90.png' },
  { days: 180, label: '180', src: '/badges/badge-180.png' },
  { days: 365, label: '1y',  src: '/badges/badge-365.png' },
]

export const CLEAN_MESSAGES: Record<number, string> = {
  1:   'Day 1 — you showed up. That takes more courage than most people know.',
  7:   'One week. Seven mornings you chose to keep going. That matters.',
  30:  'One month clean. Your commitment is becoming your testimony.',
  60:  'Two months of freedom. The life you are building is worth it.',
  90:  '90 days. You have proven to yourself that this is possible.',
  180: 'Six months clean. Half a year of freedom — this is real and it matters.',
  365: 'One full year of freedom. 365 days of choosing life. We are so proud of you.',
}

type MilestonePoint = { days: number; label: string; date: string }

/**
 * Every milestone for a given clean date, in order: 1, 7, 30, 60, 90 days, then calendar
 * months from 6 months up to 11, then yearly anniversaries.
 */
export function milestonePoints(cleanDate: string, horizonYears = 30): MilestonePoint[] {
  const pts: MilestonePoint[] = []
  const fixed = [
    { days: 1, label: '1 day' },
    { days: 7, label: '1 week' },
    { days: 30, label: '30 days' },
    { days: 60, label: '60 days' },
    { days: 90, label: '90 days' },
  ]
  for (const f of fixed) pts.push({ days: f.days, label: f.label, date: addDays(cleanDate, f.days) })

  const base = parseLocalDate(cleanDate)
  for (let m = 6; m <= 11; m++) {
    const d = new Date(base.getFullYear(), base.getMonth() + m, base.getDate())
    const ds = getLocalDateString(d)
    pts.push({ days: computeDaysClean(cleanDate, ds), label: `${m} months`, date: ds })
  }
  for (let y = 1; y <= horizonYears; y++) {
    const d = new Date(base.getFullYear() + y, base.getMonth(), base.getDate())
    const ds = getLocalDateString(d)
    pts.push({ days: computeDaysClean(cleanDate, ds), label: y === 1 ? '1 year' : `${y} years`, date: ds })
  }
  return pts
}

export function nextMilestone(cleanDate: string, today = getLocalDateString()) {
  const daysClean = computeDaysClean(cleanDate, today)
  const pts = milestonePoints(cleanDate)
  const next = pts.find((p) => p.days > daysClean)
  if (!next) return null
  return { ...next, daysAway: next.days - daysClean }
}

/** The milestone reached exactly today, if any. */
export function milestoneToday(cleanDate: string, today = getLocalDateString()) {
  const daysClean = computeDaysClean(cleanDate, today)
  if (daysClean <= 0) return null
  return milestonePoints(cleanDate).find((p) => p.days === daysClean) ?? null
}

export function formatCleanSince(cleanDate: string): string {
  return parseLocalDate(cleanDate).toLocaleDateString('en-US', { month: 'long', day: 'numeric' })
}
