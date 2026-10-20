/**
 * Which app chrome (header, tab bar, hero photo) each route gets.
 * Full-screen flows draw their own top bar and hide the tab bar.
 */

const AUTH_ROUTES = ['/login', '/signup', '/forgot-password', '/reset-password', '/welcome', '/auth/callback']

/** Routes that keep the dark hero photo background. */
export function isAuthRoute(pathname: string): boolean {
  return AUTH_ROUTES.some((r) => pathname === r || pathname.startsWith(r + '/'))
}

/** Full-screen flows: no header, no tab bar. */
export function isFullScreenRoute(pathname: string): boolean {
  if (pathname === '/today/read') return true
  if (pathname.startsWith('/devotion/')) return true
  if (pathname.startsWith('/groups/') && !pathname.endsWith('/members') && pathname !== '/groups/new' && pathname !== '/groups/join') return true
  if (pathname === '/support' || pathname.startsWith('/support/')) return true
  if (pathname === '/checkin' || pathname.startsWith('/checkin/')) return true
  if (pathname.startsWith('/milestone')) return true
  if (pathname === '/onboarding') return true
  if (pathname === '/welcome') return true
  if (pathname === '/auth/callback') return true
  return false
}

/** Routes that draw their own compact top bar but keep the tab bar (A-Reflect board). */
export function hidesHeaderOnly(pathname: string): boolean {
  return pathname.startsWith('/reflect/')
}

/** Routes whose content manages its own horizontal padding and width. */
export function isEdgeToEdgeRoute(pathname: string): boolean {
  return isFullScreenRoute(pathname) || hidesHeaderOnly(pathname)
}
