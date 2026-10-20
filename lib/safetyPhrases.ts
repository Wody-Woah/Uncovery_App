/**
 * Client-side safety matcher. When a check-in note, journal entry or group message contains
 * language about hurting oneself or someone else, the app shows the safety card inline.
 * Nothing is sent anywhere unless the person taps a button on the card.
 *
 * Keep phrases lowercase. Matching is whole-phrase, case-insensitive, with simple
 * punctuation and whitespace normalisation. Edit this list, not the matcher.
 */

export const SELF_HARM_PHRASES = [
  'kill myself',
  'killing myself',
  'end my life',
  'ending my life',
  'end it all',
  'take my own life',
  'take my life',
  'want to die',
  'wanna die',
  'wish i was dead',
  'wish i were dead',
  'better off dead',
  'better off without me',
  'be better off without me',
  'dont want to be here anymore',
  'do not want to be here anymore',
  'dont want to be alive',
  'do not want to be alive',
  'dont want to live',
  'do not want to live',
  'no reason to live',
  'nothing to live for',
  'cant go on',
  'cannot go on',
  'cant keep doing this',
  'cannot keep doing this',
  'cant do this anymore',
  'cannot do this anymore',
  'hurt myself',
  'hurting myself',
  'cut myself',
  'cutting myself',
  'overdose',
  'od tonight',
  'suicide',
  'suicidal',
  'not wake up',
  'never wake up',
  'go to sleep and not wake up',
  'disappear forever',
  'everyone would be better off',
  'world would be better without me',
  'planning to die',
  'ready to die',
  'goodbye forever',
  'said my goodbyes',
]

export const HARM_OTHERS_PHRASES = [
  'kill him',
  'kill her',
  'kill them',
  'kill someone',
  'kill my',
  'hurt him',
  'hurt her',
  'hurt them',
  'hurt someone',
  'hurt my',
  'make them pay',
  'make him pay',
  'make her pay',
  'going to shoot',
  'gonna shoot',
  'want to shoot',
  'stab him',
  'stab her',
  'stab them',
  'beat him to death',
  'beat her to death',
  'want them dead',
  'want him dead',
  'want her dead',
  'wish they were dead',
  'wish he was dead',
  'wish she was dead',
  'burn it down',
  'blow it up',
]

export type SafetyMatch = { kind: 'self' | 'others'; phrase: string }

function normalise(text: string): string {
  return ` ${text
    .toLowerCase()
    .replace(/[‘’']/g, '')     // drop apostrophes: don't → dont, can't → cant
    .replace(/[^a-z0-9\s]/g, ' ')         // punctuation → space
    .replace(/\s+/g, ' ')
    .trim()} `
}

/** Returns the first match, or null. Cheap enough to run on every keystroke. */
export function findSafetyMatch(text: string): SafetyMatch | null {
  if (!text || text.length < 4) return null
  const t = normalise(text)
  for (const phrase of SELF_HARM_PHRASES) {
    if (t.includes(` ${phrase} `)) return { kind: 'self', phrase }
  }
  for (const phrase of HARM_OTHERS_PHRASES) {
    if (t.includes(` ${phrase} `)) return { kind: 'others', phrase }
  }
  return null
}
