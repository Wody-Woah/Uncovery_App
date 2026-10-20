/** True when running inside the Capacitor shell (the App Store build). */
export function isNative(): boolean {
  if (typeof window === 'undefined') return false
  const w = window as unknown as { Capacitor?: { isNativePlatform?: () => boolean } }
  return !!w.Capacitor && (typeof w.Capacitor.isNativePlatform !== 'function' || w.Capacitor.isNativePlatform())
}

/** Vibrate when the device allows it. No-op elsewhere. */
export function vibrate(pattern: number | number[]) {
  try {
    if (typeof navigator !== 'undefined' && 'vibrate' in navigator) navigator.vibrate(pattern)
  } catch {}
}
