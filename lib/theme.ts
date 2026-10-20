export type ThemeMode = 'clock' | 'light' | 'dark'
export type ResolvedTheme = 'light' | 'dark'

export const THEME_MODE_KEY = 'uncovery_theme_mode'
export const TEXT_SIZE_KEY = 'uncovery_text_size'

/** Light from 5:00 to 18:59 local time, dark otherwise. */
export function isDaylightHour(hour: number): boolean {
  return hour >= 5 && hour < 19
}

/**
 * Resolve the theme to paint.
 * - explicit light/dark wins
 * - clock mode: the phone's prefers-color-scheme overrides the clock when it asks for dark,
 *   otherwise the clock decides.
 */
export function resolveTheme(mode: ThemeMode, now: Date, prefersDark: boolean): ResolvedTheme {
  if (mode === 'light') return 'light'
  if (mode === 'dark') return 'dark'
  if (prefersDark) return 'dark'
  return isDaylightHour(now.getHours()) ? 'light' : 'dark'
}

export function readStoredMode(): ThemeMode {
  if (typeof window === 'undefined') return 'clock'
  try {
    const v = localStorage.getItem(THEME_MODE_KEY)
    if (v === 'light' || v === 'dark' || v === 'clock') return v
  } catch {}
  return 'clock'
}

/**
 * Runs before React hydrates so the first paint already has the right theme.
 * Mirrors resolveTheme() above; keep the two in sync.
 */
export const THEME_BOOT_SCRIPT = `(function(){try{var m=localStorage.getItem('${THEME_MODE_KEY}');var d=window.matchMedia('(prefers-color-scheme: dark)').matches;var h=new Date().getHours();var t=m==='light'?'light':m==='dark'?'dark':(d||h<5||h>=19)?'dark':'light';document.documentElement.setAttribute('data-theme',t);var s=localStorage.getItem('${TEXT_SIZE_KEY}');if(s==='0'||s==='1'||s==='2'){document.documentElement.setAttribute('data-text-size',s)}}catch(e){}})();`
