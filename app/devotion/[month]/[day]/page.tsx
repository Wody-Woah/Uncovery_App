'use client'

import { useParams } from 'next/navigation'
import DevotionReader from '@/components/DevotionReader'
import { getTodayET } from '@/lib/getTodayET'

export default function DevotionPage() {
  const params = useParams()
  const month = Number(params.month)
  const day = Number(params.day)
  const today = getTodayET()
  const isToday = month === today.month && day === today.day

  if (Number.isNaN(month) || Number.isNaN(day)) {
    return <div className="safe-top px-6 text-sm text-muted">That day does not exist.</div>
  }
  return <DevotionReader month={month} day={day} isToday={isToday} />
}
