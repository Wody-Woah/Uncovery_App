import type { Metadata, Viewport } from 'next'
import { Inter, Lora } from 'next/font/google'
import './globals.css'
import AppChrome from '@/components/AppChrome'
import { SessionProvider } from '@/components/SessionProvider'
import { ThemeProvider } from '@/components/ThemeProvider'
import { THEME_BOOT_SCRIPT } from '@/lib/theme'

const inter = Inter({ subsets: ['latin'], variable: '--font-inter' })
const lora = Lora({
  subsets: ['latin'],
  weight: ['500', '600', '700'],
  style: ['normal', 'italic'],
  variable: '--font-lora',
})

export const metadata: Metadata = {
  title: 'The Uncovery Devotional',
  description: 'Daily devotionals designed for reflection, recovery, and spiritual growth.',
  manifest: '/manifest.json',
  appleWebApp: {
    capable: true,
    statusBarStyle: 'default',
    title: 'Uncovery',
  },
  icons: {
    apple: '/apple-touch-icon.png',
    icon: [
      { url: '/icon-192.png', sizes: '192x192', type: 'image/png' },
      { url: '/icon-512.png', sizes: '512x512', type: 'image/png' },
    ],
  },
  openGraph: {
    title: 'The Uncovery Devotional',
    description: 'Daily devotionals designed for reflection, recovery, and spiritual growth.',
    url: 'https://uncoverydevotional.com',
    type: 'website',
    images: [
      {
        url: 'https://uncoverydevotional.com/og-image.jpg',
        width: 1200,
        height: 630,
      },
    ],
  },
}

export const viewport: Viewport = {
  width: 'device-width',
  initialScale: 1,
  viewportFit: 'cover',
  themeColor: [
    { media: '(prefers-color-scheme: light)', color: '#F6F2EC' },
    { media: '(prefers-color-scheme: dark)', color: '#101C30' },
  ],
}

export default function RootLayout({ children }: { children: React.ReactNode }) {
  return (
    <html lang="en" suppressHydrationWarning>
      <head>
        <meta name="mobile-web-app-capable" content="yes" />
        {/* Paint the right theme before React loads */}
        <script dangerouslySetInnerHTML={{ __html: THEME_BOOT_SCRIPT }} />
      </head>
      <body className={`${inter.variable} ${lora.variable} font-sans`}>
        <SessionProvider>
          <ThemeProvider>
            <AppChrome>{children}</AppChrome>
          </ThemeProvider>
        </SessionProvider>
      </body>
    </html>
  )
}
