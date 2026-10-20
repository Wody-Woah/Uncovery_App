'use client'

import { useEffect, useRef, useState } from 'react'
import Link from 'next/link'
import { usePathname } from 'next/navigation'
import { supabase } from '@/lib/supabaseClient'
import { cn } from '@/lib/utils'
import Avatar from '@/components/Avatar'
import { LogoMark } from '@/components/icons'
import { useSession } from '@/components/SessionProvider'
import { useTheme } from '@/components/ThemeProvider'
import { isAuthRoute } from '@/lib/chrome'

export default function Header() {
  const pathname = usePathname() ?? ''
  const { user, profile, isAdmin, unreadTotal } = useSession()
  const { resolved } = useTheme()
  const [showSignOutModal, setShowSignOutModal] = useState(false)
  const [showUserMenu, setShowUserMenu] = useState(false)
  const userMenuRef = useRef<HTMLDivElement>(null)
  const onAuth = isAuthRoute(pathname)

  useEffect(() => {
    function handleKeyDown(e: KeyboardEvent) {
      if (e.key === 'Escape') { setShowSignOutModal(false); setShowUserMenu(false) }
    }
    if (showSignOutModal || showUserMenu) document.addEventListener('keydown', handleKeyDown)
    return () => document.removeEventListener('keydown', handleKeyDown)
  }, [showSignOutModal, showUserMenu])

  useEffect(() => {
    function handleClickOutside(e: MouseEvent) {
      if (userMenuRef.current && !userMenuRef.current.contains(e.target as Node)) setShowUserMenu(false)
    }
    if (showUserMenu) document.addEventListener('mousedown', handleClickOutside)
    return () => document.removeEventListener('mousedown', handleClickOutside)
  }, [showUserMenu])

  async function handleLogout() {
    setShowSignOutModal(false)
    await supabase.auth.signOut()
    window.location.href = '/login'
  }

  const navLink = (href: string, label: string) => (
    <Link
      href={href}
      className={cn(
        'text-sm transition-colors',
        pathname === href || pathname.startsWith(href + '/') ? 'text-accent font-semibold' : 'text-ink/80 hover:text-accent'
      )}
    >
      {label}
    </Link>
  )

  // Auth pages: a quiet white wordmark over the hero photo.
  if (onAuth) {
    return (
      <header className="safe-top md:pt-6 px-5 pb-2 flex items-center justify-center">
        <Link href="/" className="flex items-center gap-2 text-white text-shadow-hero">
          <LogoMark size={22} className="text-white" />
          <span className="font-display font-semibold text-[17px]">Uncovery</span>
        </Link>
      </header>
    )
  }

  const markColor = resolved === 'dark' ? 'text-gold' : 'text-steel'

  return (
    <>
      {showSignOutModal && (
        <div className="fixed inset-0 z-[60] flex items-center justify-center bg-black/40 px-4" onClick={() => setShowSignOutModal(false)}>
          <div className="w-full max-w-sm rounded-2xl border border-line bg-card p-6 shadow-lg space-y-4" onClick={(e) => e.stopPropagation()}>
            <div>
              <h2 className="text-base font-semibold text-ink">Sign out?</h2>
              <p className="text-sm text-muted mt-1">Are you sure you want to sign out?</p>
            </div>
            <div className="flex items-center gap-3 pt-1">
              <button onClick={handleLogout} className="rounded-lg bg-steel px-4 py-2 text-white text-sm font-medium hover:bg-steel/90 transition-colors">Sign out</button>
              <button onClick={() => setShowSignOutModal(false)} className="text-sm text-muted hover:text-ink transition-colors">Cancel</button>
            </div>
          </div>
        </div>
      )}

      <header className="bg-ground">
        <div className="mx-auto max-w-reading safe-top md:pt-5 px-5 pb-2.5 flex items-center justify-between">
          <Link href={user ? '/today' : '/'} className="flex items-center gap-2">
            <LogoMark size={22} className={markColor} />
            <span className="font-display font-semibold text-[17px] text-ink">Uncovery</span>
          </Link>

          {/* Mobile: avatar only, to settings */}
          {user && (
            <Link href="/settings" aria-label="Profile and settings" className="md:hidden">
              <Avatar avatarUrl={profile?.avatar_url} displayName={profile?.display_name} size="sm" />
            </Link>
          )}

          {/* Desktop nav */}
          <nav className="hidden md:flex items-center gap-6">
            {user && navLink('/today', 'Today')}
            {user && navLink('/journey', 'Journey')}
            {user && (
              <Link
                href="/groups"
                className={cn('relative text-sm transition-colors', pathname.startsWith('/groups') ? 'text-accent font-semibold' : 'text-ink/80 hover:text-accent')}
              >
                Groups
                {unreadTotal > 0 && (
                  <span className="absolute -top-2 -right-3.5 flex h-4 min-w-4 px-0.5 items-center justify-center rounded-full bg-sunrise text-[9px] font-bold text-white leading-none">
                    {unreadTotal > 99 ? '99+' : unreadTotal}
                  </span>
                )}
              </Link>
            )}
            {user && navLink('/journal', 'Journal')}
            {user && navLink('/search', 'Search')}
            {isAdmin && navLink('/admin', 'Admin')}

            {user ? (
              <div className="relative" ref={userMenuRef}>
                <button onClick={() => setShowUserMenu((v) => !v)} className="rounded-full focus:outline-none focus:ring-2 focus:ring-accent/40">
                  <Avatar avatarUrl={profile?.avatar_url} displayName={profile?.display_name} size="sm" />
                </button>
                {showUserMenu && (
                  <div className="absolute right-0 top-full mt-2 w-52 rounded-xl border border-line bg-card shadow-lg py-1 z-20">
                    {[
                      ['/settings', 'Settings'],
                      ['/profile', 'Edit profile'],
                      ['/browse', 'Calendar'],
                      ['/bookmarks', 'Bookmarks'],
                      ['/support', 'I need support'],
                      ['/book', 'The book'],
                    ].map(([href, label]) => (
                      <Link key={href} href={href} onClick={() => setShowUserMenu(false)} className="flex w-full items-center px-4 py-2.5 text-sm text-ink hover:bg-ground transition-colors">
                        {label}
                      </Link>
                    ))}
                    <div className="border-t border-line my-1" />
                    <button onClick={() => { setShowUserMenu(false); setShowSignOutModal(true) }} className="flex w-full items-center px-4 py-2.5 text-sm text-ink hover:bg-ground transition-colors">
                      Sign out
                    </button>
                  </div>
                )}
              </div>
            ) : (
              <Link href="/login" className="text-sm text-link hover:opacity-80 transition-opacity">Sign in</Link>
            )}
          </nav>
        </div>
      </header>
    </>
  )
}
