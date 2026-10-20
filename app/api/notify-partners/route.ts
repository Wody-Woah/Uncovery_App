import { NextRequest, NextResponse } from 'next/server'
import { createClient } from '@supabase/supabase-js'
import webpush from 'web-push'

/**
 * POST /api/notify-partners  { kind: 'support' | 'safety' }
 * Sends the existing Web Push to each accountability partner of the signed-in person.
 * The message is fixed on purpose: nothing the person wrote ever leaves their device.
 */

function adminClient() {
  return createClient(process.env.NEXT_PUBLIC_SUPABASE_URL!, process.env.SUPABASE_SERVICE_ROLE_KEY!)
}

export async function POST(req: NextRequest) {
  const token = req.headers.get('authorization')?.replace('Bearer ', '')
  if (!token) return NextResponse.json({ error: 'Unauthorized' }, { status: 401 })
  const admin = adminClient()
  const { data: { user } } = await admin.auth.getUser(token)
  if (!user) return NextResponse.json({ error: 'Unauthorized' }, { status: 401 })

  const body = await req.json().catch(() => ({}))
  const kind: 'support' | 'safety' = body?.kind === 'safety' ? 'safety' : 'support'

  const [{ data: profile }, { data: partners }] = await Promise.all([
    admin.from('profiles').select('display_name').eq('id', user.id).maybeSingle(),
    admin.from('profile_partners').select('partner_id').eq('user_id', user.id),
  ])
  const partnerIds = (partners ?? []).map((p: { partner_id: string }) => p.partner_id)
  if (partnerIds.length === 0) return NextResponse.json({ sent: 0, partners: 0 })

  const firstName = (profile?.display_name ?? 'Someone').split(' ')[0]
  const payload = JSON.stringify({
    title: `${firstName} is having a hard moment`,
    body: kind === 'safety'
      ? `${firstName} asked you to reach out right now. A call or a message could matter tonight.`
      : `${firstName} could use a word from you. A quick message is enough.`,
    url: '/groups',
  })

  const { data: subs } = await admin.from('push_subscriptions').select('id, endpoint, p256dh, auth').in('user_id', partnerIds)
  if (!subs || subs.length === 0) return NextResponse.json({ sent: 0, partners: partnerIds.length })

  webpush.setVapidDetails(process.env.VAPID_SUBJECT!, process.env.NEXT_PUBLIC_VAPID_PUBLIC_KEY!, process.env.VAPID_PRIVATE_KEY!)

  const stale: string[] = []
  let sent = 0
  await Promise.allSettled(
    subs.map(async (sub) => {
      try {
        await webpush.sendNotification({ endpoint: sub.endpoint, keys: { p256dh: sub.p256dh, auth: sub.auth } }, payload)
        sent++
      } catch (err: unknown) {
        const status = (err as { statusCode?: number })?.statusCode
        if (status === 404 || status === 410) stale.push(sub.id)
      }
    })
  )
  if (stale.length) await admin.from('push_subscriptions').delete().in('id', stale)

  return NextResponse.json({ sent, partners: partnerIds.length })
}
