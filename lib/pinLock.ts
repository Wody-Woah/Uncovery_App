/**
 * PIN lock for the journal and check-ins in the web build.
 * The App Store build swaps this for Face ID through the Capacitor shell; the same
 * `isLockEnabled()` / `unlock()` surface is kept so the pages do not change.
 * The PIN is stored as a SHA-256 hash in localStorage; an unlock lasts for the browser session.
 */

const PIN_KEY = 'uncovery_pin_hash'
const UNLOCK_KEY = 'uncovery_unlocked'

async function sha256(text: string): Promise<string> {
  const buf = await crypto.subtle.digest('SHA-256', new TextEncoder().encode(text))
  return Array.from(new Uint8Array(buf)).map((b) => b.toString(16).padStart(2, '0')).join('')
}

export function isLockEnabled(): boolean {
  try { return !!localStorage.getItem(PIN_KEY) } catch { return false }
}

export async function setLockPin(pin: string) {
  try {
    localStorage.setItem(PIN_KEY, await sha256(pin))
    sessionStorage.setItem(UNLOCK_KEY, '1')
  } catch {}
}

export function clearLock() {
  try {
    localStorage.removeItem(PIN_KEY)
    sessionStorage.removeItem(UNLOCK_KEY)
  } catch {}
}

export function isUnlocked(): boolean {
  if (!isLockEnabled()) return true
  try { return sessionStorage.getItem(UNLOCK_KEY) === '1' } catch { return true }
}

export async function tryUnlock(pin: string): Promise<boolean> {
  try {
    const ok = (await sha256(pin)) === localStorage.getItem(PIN_KEY)
    if (ok) sessionStorage.setItem(UNLOCK_KEY, '1')
    return ok
  } catch {
    return false
  }
}
