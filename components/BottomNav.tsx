'use client'

import Link from 'next/link'
import { usePathname } from 'next/navigation'
import { useSession } from '@/components/SessionProvider'
import { useTheme } from '@/components/ThemeProvider'
import { DotsIcon, GroupsIcon, JournalIcon, JourneyIcon, MoonIcon, SunIcon } from '@/components/icons'

export default function BottomNav() {
  const pathname = usePathname() ?? ''
  const { user, unreadTotal } = useSession()
  const { resolved } = useTheme()

  if (!user) return null

  const tabs = [
    { href: '/today', label: 'Today', icon: resolved === 'dark' ? <MoonIcon /> : <SunIcon />, match: ['/today', '/reflect', '/dashboard'] },
    { href: '/journey', label: 'Journey', icon: <JourneyIcon />, match: ['/journey', '/browse'] },
    { href: '/groups', label: 'Groups', icon: <GroupsIcon />, match: ['/groups'] },
    { href: '/journal', label: 'Journal', icon: <JournalIcon />, match: ['/journal', '/bookmarks'] },
    { href: '/settings', label: 'More', icon: <DotsIcon />, match: ['/settings', '/profile', '/book', '/updates', '/privacy', '/terms', '/delete-account', '/admin'] },
  ]

  function isActive(match: string[]) {
    return match.some((m) => pathname === m || pathname.startsWith(m + '/'))
  }

  return (
    <nav
      aria-label="Main"
      className="md:hidden fixed bottom-0 inset-x-0 z-40 grid grid-cols-5 border-t border-line bg-nav px-1.5 pt-2 safe-bottom"
    >
      {tabs.map(({ href, label, icon, match }) => {
        const active = isActive(match)
        return (
          <Link
            key={href}
            href={href}
            className={`flex h-11 flex-col items-center justify-center gap-1 text-[10px] ${active ? 'text-accent font-semibold' : 'text-muted font-medium'}`}
          >
            <span className="relative">
              {icon}
              {href === '/groups' && unreadTotal > 0 && (
                <span className="absolute -top-1.5 -right-2 flex h-4 min-w-4 px-1 items-center justify-center rounded-full bg-sunrise text-[9px] font-bold text-white leading-none">
                  {unreadTotal > 99 ? '99+' : unreadTotal}
                </span>
              )}
            </span>
            {label}
          </Link>
        )
      })}
    </nav>
  )
}
