import type { Config } from 'tailwindcss'

// Every color is backed by a CSS variable holding an RGB triplet (see app/globals.css),
// so `bg-steel/20` style opacity modifiers keep working and the theme can flip at runtime.
const v = (name: string) => `rgb(var(--c-${name}) / <alpha-value>)`

const config: Config = {
  content: [
    './app/**/*.{js,ts,jsx,tsx,mdx}',
    './components/**/*.{js,ts,jsx,tsx,mdx}',
  ],
  theme: {
    extend: {
      colors: {
        // Existing names, now theme-aware
        canvas: v('paper'),     // reading paper / input backgrounds
        charcoal: v('ink'),     // primary text
        steel: v('steel'),      // buttons, links, labels
        muted: v('muted'),      // secondary text
        sunrise: v('sunrise'),  // warm accent, destructive
        // New names from the design boards
        ground: v('ground'),    // page background
        paper: v('paper'),      // reading paper
        card: v('card'),        // card surface
        nav: v('nav'),          // tab bar / top bar surface
        ink: v('ink'),
        navy: v('navy'),
        gold: v('gold'),
        accent: v('accent'),    // steel in light, gold in dark (active tab, eyebrows)
        link: v('link'),        // steel in light, pale steel in dark
      },
      borderColor: {
        line: 'var(--c-line)',
      },
      fontFamily: {
        serif: ['var(--font-lora)', 'Georgia', 'Cambria', '"Times New Roman"', 'serif'],
        display: ['var(--font-lora)', 'Georgia', 'serif'],
        sans: ['var(--font-inter)', 'Inter', 'system-ui', 'sans-serif'],
      },
      maxWidth: {
        reading: '700px',
      },
    },
  },
  plugins: [],
}

export default config
