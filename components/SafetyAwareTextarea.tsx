'use client'

import { useMemo } from 'react'
import { findSafetyMatch } from '@/lib/safetyPhrases'
import SafetyCard from '@/components/SafetyCard'

type Props = {
  value: string
  onChange: (value: string) => void
  placeholder?: string
  rows?: number
  autoFocus?: boolean
  id?: string
  className?: string
  /** Where the safety card renders relative to the textarea. */
  cardPosition?: 'below' | 'above'
}

/**
 * A journal-style textarea that watches for self-harm / harm-to-others language and shows
 * the safety card inline the moment a phrase matches. The entry can still be saved.
 */
export default function SafetyAwareTextarea({ value, onChange, placeholder, rows = 3, autoFocus, id, className, cardPosition = 'below' }: Props) {
  const match = useMemo(() => findSafetyMatch(value), [value])

  const textarea = (
    <textarea
      id={id}
      value={value}
      onChange={(e) => onChange(e.target.value)}
      placeholder={placeholder}
      rows={rows}
      autoFocus={autoFocus}
      className={
        className ??
        'w-full resize-none rounded-xl border border-line-strong bg-ground px-3 py-3 text-[15px] leading-[1.5] text-ink placeholder:text-muted/70 focus:outline-none focus:ring-2 focus:ring-accent/30'
      }
    />
  )

  return (
    <div className="flex flex-col gap-3">
      {cardPosition === 'above' && match && <SafetyCard match={match} compact />}
      {textarea}
      {cardPosition === 'below' && match && <SafetyCard match={match} compact />}
    </div>
  )
}
