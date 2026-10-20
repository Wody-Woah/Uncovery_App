import { addDays, daysBetween } from './dates'

export type StreakResult = {
  current: number
  longest: number
  /** First date of the current run (read or grace), or null when there is no streak. */
  start: string | null
  /** Grace days that currently sit inside the active run. */
  graceInRun: string[]
}

/**
 * Reading streak with grace days.
 * `reads` are YYYY-MM-DD strings (ET book days). `graceDays` are days that were covered by a
 * banked freeze. A day counts toward the run if it was read OR covered by grace.
 * Today being unread does not break the streak until the day is over.
 */
export function computeStreak(
  reads: string[],
  graceDays: string[],
  todayStr: string,
): StreakResult {
  const covered = new Set<string>([...reads, ...graceDays])
  const readSet = new Set(reads)
  const sorted = Array.from(covered).sort()

  if (sorted.length === 0) return { current: 0, longest: 0, start: null, graceInRun: [] }

  // Longest run over the whole history
  let longest = 0
  let run = 0
  let prev: string | null = null
  for (const d of sorted) {
    if (prev && daysBetween(prev, d) === 1) run++
    else run = 1
    if (run > longest) longest = run
    prev = d
  }

  // Current run: must reach today or yesterday
  const yesterday = addDays(todayStr, -1)
  let cursor: string | null = null
  if (covered.has(todayStr)) cursor = todayStr
  else if (covered.has(yesterday)) cursor = yesterday
  if (!cursor) return { current: 0, longest, start: null, graceInRun: [] }

  let current = 0
  let start = cursor
  const graceInRun: string[] = []
  while (covered.has(cursor)) {
    current++
    start = cursor
    if (!readSet.has(cursor)) graceInRun.push(cursor)
    cursor = addDays(cursor, -1)
  }
  // Only READ days count toward the number; grace days keep the chain intact but are not reads.
  // (Shown as "G" on the Journey week, counted in the run so the number does not drop.)
  return { current, longest, start, graceInRun }
}

/**
 * Given the current state, decide whether a banked grace day should be spent on yesterday.
 * Returns the day to cover, or null. Called on the home screen load.
 */
export function graceDayToSpend(
  reads: string[],
  graceDays: string[],
  banked: number,
  todayStr: string,
): string | null {
  if (banked <= 0) return null
  const covered = new Set<string>([...reads, ...graceDays])
  const yesterday = addDays(todayStr, -1)
  const dayBefore = addDays(todayStr, -2)
  // Yesterday was missed, and the day before was part of a run → spend one to keep it alive.
  if (!covered.has(yesterday) && covered.has(dayBefore)) return yesterday
  return null
}

/** One grace day is earned per 7 consecutive READ days, banked up to 2. */
export const GRACE_EARN_EVERY = 7
export const GRACE_MAX_BANKED = 2

/** Number of complete Mon–Sun weeks in which every day was read. */
export function perfectWeeks(reads: string[]): number {
  const set = new Set(reads)
  const weeks = new Set<string>()
  for (const r of reads) {
    const d = new Date(r + 'T00:00:00')
    const dow = (d.getDay() + 6) % 7 // Monday = 0
    const monday = addDays(r, -dow)
    weeks.add(monday)
  }
  let count = 0
  weeks.forEach((monday) => {
    let full = true
    for (let i = 0; i < 7; i++) {
      if (!set.has(addDays(monday, i))) { full = false; break }
    }
    if (full) count++
  })
  return count
}

/** Monday..Sunday of the week containing `todayStr`. */
export function currentWeekDays(todayStr: string): string[] {
  const d = new Date(todayStr + 'T00:00:00')
  const dow = (d.getDay() + 6) % 7
  const monday = addDays(todayStr, -dow)
  return Array.from({ length: 7 }, (_, i) => addDays(monday, i))
}

export const STREAK_MILESTONES = [
  {
    days: 1,
    title: 'Awakened',
    message: 'Something has begun.',
    scripture: '"Wake up, sleeper, rise from the dead, and Christ will shine on you."',
    reference: 'Ephesians 5:14',
    congratulations: "I'm proud of you for showing up—this is where everything starts.",
  },
  {
    days: 7,
    title: 'Turning Toward the Light',
    message: "You're not who you were.",
    scripture: '"The path of the righteous is like the morning sun, shining ever brighter till the full light of day."',
    reference: 'Proverbs 4:18',
    congratulations: "You stayed with it this week—and that's no small thing.",
  },
  {
    days: 14,
    title: 'Returning',
    message: 'Every morning, you come back. That\'s how transformation happens.',
    scripture: '"His mercies are new every morning; great is your faithfulness."',
    reference: 'Lamentations 3:23',
    congratulations: "Two weeks in—this is more than a streak. It's a practice.",
  },
  {
    days: 30,
    title: 'Planted',
    message: 'Stay where growth can happen.',
    scripture: '"Blessed is the one… whose roots go down deep into the water."',
    reference: 'Jeremiah 17:7–8',
    congratulations: "A month in—you're not just trying anymore, you're becoming.",
  },
  {
    days: 60,
    title: 'Being Formed',
    message: 'God is doing more than you can see.',
    scripture: '"We are the clay, you are the potter; we are all the work of your hand."',
    reference: 'Isaiah 64:8',
    congratulations: "You've stayed through the process—even when it's not easy to see.",
  },
  {
    days: 90,
    title: 'Renewed Mind',
    message: 'Truth is taking root.',
    scripture: '"Be transformed by the renewing of your mind."',
    reference: 'Romans 12:2',
    congratulations: "You're thinking differently now—and that changes everything.",
  },
  {
    days: 180,
    title: 'Established',
    message: 'You are not easily shaken anymore.',
    scripture: '"Continue to live your lives in him, rooted and built up in him, strengthened in the faith."',
    reference: 'Colossians 2:6–7',
    congratulations: "Six months in—you're stronger than you realize.",
  },
  {
    days: 365,
    title: 'Transformed',
    message: 'Christ in you is being revealed.',
    scripture: '"If anyone is in Christ, the new creation has come."',
    reference: '2 Corinthians 5:17',
    congratulations: "A year later—this is real transformation, and you're living it.",
  },
] as const

export type StreakMilestone = typeof STREAK_MILESTONES[number]
