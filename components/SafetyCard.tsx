'use client'

import { useEffect, useState } from 'react'
import Link from 'next/link'
import { supabase } from '@/lib/supabaseClient'
import { useSession } from '@/components/SessionProvider'
import { HeartIcon, PhoneIcon } from '@/components/icons'
import type { SafetyMatch } from '@/lib/safetyPhrases'

type Partner = { id: string; display_name: string | null }

/**
 * The One-CheckIn-Safety card. Rendered inline the moment worrying words appear.
 * It never sends anything on its own; every action is a tap.
 */
export default function SafetyCard({ match, compact = false }: { match: SafetyMatch; compact?: boolean }) {
  const { user } = useSession()
  const [partners, setPartners] = useState<Partner[]>([])
  const [told, setTold] = useState<'idle' | 'sending' | 'sent' | 'none'>('idle')

  useEffect(() => {
    if (!user) return
    supabase
      .from('profile_partners')
      .select('partner_id')
      .eq('user_id', user.id)
      .then(async ({ data }) => {
        const ids = (data ?? []).map((r: { partner_id: string }) => r.partner_id)
        if (!ids.length) return
        const { data: profiles } = await supabase.from('profiles').select('id, display_name').in('id', ids)
        setPartners((profiles ?? []) as Partner[])
      })
  }, [user])

  async function tellPartners() {
    if (!user || told === 'sending') return
    if (partners.length === 0) { setTold('none'); return }
    setTold('sending')
    try {
      await supabase.from('partner_alerts').insert(
        partners.map((p) => ({ user_id: user.id, partner_id: p.id, kind: 'safety' }))
      )
      const { data: { session } } = await supabase.auth.getSession()
      await fetch('/api/notify-partners', {
        method: 'POST',
        headers: { 'Content-Type': 'application/json', Authorization: `Bearer ${session?.access_token}` },
        body: JSON.stringify({ kind: 'safety' }),
      }).catch(() => {})
      setTold('sent')
    } catch {
      setTold('idle')
    }
  }

  const names = partners.map((p) => (p.display_name ?? 'a partner').split(' ')[0])
  const partnerLabel =
    names.length === 0 ? 'Tell my partners'
    : names.length === 1 ? `Tell ${names[0]}`
    : names.length === 2 ? `Tell ${names[0]} and ${names[1]}`
    : `Tell ${names[0]}, ${names[1]} and ${names.length - 2} more`

  const others = match.kind === 'others'

  return (
    <div className="flex flex-col gap-3 rounded-[18px] border-2 border-gold bg-[#F7F1E6] p-[18px] text-[#1E2A3A] shadow-[0_18px_44px_rgba(0,0,0,.3)]">
      <div className="flex items-center gap-2.5">
        <span className="flex h-9 w-9 shrink-0 items-center justify-center rounded-xl bg-[#1E3A52] text-gold"><HeartIcon /></span>
        <span className="font-display text-[19px] font-semibold leading-[1.2]">You&apos;re still here. That counts.</span>
      </div>
      <p className="text-sm leading-[1.5] text-[#3C4A58]">
        {others
          ? 'It sounds like something is burning hot right now. Before anything happens that cannot be undone, talk to someone who is awake and wants to help you through the next hour.'
          : 'It sounds like tonight is heavy. You don’t have to carry it alone, and you don’t have to wait until morning. Someone is awake right now who wants to talk with you.'}
      </p>
      <div className="flex flex-col gap-2">
        <a href="tel:988" className="flex h-[50px] items-center justify-center gap-2 rounded-[14px] bg-[#B3382C] text-[15px] font-bold text-white">
          <PhoneIcon />Call or text 988
        </a>
        <div className="grid grid-cols-2 gap-2">
          <a href="sms:741741&body=HOME" className="flex h-[46px] items-center justify-center rounded-xl bg-[#1E3A52] text-center text-[13px] font-semibold text-white">Text HOME to 741741</a>
          <button
            type="button"
            onClick={tellPartners}
            disabled={told === 'sending' || told === 'sent'}
            className="flex h-[46px] items-center justify-center rounded-xl border border-[#1E3A52]/30 bg-white px-2 text-center text-[13px] font-semibold text-[#1E3A52] disabled:opacity-70"
          >
            {told === 'sent' ? 'Partners told' : told === 'sending' ? 'Sending…' : told === 'none' ? 'No partners yet' : partnerLabel}
          </button>
        </div>
        {told === 'none' && (
          <p className="text-xs text-[#6B7684]">Pick accountability partners in <Link href="/settings" className="underline">Settings</Link> and this button will reach them.</p>
        )}
      </div>
      <p className="text-[11.5px] leading-[1.45] text-[#6B7684]">
        If you are in immediate danger, call <a href="tel:911" className="font-semibold underline">911</a>. The Uncovery is a devotional, not a crisis service, but these people are.
      </p>
      {!compact && (
        <p className="text-[11.5px] leading-[1.45] text-[#6B7684]">
          This card appears when what you wrote includes words about hurting yourself or someone else. Nothing is sent anywhere unless you tap a button. You can still save what you wrote.
        </p>
      )}
    </div>
  )
}
