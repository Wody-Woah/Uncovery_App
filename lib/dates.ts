/**
 * Two clocks, on purpose:
 * - The BOOK runs on Eastern Time: which devotion is "today" and reading streaks. Use getTodayET().
 * - The USER runs on their local day: clean time, journal dates, check-ins. Use the helpers here.
 */

export function pad2(n: number) {
  return String(n).padStart(2, '0')
}

/** YYYY-MM-DD in the user's local time zone. */
export function getLocalDateString(d: Date = new Date()): string {
  return `${d.getFullYear()}-${pad2(d.getMonth() + 1)}-${pad2(d.getDate())}`
}

/** Parse a YYYY-MM-DD string as local midnight. */
export function parseLocalDate(s: string): Date {
  const [y, m, d] = s.split('-').map(Number)
  return new Date(y, m - 1, d)
}

/** Whole days between two YYYY-MM-DD strings (b - a), DST-safe. */
export function daysBetween(a: string, b: string): number {
  const da = parseLocalDate(a)
  const db = parseLocalDate(b)
  const utcA = Date.UTC(da.getFullYear(), da.getMonth(), da.getDate())
  const utcB = Date.UTC(db.getFullYear(), db.getMonth(), db.getDate())
  return Math.round((utcB - utcA) / 86_400_000)
}

export function addDays(s: string, n: number): string {
  const d = parseLocalDate(s)
  d.setDate(d.getDate() + n)
  return getLocalDateString(d)
}

/** Days clean counted on the user's local calendar. */
export function computeDaysClean(cleanDate: string, today: string = getLocalDateString()): number {
  return Math.max(0, daysBetween(cleanDate, today))
}

export function computeCleanBreakdown(cleanDate: string, today: string = getLocalDateString()) {
  const clean = parseLocalDate(cleanDate)
  const now = parseLocalDate(today)
  let years = now.getFullYear() - clean.getFullYear()
  let months = now.getMonth() - clean.getMonth()
  let days = now.getDate() - clean.getDate()
  if (days < 0) {
    months--
    days += new Date(now.getFullYear(), now.getMonth(), 0).getDate()
  }
  if (months < 0) { years--; months += 12 }
  const weeks = Math.floor(days / 7)
  return { years, months, weeks, days: days - weeks * 7, rawDays: days }
}

/** 1-based day of the year on the book's 365-day calendar (Feb 29 counts as day 60). */
export function dayOfYear(month: number, day: number): number {
  if (month === 2 && day === 29) return 60
  const start = Date.UTC(2025, 0, 1)
  const d = Date.UTC(2025, month - 1, day)
  return Math.round((d - start) / 86_400_000) + 1
}

export function formatLongDate(d: Date = new Date()): string {
  return d.toLocaleDateString('en-US', { weekday: 'long', month: 'long', day: 'numeric' })
}

export function greetingFor(hour: number): string {
  if (hour < 12) return 'Good morning'
  if (hour < 17) return 'Good afternoon'
  return 'Good evening'
}

/** After 7 PM local the home screen leads with the evening check-in. */
export function isEvening(hour: number): boolean {
  return hour >= 19 || hour < 5
}
