'use client'

import { useEffect } from 'react'
import { supabase } from '@/lib/supabaseClient'

// Resolve the session before routing so returning users never flash the login screen.
export default function Home() {
  useEffect(() => {
    supabase.auth.getSession().then(({ data: { session } }) => {
      window.location.replace(session ? '/today' : '/login')
    })
  }, [])

  return (
    <div className="flex min-h-[60vh] items-center justify-center">
      <div className="h-6 w-6 rounded-full border-2 border-steel/30 border-t-steel animate-spin" />
    </div>
  )
}
