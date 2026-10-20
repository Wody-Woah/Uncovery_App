'use client'

import { useState } from 'react'
import Link from 'next/link'
import { supabase } from '@/lib/supabaseClient'
import { CONTACT_EMAIL } from '@/lib/constants'
import { useSession } from '@/components/SessionProvider'
import { ChevronLeftIcon } from '@/components/icons'

export default function DeleteAccountPage() {
  const { user } = useSession()
  const [confirmText, setConfirmText] = useState('')
  const [busy, setBusy] = useState(false)
  const [error, setError] = useState<string | null>(null)
  const [done, setDone] = useState(false)

  async function deleteAccount() {
    if (!user || busy || confirmText.trim().toUpperCase() !== 'DELETE') return
    setBusy(true)
    setError(null)
    const { error } = await supabase.rpc('delete_my_account')
    if (error) {
      setError('Something went wrong and nothing was deleted. Please try again, or email us and we will do it within 7 days.')
      setBusy(false)
      return
    }
    setDone(true)
    await supabase.auth.signOut()
    setTimeout(() => { window.location.href = '/login' }, 2500)
  }

  if (done) {
    return (
      <div className="flex min-h-[60vh] flex-col items-center justify-center gap-3 text-center">
        <h1 className="font-display text-[26px] font-semibold text-ink">Your account is deleted.</h1>
        <p className="max-w-xs text-sm text-muted">Everything you wrote is gone from our systems. Thank you for the time you spent here. The door stays open.</p>
      </div>
    )
  }

  return (
    <div className="pt-1 space-y-3">
      <div className="flex items-center gap-2 pb-1">
        <Link href="/settings" aria-label="Back to settings" className="-ml-2 flex h-10 w-10 items-center justify-center rounded-xl text-ink"><ChevronLeftIcon /></Link>
        <h1 className="font-display text-[26px] font-semibold leading-[1.2] text-ink">Delete my account</h1>
      </div>

      <div className="flex flex-col gap-3 rounded-2xl border border-line bg-card px-4 py-4 text-sm leading-relaxed text-ink">
        <p>This permanently removes your account and everything in it, right now:</p>
        <ul className="list-disc space-y-1 pl-5 text-muted">
          <li>Your sign-in, display name, photo and profile</li>
          <li>Your journal entries, highlights and check-ins</li>
          <li>Your bookmarks, reading history, streak and clean date</li>
          <li>Your group memberships, messages and reactions</li>
          <li>Push notification subscriptions and accountability partners</li>
        </ul>
        <p className="text-muted">Groups you created pass to their longest-standing member, or are deleted if you were the only one. Reports you filed stay with the moderation team without your name. This cannot be undone.</p>
      </div>

      {user ? (
        <div className="flex flex-col gap-3 rounded-2xl border border-[#B3382C]/40 bg-card px-4 py-4">
          <label htmlFor="confirm" className="text-sm font-medium text-ink">Type <span className="font-mono">DELETE</span> to confirm</label>
          <input id="confirm" value={confirmText} onChange={(e) => setConfirmText(e.target.value)} autoCapitalize="characters" autoComplete="off" className="h-12 rounded-xl border border-line-strong bg-ground px-4 text-ink focus:outline-none focus:ring-2 focus:ring-[#B3382C]/30" />
          {error && <p className="text-xs text-[#B3382C]">{error}</p>}
          <button onClick={deleteAccount} disabled={busy || confirmText.trim().toUpperCase() !== 'DELETE'} className="h-12 rounded-xl bg-[#B3382C] text-sm font-semibold text-white disabled:opacity-40">{busy ? 'Deleting…' : 'Delete my account'}</button>
          <Link href="/settings" className="text-center text-sm text-muted">Keep my account</Link>
        </div>
      ) : (
        <p className="rounded-2xl border border-line bg-card px-4 py-4 text-sm text-muted">Sign in to delete your account from inside the app. If you cannot sign in, email <a href={`mailto:${CONTACT_EMAIL}?subject=Account deletion`} className="text-link underline">{CONTACT_EMAIL}</a> from the address on your account and we will delete it within 7 days and confirm by email.</p>
      )}

      <p className="px-1 text-xs text-muted">Questions? <a href={`mailto:${CONTACT_EMAIL}`} className="text-link underline">{CONTACT_EMAIL}</a></p>
    </div>
  )
}
