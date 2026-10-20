'use client'

import { useEffect, useState } from 'react'
import { useParams, useRouter } from 'next/navigation'
import { supabase } from '@/lib/supabaseClient'
import { computeDaysClean, getLocalDateString } from '@/lib/dates'
import { milestonePoints } from '@/lib/cleanTime'
import { getUserFlags, updateUserFlags } from '@/lib/userFlags'
import { renderShareCard, sharePng } from '@/lib/shareImage'
import { useSession } from '@/components/SessionProvider'
import { CloseIcon, LogoMark, ShareIcon } from '@/components/icons'

type Quote = { quote: string; attribution: string }
type Group = { id: string; name: string }

const VERSES: { max: number; text: string; reference: string }[] = [
  { max: 1, text: 'Wake up, sleeper, rise from the dead, and Christ will shine on you.', reference: 'Ephesians 5:14' },
  { max: 7, text: 'The path of the righteous is like the morning sun, shining ever brighter till the full light of day.', reference: 'Proverbs 4:18' },
  { max: 30, text: 'Blessed is the one whose roots go down deep into the water.', reference: 'Jeremiah 17:7-8' },
  { max: 90, text: 'Be transformed by the renewing of your mind.', reference: 'Romans 12:2' },
  { max: 364, text: 'He brought me out into a spacious place; he rescued me because he delighted in me.', reference: 'Psalm 18:19' },
  { max: Infinity, text: 'If anyone is in Christ, the new creation has come.', reference: '2 Corinthians 5:17' },
]

export default function MilestonePage() {
  const params = useParams()
  const router = useRouter()
  const { user, profile } = useSession()
  const days = Number(params.days)
  const [label, setLabel] = useState<{ number: string; word: string } | null>(null)
  const [quote, setQuote] = useState<Quote | null>(null)
  const [groups, setGroups] = useState<Group[]>([])
  const [showGroups, setShowGroups] = useState(false)
  const [sharing, setSharing] = useState(false)
  const [told, setTold] = useState<string | null>(null)
  const [toast, setToast] = useState<string | null>(null)

  useEffect(() => {
    if (user === undefined) return
    if (user === null) { window.location.href = '/login'; return }
    const uid = user.id
    async function load() {
      const { data: p } = await supabase.from('profiles').select('clean_date').eq('id', uid).maybeSingle()
      const cleanDate = p?.clean_date ?? null
      // Resolve the label: "7 months" for calendar milestones, "90 days" otherwise.
      const pt = cleanDate ? milestonePoints(cleanDate).find((x) => x.days === days) : null
      const lbl = pt?.label ?? (days === 1 ? '1 day' : days % 365 === 0 ? `${days / 365} ${days === 365 ? 'year' : 'years'}` : `${days} days`)
      const [num, ...rest] = lbl.split(' ')
      setLabel({ number: num, word: `${rest.join(' ')} clean` })

      const [qRes, gRes] = await Promise.all([
        supabase.from('milestone_quotes').select('quote, attribution, days').eq('active', true),
        supabase.from('group_members').select('group_id').eq('user_id', uid),
      ])
      const quotes = ((qRes.data ?? []) as (Quote & { days: number })[])
      if (quotes.length) {
        const exact = quotes.filter((q) => q.days === days)
        const pool = exact.length ? exact : quotes.sort((a, b) => Math.abs(a.days - days) - Math.abs(b.days - days)).slice(0, 2)
        setQuote(pool[Math.floor(Math.random() * pool.length)])
      }
      const ids = (gRes.data ?? []).map((m: { group_id: string }) => m.group_id)
      if (ids.length) {
        const { data: gs } = await supabase.from('groups').select('id, name').in('id', ids)
        setGroups((gs ?? []) as Group[])
      }
      // Mark as shown the moment it is seen, so it never replays.
      const flags = await getUserFlags(uid)
      const shown = flags?.shown_clean_milestones ?? []
      if (!shown.includes(days)) await updateUserFlags(uid, { shown_clean_milestones: [...shown, days] })
    }
    load()
  }, [user, days])

  const verse = VERSES.find((v) => days <= v.max) ?? VERSES[VERSES.length - 1]

  async function share() {
    if (!label || sharing) return
    setSharing(true)
    try {
      const blob = await renderShareCard({ quote: verse.text, reference: verse.reference, headline: { number: label.number, label: label.word } })
      const r = await sharePng(blob, `uncovery-${days}-days.png`, `${label.number} ${label.word}. The Uncovery Devotional.`)
      if (r === 'downloaded') { setToast('Image saved'); setTimeout(() => setToast(null), 2000) }
    } catch {
      setToast('Could not create the image'); setTimeout(() => setToast(null), 2000)
    }
    setSharing(false)
  }

  async function tellGroup(g: Group) {
    if (!user || !label) return
    const today = getLocalDateString()
    const { data: p } = await supabase.from('profiles').select('clean_date').eq('id', user.id).maybeSingle()
    const n = p?.clean_date ? computeDaysClean(p.clean_date, today) : days
    const first = (profile?.display_name ?? 'I').split(' ')[0]
    await supabase.from('group_messages').insert({
      group_id: g.id, user_id: user.id,
      content: `${label.number} ${label.word} today. ${n.toLocaleString()} days, one at a time. Thank you for walking with me. — ${first}`,
      month: new Date().getMonth() + 1, day: new Date().getDate(),
    })
    setTold(g.name)
    setShowGroups(false)
  }

  function keepGoing() {
    router.replace('/today')
  }

  return (
    <div className="min-h-[100dvh] bg-[#0C1626] text-[#F2EEE8]">
      <div className="mx-auto flex min-h-[100dvh] max-w-reading flex-col px-5 pb-8 pt-[max(54px,env(safe-area-inset-top))]">
        <div className="flex items-center justify-between">
          <span className="eyebrow text-[12px] text-gold">Clean-time milestone</span>
          <button onClick={keepGoing} aria-label="Close" className="flex h-11 w-11 items-center justify-center rounded-xl"><CloseIcon /></button>
        </div>

        {/* Share card preview */}
        <div className="relative mx-auto mt-[18px] w-[300px] overflow-hidden rounded-[22px] shadow-[0_20px_50px_rgba(0,0,0,.6)]" style={{ background: 'linear-gradient(170deg,#2A5280 0%,#1E3A52 50%,#121F33 100%)' }}>
          <svg width="300" height="150" viewBox="0 0 300 150" aria-hidden className="absolute left-0 top-0"><circle cx="230" cy="150" r="90" fill="#E0B35A" opacity=".16" /><circle cx="230" cy="150" r="56" fill="#E0B35A" opacity=".22" /><path d="M0 150 C90 120 200 130 300 100 L300 150 Z" fill="#121F33" opacity=".7" /></svg>
          <div className="relative flex flex-col items-center gap-[18px] px-6 pb-[22px] pt-[26px] text-center">
            <span className="flex h-16 w-16 items-center justify-center rounded-full border-[1.5px] border-gold/70 bg-gold/20 text-gold"><LogoMark size={30} /></span>
            <div className="flex flex-col gap-1">
              <span className="font-display text-[56px] font-bold leading-none tabular">{label?.number ?? days}</span>
              <span className="text-xs font-semibold uppercase tracking-[.18em] text-gold">{label?.word ?? 'days clean'}</span>
            </div>
            <p className="font-display text-[14.5px] italic leading-[1.55] text-white/85">&ldquo;{verse.text}&rdquo;</p>
            <span className="text-[11px] font-semibold uppercase tracking-[.1em] text-white/60">{verse.reference}</span>
            <span className="w-full border-t border-white/15 pt-3 text-[11px] text-white/50">The Uncovery Devotional · uncoverydevotional.com</span>
          </div>
        </div>

        {/* Peer quote */}
        {quote && (
          <div className="mt-[18px] flex flex-col gap-1.5 rounded-[14px] border border-white/10 bg-[#182A44] px-3.5 py-3">
            <span className="eyebrow text-[#8FA3BA]">What others felt at {label ? `${label.number} ${label.word.replace(' clean', '')}` : 'this point'}</span>
            <p className="text-[13px] leading-[1.5] text-[#E4DDD0]">&ldquo;{quote.quote}&rdquo; <span className="text-[#8FA3BA]">· {quote.attribution}</span></p>
          </div>
        )}

        <div className="mt-auto flex flex-col gap-2.5 pt-6">
          <button onClick={share} disabled={sharing} className="flex h-[50px] items-center justify-center gap-2 rounded-[14px] bg-gold text-[15px] font-semibold text-[#1E2A3A] disabled:opacity-60"><ShareIcon />{sharing ? 'Preparing…' : 'Share this card'}</button>
          <div className="grid grid-cols-2 gap-2.5">
            <button onClick={() => (groups.length === 1 ? tellGroup(groups[0]) : setShowGroups(true))} disabled={groups.length === 0 || !!told} className="h-[46px] rounded-[14px] border border-white/15 bg-[#182A44] text-[13px] font-semibold disabled:opacity-60">{told ? `Told ${told}` : groups.length === 0 ? 'No group yet' : 'Tell my group'}</button>
            <button onClick={keepGoing} className="h-[46px] rounded-[14px] text-[13px] font-semibold text-[#8FA3BA]">Keep going</button>
          </div>
        </div>
      </div>

      {showGroups && (
        <div className="fixed inset-0 z-40 flex items-end justify-center bg-black/50" onClick={() => setShowGroups(false)}>
          <div className="w-full max-w-reading space-y-1 rounded-t-2xl bg-[#182A44] p-5 pb-8" onClick={(e) => e.stopPropagation()}>
            <p className="eyebrow pb-2 text-gold">Tell which group?</p>
            {groups.map((g) => <button key={g.id} onClick={() => tellGroup(g)} className="block w-full border-t border-white/10 py-3.5 text-left text-[15px] font-medium">{g.name}</button>)}
            <button onClick={() => setShowGroups(false)} className="mt-2 h-11 w-full rounded-xl border border-white/15 text-sm font-semibold">Cancel</button>
          </div>
        </div>
      )}

      {toast && <div className="fixed bottom-24 left-1/2 z-50 -translate-x-1/2 rounded-full bg-white px-4 py-2 text-xs font-semibold text-[#1E2A3A] shadow-lg">{toast}</div>}
    </div>
  )
}
