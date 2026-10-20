'use client'

import DevotionReader from '@/components/DevotionReader'
import { getTodayET } from '@/lib/getTodayET'

export default function TodayReadPage() {
  const { month, day } = getTodayET()
  return <DevotionReader month={month} day={day} isToday />
}
