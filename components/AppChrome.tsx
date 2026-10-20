'use client'

import type { ReactNode } from 'react'
import Image from 'next/image'
import { usePathname } from 'next/navigation'
import Header from '@/components/Header'
import BottomNav from '@/components/BottomNav'
import { hidesHeaderOnly, isAuthRoute, isEdgeToEdgeRoute, isFullScreenRoute } from '@/lib/chrome'

/**
 * Decides per route which chrome to draw. Auth pages keep the hero photo; full-screen
 * flows (reading, chat, support, check-in, onboarding) draw their own top bars.
 */
export default function AppChrome({ children }: { children: ReactNode }) {
  const pathname = usePathname() ?? ''
  const auth = isAuthRoute(pathname)
  const fullScreen = isFullScreenRoute(pathname)
  const headerless = hidesHeaderOnly(pathname)
  const edge = isEdgeToEdgeRoute(pathname)

  return (
    <div className={`relative min-h-screen ${auth ? 'force-light' : ''}`}>
      {auth && (
        <div className="fixed inset-0 -z-10">
          <Image src="/login-hero.jpg" alt="" fill sizes="100vw" className="object-cover" priority />
          <div className="absolute inset-0 bg-black/50" />
        </div>
      )}

      {!fullScreen && !headerless && <Header />}

      {edge ? (
        <main className={fullScreen ? '' : 'pb-24 md:pb-10'}>{children}</main>
      ) : (
        <main className="mx-auto max-w-reading px-5 pt-1 pb-28 md:pb-10">{children}</main>
      )}

      {!fullScreen && <BottomNav />}
    </div>
  )
}
