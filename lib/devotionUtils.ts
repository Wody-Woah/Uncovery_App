import { supabase } from './supabaseClient'
import { pad2 } from './dates'

export function themeImageUrl(month: number): string {
  return supabase.storage.from('themes').getPublicUrl(`month-${pad2(month)}.jpg`).data.publicUrl
}

/** Reading time in minutes at ~200 words per minute, never below 1. */
export function readMinutes(text: string): number {
  const words = text.trim().split(/\s+/).filter(Boolean).length
  return Math.max(1, Math.round(words / 200))
}

export const GENERIC_QUESTION = 'What in today’s reading do you want to carry with you, and where will you need it?'

/** Split a devotion body into paragraphs on blank lines (single newlines are soft breaks). */
export function splitParagraphs(body: string): string[] {
  return body
    .split(/\n\s*\n/)
    .map((p) => p.replace(/\n/g, ' ').trim())
    .filter(Boolean)
}
