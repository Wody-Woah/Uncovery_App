/**
 * Renders a 1080x1920 share card (the C-Milestone look): navy gradient, gold sun,
 * a serif quote, a title line, a reference and the site footer. Returns a PNG blob.
 */

type ShareCard = {
  quote: string
  title?: string
  reference?: string
  /** Big number + label, used by milestone cards instead of a title. */
  headline?: { number: string; label: string }
}

function wrap(ctx: CanvasRenderingContext2D, text: string, maxWidth: number): string[] {
  const words = text.split(/\s+/)
  const lines: string[] = []
  let line = ''
  for (const w of words) {
    const test = line ? `${line} ${w}` : w
    if (ctx.measureText(test).width > maxWidth && line) {
      lines.push(line)
      line = w
    } else {
      line = test
    }
  }
  if (line) lines.push(line)
  return lines
}

export async function renderShareCard(card: ShareCard): Promise<Blob> {
  try {
    await Promise.all([
      document.fonts.load('italic 600 54px Lora'),
      document.fonts.load('700 180px Lora'),
      document.fonts.load('600 40px Inter'),
    ])
  } catch {}

  const W = 1080
  const H = 1920
  const canvas = document.createElement('canvas')
  canvas.width = W
  canvas.height = H
  const ctx = canvas.getContext('2d')!

  // Background
  const g = ctx.createLinearGradient(0, 0, W * 0.3, H)
  g.addColorStop(0, '#2A5280')
  g.addColorStop(0.5, '#1E3A52')
  g.addColorStop(1, '#121F33')
  ctx.fillStyle = g
  ctx.fillRect(0, 0, W, H)

  // Gold sun
  ctx.globalAlpha = 0.16
  ctx.fillStyle = '#E0B35A'
  ctx.beginPath(); ctx.arc(820, 540, 320, 0, Math.PI * 2); ctx.fill()
  ctx.globalAlpha = 0.22
  ctx.beginPath(); ctx.arc(820, 540, 200, 0, Math.PI * 2); ctx.fill()
  ctx.globalAlpha = 0.7
  ctx.fillStyle = '#121F33'
  ctx.beginPath()
  ctx.moveTo(0, 560)
  ctx.bezierCurveTo(320, 450, 720, 490, 1080, 380)
  ctx.lineTo(1080, 620)
  ctx.lineTo(0, 620)
  ctx.closePath()
  ctx.fill()
  ctx.globalAlpha = 1

  // Mark: cross over a road
  ctx.strokeStyle = '#E0B35A'
  ctx.lineWidth = 8
  ctx.lineCap = 'round'
  ctx.beginPath()
  ctx.arc(540, 420, 110, 0, Math.PI * 2)
  ctx.strokeStyle = 'rgba(224,179,90,0.7)'
  ctx.lineWidth = 5
  ctx.stroke()
  ctx.fillStyle = 'rgba(224,179,90,0.18)'
  ctx.fill()
  ctx.strokeStyle = '#E0B35A'
  ctx.lineWidth = 8
  ctx.beginPath(); ctx.moveTo(540, 350); ctx.lineTo(540, 490); ctx.stroke()
  ctx.beginPath(); ctx.moveTo(495, 395); ctx.lineTo(585, 395); ctx.stroke()
  ctx.beginPath(); ctx.moveTo(470, 492); ctx.quadraticCurveTo(540, 440, 610, 492); ctx.stroke()

  ctx.textAlign = 'center'
  ctx.fillStyle = '#FFFFFF'
  let y = 720

  if (card.headline) {
    ctx.font = '700 220px Lora, Georgia, serif'
    ctx.fillText(card.headline.number, W / 2, y + 120)
    y += 200
    ctx.font = '600 40px Inter, system-ui, sans-serif'
    ctx.fillStyle = '#E0B35A'
    ctx.fillText(card.headline.label.toUpperCase().split('').join(' '), W / 2, y)
    y += 120
  } else if (card.title) {
    ctx.font = '600 40px Inter, system-ui, sans-serif'
    ctx.fillStyle = '#E0B35A'
    ctx.fillText(card.title.toUpperCase().split('').join(' '), W / 2, y)
    y += 110
  }

  // Quote
  ctx.fillStyle = 'rgba(255,255,255,0.9)'
  ctx.font = 'italic 600 56px Lora, Georgia, serif'
  const lines = wrap(ctx, `“${card.quote}”`, 860)
  const lineHeight = 84
  for (const l of lines.slice(0, 12)) {
    ctx.fillText(l, W / 2, y)
    y += lineHeight
  }

  if (card.reference) {
    y += 30
    ctx.font = '600 34px Inter, system-ui, sans-serif'
    ctx.fillStyle = 'rgba(255,255,255,0.65)'
    ctx.fillText(card.reference.toUpperCase(), W / 2, y)
  }

  // Footer
  ctx.strokeStyle = 'rgba(255,255,255,0.14)'
  ctx.lineWidth = 2
  ctx.beginPath(); ctx.moveTo(140, H - 200); ctx.lineTo(W - 140, H - 200); ctx.stroke()
  ctx.font = '500 32px Inter, system-ui, sans-serif'
  ctx.fillStyle = 'rgba(255,255,255,0.55)'
  ctx.fillText('The Uncovery Devotional · uncoverydevotional.com', W / 2, H - 130)

  return new Promise((resolve, reject) => {
    canvas.toBlob((b) => (b ? resolve(b) : reject(new Error('Could not render image'))), 'image/png')
  })
}

/** Share a PNG through the native share sheet, falling back to a download. */
export async function sharePng(blob: Blob, filename: string, text?: string): Promise<'shared' | 'downloaded' | 'cancelled'> {
  const file = new File([blob], filename, { type: 'image/png' })
  if (typeof navigator !== 'undefined' && navigator.share && (!navigator.canShare || navigator.canShare({ files: [file] }))) {
    try {
      await navigator.share({ files: [file], text })
      return 'shared'
    } catch (err) {
      if ((err as Error).name === 'AbortError') return 'cancelled'
    }
  }
  const url = URL.createObjectURL(blob)
  const a = document.createElement('a')
  a.href = url
  a.download = filename
  document.body.appendChild(a)
  a.click()
  a.remove()
  setTimeout(() => URL.revokeObjectURL(url), 5000)
  return 'downloaded'
}
