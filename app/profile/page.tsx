'use client'

import { useCallback, useEffect, useRef, useState } from 'react'
import Link from 'next/link'
import Cropper from 'react-easy-crop'
import type { Area } from 'react-easy-crop'
import { supabase } from '@/lib/supabaseClient'
import { getLocalDateString } from '@/lib/dates'
import { updateUserFlags } from '@/lib/userFlags'
import { useSession } from '@/components/SessionProvider'
import Avatar from '@/components/Avatar'
import { ChevronLeftIcon } from '@/components/icons'

async function getCroppedBlob(imageSrc: string, pixelCrop: Area): Promise<Blob> {
  const img = await createImageBitmap(await fetch(imageSrc).then((r) => r.blob()))
  const canvas = document.createElement('canvas')
  canvas.width = pixelCrop.width
  canvas.height = pixelCrop.height
  const ctx = canvas.getContext('2d')!
  ctx.drawImage(img, pixelCrop.x, pixelCrop.y, pixelCrop.width, pixelCrop.height, 0, 0, pixelCrop.width, pixelCrop.height)
  return new Promise((resolve, reject) =>
    canvas.toBlob((blob) => (blob ? resolve(blob) : reject(new Error('Canvas is empty'))), 'image/jpeg', 0.92)
  )
}

const INTENTS = [
  ['recovery', 'In recovery'],
  ['supporting', 'Walking with someone'],
  ['faith', 'Rebuilding faith'],
  ['reading', 'Daily reading'],
] as const

export default function ProfilePage() {
  const { user } = useSession()
  const fileInputRef = useRef<HTMLInputElement>(null)
  const [ready, setReady] = useState(false)
  const [email, setEmail] = useState<string | null>(null)
  const [displayName, setDisplayName] = useState('')
  const [bio, setBio] = useState('')
  const [avatarUrl, setAvatarUrl] = useState<string | null>(null)
  const [intent, setIntent] = useState<string>('')
  const [cleanDate, setCleanDate] = useState('')
  const originalCleanDate = useRef('')
  const [dailySpend, setDailySpend] = useState('')
  const [avatarBusy, setAvatarBusy] = useState(false)
  const [avatarError, setAvatarError] = useState<string | null>(null)
  const [cropSrc, setCropSrc] = useState<string | null>(null)
  const [crop, setCrop] = useState({ x: 0, y: 0 })
  const [zoom, setZoom] = useState(1)
  const [croppedAreaPixels, setCroppedAreaPixels] = useState<Area | null>(null)
  const [savedField, setSavedField] = useState<string | null>(null)
  const [newPassword, setNewPassword] = useState('')
  const [confirmPassword, setConfirmPassword] = useState('')
  const [passwordMsg, setPasswordMsg] = useState<{ ok: boolean; text: string } | null>(null)
  const [passwordBusy, setPasswordBusy] = useState(false)

  useEffect(() => {
    if (user === undefined) return
    if (user === null) { window.location.href = '/login'; return }
    setEmail(user.email ?? null)
    supabase.from('profiles').select('display_name, bio, avatar_url, intent, clean_date, daily_spend').eq('id', user.id).maybeSingle().then(({ data }) => {
      if (data) {
        setDisplayName(data.display_name ?? '')
        setBio(data.bio ?? '')
        setAvatarUrl(data.avatar_url ?? null)
        setIntent(data.intent ?? '')
        setCleanDate(data.clean_date ?? '')
        originalCleanDate.current = data.clean_date ?? ''
        setDailySpend(data.daily_spend != null ? String(data.daily_spend) : '')
      }
      setReady(true)
    })
  }, [user])

  async function patch(fields: Record<string, unknown>, label: string) {
    if (!user) return
    await supabase.from('profiles').update({ ...fields, updated_at: new Date().toISOString() }).eq('id', user.id)
    window.dispatchEvent(new Event('uncovery:profile-changed'))
    setSavedField(label)
    setTimeout(() => setSavedField((s) => (s === label ? null : s)), 1800)
  }

  async function saveCleanDate(value: string) {
    if (!user) return
    setCleanDate(value)
    await patch({ clean_date: value || null, show_clean_date_card: !!value }, 'clean')
    if (value !== originalCleanDate.current) {
      // A new clean date means new milestones: forget which ones were shown.
      await updateUserFlags(user.id, { shown_clean_milestones: [] })
      originalCleanDate.current = value
    }
  }

  async function handleFileSelect(e: React.ChangeEvent<HTMLInputElement>) {
    const file = e.target.files?.[0]
    if (!file) return
    if (!file.type.startsWith('image/') && !/\.heic$|\.heif$/i.test(file.name)) { setAvatarError('Please choose an image.'); return }
    if (file.size > 5 * 1024 * 1024) { setAvatarError('Image must be under 5MB.'); return }
    setAvatarError(null)
    let blob: Blob = file
    if (file.type === 'image/heic' || file.type === 'image/heif' || /\.heic$|\.heif$/i.test(file.name)) {
      setAvatarBusy(true)
      try {
        const heic2any = (await import('heic2any')).default
        const converted = await heic2any({ blob: file, toType: 'image/jpeg', quality: 0.92 })
        blob = Array.isArray(converted) ? converted[0] : converted
      } catch {
        setAvatarError('Could not convert this photo. Try a different one.')
        setAvatarBusy(false)
        return
      }
      setAvatarBusy(false)
    }
    setCropSrc(URL.createObjectURL(blob))
    setCrop({ x: 0, y: 0 })
    setZoom(1)
    e.target.value = ''
  }

  const onCropComplete = useCallback((_: Area, pixels: Area) => setCroppedAreaPixels(pixels), [])

  async function handleCropConfirm() {
    if (!cropSrc || !croppedAreaPixels || !user) return
    setAvatarBusy(true)
    setCropSrc(null)
    try {
      const blob = await getCroppedBlob(cropSrc, croppedAreaPixels)
      const filePath = `${user.id}/avatar.jpg`
      const { error } = await supabase.storage.from('avatars').upload(filePath, blob, { upsert: true, contentType: 'image/jpeg' })
      if (error) { setAvatarError('Upload failed. Please try again.'); setAvatarBusy(false); return }
      const { data: { publicUrl } } = supabase.storage.from('avatars').getPublicUrl(filePath)
      await patch({ avatar_url: publicUrl }, 'photo')
      setAvatarUrl(`${publicUrl}?t=${Date.now()}`)
    } catch {
      setAvatarError('Something went wrong. Please try again.')
    }
    setAvatarBusy(false)
  }

  async function removeAvatar() {
    if (!user) return
    setAvatarBusy(true)
    await supabase.storage.from('avatars').remove([`${user.id}/avatar.jpg`])
    await patch({ avatar_url: null }, 'photo')
    setAvatarUrl(null)
    setAvatarBusy(false)
  }

  async function changePassword(e: React.FormEvent) {
    e.preventDefault()
    setPasswordMsg(null)
    if (newPassword.length < 8) { setPasswordMsg({ ok: false, text: 'Use at least 8 characters.' }); return }
    if (newPassword !== confirmPassword) { setPasswordMsg({ ok: false, text: 'The passwords do not match.' }); return }
    setPasswordBusy(true)
    const { error } = await supabase.auth.updateUser({ password: newPassword })
    setPasswordBusy(false)
    if (error) setPasswordMsg({ ok: false, text: error.message })
    else { setPasswordMsg({ ok: true, text: 'Password updated.' }); setNewPassword(''); setConfirmPassword('') }
  }

  const input = 'h-12 w-full rounded-xl border border-line-strong bg-ground px-4 text-[15px] text-ink placeholder:text-muted/60 focus:outline-none focus:ring-2 focus:ring-accent/30'
  const label = 'eyebrow text-muted mb-1.5 block'
  const card = 'flex flex-col gap-3 rounded-2xl border border-line bg-card px-4 py-4'
  const Saved = ({ k }: { k: string }) => (savedField === k ? <span className="text-xs font-semibold text-accent">Saved</span> : null)

  if (!ready) {
    return <div className="pt-1 space-y-2.5 animate-pulse">{[0, 1, 2, 3].map((i) => <div key={i} className="h-32 rounded-2xl bg-card" />)}</div>
  }

  return (
    <>
      {cropSrc && (
        <div className="fixed inset-0 z-[60] flex flex-col bg-black">
          <div className="relative flex-1">
            <Cropper image={cropSrc} crop={crop} zoom={zoom} aspect={1} cropShape="round" showGrid={false} onCropChange={setCrop} onZoomChange={setZoom} onCropComplete={onCropComplete} />
          </div>
          <div className="flex items-center gap-4 bg-black px-6 py-4">
            <span className="text-xs text-white/50">–</span>
            <input type="range" min={1} max={3} step={0.01} value={zoom} onChange={(e) => setZoom(Number(e.target.value))} className="flex-1 accent-steel" />
            <span className="text-xs text-white/50">+</span>
          </div>
          <div className="flex gap-3 bg-black px-6 pb-8">
            <button onClick={() => setCropSrc(null)} className="flex-1 rounded-xl border border-white/20 py-3 text-sm font-medium text-white">Cancel</button>
            <button onClick={handleCropConfirm} className="flex-1 rounded-xl bg-steel py-3 text-sm font-medium text-white">Use photo</button>
          </div>
        </div>
      )}

      <div className="pt-1 space-y-2.5">
        <div className="flex items-center gap-2 pb-1">
          <Link href="/settings" aria-label="Back to settings" className="-ml-2 flex h-10 w-10 items-center justify-center rounded-xl text-ink"><ChevronLeftIcon /></Link>
          <h1 className="font-display text-[26px] font-semibold leading-[1.2] text-ink">Edit profile</h1>
        </div>

        {/* Photo + name */}
        <div className={card}>
          <div className="flex items-center gap-4">
            <button onClick={() => fileInputRef.current?.click()} disabled={avatarBusy} className="relative shrink-0 rounded-full focus:outline-none">
              <Avatar avatarUrl={avatarUrl} displayName={displayName} size="xl" />
              <span className="absolute bottom-0 right-0 flex h-7 w-7 items-center justify-center rounded-full border-2 border-card bg-steel text-white">
                <svg width="14" height="14" viewBox="0 0 24 24" fill="none" stroke="currentColor" strokeWidth="2" strokeLinecap="round" strokeLinejoin="round" aria-hidden><path d="M23 19a2 2 0 0 1-2 2H3a2 2 0 0 1-2-2V8a2 2 0 0 1 2-2h4l2-3h6l2 3h4a2 2 0 0 1 2 2z" /><circle cx="12" cy="13" r="4" /></svg>
              </span>
            </button>
            <input ref={fileInputRef} type="file" accept="image/*,.heic,.heif" className="hidden" onChange={handleFileSelect} />
            <div className="flex flex-col gap-1 text-sm">
              <span className="text-xs text-muted">{avatarBusy ? 'Working…' : avatarError ?? 'Tap the photo to change it.'}</span>
              {avatarUrl && !avatarBusy && <button onClick={removeAvatar} className="text-left text-xs text-[#B3382C]">Remove photo</button>}
              <Saved k="photo" />
            </div>
          </div>
          <div>
            <label className={label}>Display name <Saved k="name" /></label>
            <input type="text" value={displayName} onChange={(e) => setDisplayName(e.target.value)} onBlur={() => displayName.trim() && patch({ display_name: displayName.trim() }, 'name')} placeholder="Your name" className={input} />
            <p className="mt-1 text-xs text-muted">How you appear to others in groups.</p>
          </div>
          <div>
            <label className={label}>Bio <Saved k="bio" /></label>
            <textarea value={bio} onChange={(e) => setBio(e.target.value)} onBlur={() => patch({ bio: bio.trim() || null }, 'bio')} rows={3} placeholder="A little about you…" className={`${input} h-auto resize-none py-3 leading-relaxed`} />
          </div>
          <div>
            <label className={label}>Email</label>
            <input type="email" value={email ?? ''} readOnly className={`${input} text-muted`} />
          </div>
        </div>

        {/* What brings you here */}
        <div className={card}>
          <label className={label}>What brings you here <Saved k="intent" /></label>
          <div className="grid grid-cols-2 gap-2">
            {INTENTS.map(([v, l]) => (
              <button key={v} onClick={() => { setIntent(v); patch({ intent: v }, 'intent') }} className={`h-11 rounded-xl text-[13px] ${intent === v ? 'border-2 border-accent bg-accent/10 font-semibold text-ink' : 'border border-line-strong font-medium text-ink'}`}>{l}</button>
            ))}
          </div>
        </div>

        {/* Clean date */}
        <div className={card}>
          <div>
            <label className={label}>Clean date <Saved k="clean" /></label>
            <input type="date" value={cleanDate} onChange={(e) => saveCleanDate(e.target.value)} max={getLocalDateString()} className={input} />
            <p className="mt-1 text-xs text-muted">Counted on your local calendar. Changing it resets which milestones you have seen. Never shared.</p>
          </div>
          <div>
            <label className={label}>Money you used to spend per day <span className="normal-case tracking-normal">(optional)</span> <Saved k="spend" /></label>
            <div className="relative">
              <span className="pointer-events-none absolute left-4 top-1/2 -translate-y-1/2 text-muted">$</span>
              <input type="number" inputMode="decimal" min={0} step="1" value={dailySpend} onChange={(e) => setDailySpend(e.target.value)} onBlur={() => patch({ daily_spend: dailySpend ? Number(dailySpend) : null }, 'spend')} placeholder="0" className={`${input} pl-8`} />
            </div>
            <p className="mt-1 text-xs text-muted">Shows a &ldquo;Saved&rdquo; figure on your Journey card. Leave it empty to hide it.</p>
          </div>
        </div>

        {/* Password */}
        <form onSubmit={changePassword} className={card}>
          <label className={label}>Change password</label>
          {passwordMsg && <p className={`text-sm ${passwordMsg.ok ? 'text-accent' : 'text-[#B3382C]'}`}>{passwordMsg.text}</p>}
          <input type="password" value={newPassword} onChange={(e) => setNewPassword(e.target.value)} placeholder="New password (8+ characters)" autoComplete="new-password" className={input} />
          <input type="password" value={confirmPassword} onChange={(e) => setConfirmPassword(e.target.value)} placeholder="Repeat new password" autoComplete="new-password" className={input} />
          <button type="submit" disabled={passwordBusy || !newPassword} className="h-11 rounded-xl bg-steel text-sm font-semibold text-white disabled:opacity-50">{passwordBusy ? 'Updating…' : 'Update password'}</button>
        </form>
      </div>
    </>
  )
}
