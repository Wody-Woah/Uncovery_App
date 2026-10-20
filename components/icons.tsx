// Inline SVG icons used across the app, traced from the design boards.
// Every icon takes `size` and inherits `currentColor` unless a stroke is passed.

type IconProps = { size?: number; className?: string; strokeWidth?: number }

function base(size: number, strokeWidth: number, className?: string) {
  return {
    width: size,
    height: size,
    viewBox: '0 0 24 24',
    fill: 'none',
    stroke: 'currentColor',
    strokeWidth,
    strokeLinecap: 'round' as const,
    strokeLinejoin: 'round' as const,
    'aria-hidden': true,
    className,
  }
}

/** Cross over a rising road: the Uncovery mark. */
export function LogoMark({ size = 22, className, strokeWidth = 1.8 }: IconProps) {
  return (
    <svg {...base(size, strokeWidth, className)}>
      <path d="M12 3v18M6 9h12" />
      <path d="M3 21c3-6 15-6 18 0" />
    </svg>
  )
}

export function SunIcon({ size = 22, className, strokeWidth = 1.8 }: IconProps) {
  return (
    <svg {...base(size, strokeWidth, className)}>
      <circle cx="12" cy="12" r="4" />
      <path d="M12 2v3M12 19v3M2 12h3M19 12h3M5 5l2 2M17 17l2 2M5 19l2-2M17 7l2-2" />
    </svg>
  )
}

export function MoonIcon({ size = 22, className, strokeWidth = 1.8 }: IconProps) {
  return (
    <svg {...base(size, strokeWidth, className)}>
      <path d="M21 12.8A9 9 0 1 1 11.2 3a7 7 0 0 0 9.8 9.8z" />
    </svg>
  )
}

export function ClockIcon({ size = 18, className, strokeWidth = 1.8 }: IconProps) {
  return (
    <svg {...base(size, strokeWidth, className)}>
      <circle cx="12" cy="12" r="9" />
      <path d="M12 7v5l3 2" />
    </svg>
  )
}

export function JourneyIcon({ size = 22, className, strokeWidth = 1.8 }: IconProps) {
  return (
    <svg {...base(size, strokeWidth, className)}>
      <path d="M3 20c4-10 8-10 12 0M9 20c4-14 8-14 12-4" />
    </svg>
  )
}

export function GroupsIcon({ size = 22, className, strokeWidth = 1.8 }: IconProps) {
  return (
    <svg {...base(size, strokeWidth, className)}>
      <circle cx="9" cy="8" r="3" />
      <circle cx="17" cy="9" r="2.5" />
      <path d="M3 20v-1a5 5 0 0 1 10 0v1M14 20v-1a4 4 0 0 1 7 0v1" />
    </svg>
  )
}

export function JournalIcon({ size = 22, className, strokeWidth = 1.8 }: IconProps) {
  return (
    <svg {...base(size, strokeWidth, className)}>
      <path d="M5 3h12a2 2 0 0 1 2 2v16H7a2 2 0 0 1-2-2zM5 17h14M9 7h6" />
    </svg>
  )
}

export function DotsIcon({ size = 22, className }: IconProps) {
  return (
    <svg width={size} height={size} viewBox="0 0 24 24" fill="currentColor" aria-hidden className={className}>
      <circle cx="5" cy="12" r="1.8" />
      <circle cx="12" cy="12" r="1.8" />
      <circle cx="19" cy="12" r="1.8" />
    </svg>
  )
}

export function HeartIcon({ size = 18, className, strokeWidth = 2 }: IconProps) {
  return (
    <svg {...base(size, strokeWidth, className)}>
      <path d="M12 21s-7-4.5-7-10a4 4 0 0 1 7-2.6A4 4 0 0 1 19 11c0 5.5-7 10-7 10z" />
    </svg>
  )
}

export function CheckIcon({ size = 18, className, strokeWidth = 2.2 }: IconProps) {
  return (
    <svg {...base(size, strokeWidth, className)}>
      <path d="M5 12l5 5L20 7" />
    </svg>
  )
}

export function ChevronRightIcon({ size = 16, className, strokeWidth = 2 }: IconProps) {
  return (
    <svg {...base(size, strokeWidth, className)}>
      <path d="M9 6l6 6-6 6" />
    </svg>
  )
}

export function ChevronLeftIcon({ size = 22, className, strokeWidth = 2 }: IconProps) {
  return (
    <svg {...base(size, strokeWidth, className)}>
      <path d="M15 6l-6 6 6 6" />
    </svg>
  )
}

export function ArrowRightIcon({ size = 16, className, strokeWidth = 2 }: IconProps) {
  return (
    <svg {...base(size, strokeWidth, className)}>
      <path d="M5 12h14M13 6l6 6-6 6" />
    </svg>
  )
}

export function CloseIcon({ size = 18, className, strokeWidth = 2 }: IconProps) {
  return (
    <svg {...base(size, strokeWidth, className)}>
      <path d="M6 6l12 12M18 6L6 18" />
    </svg>
  )
}

export function BookmarkIcon({ size = 20, className, strokeWidth = 1.8, filled = false }: IconProps & { filled?: boolean }) {
  return (
    <svg {...base(size, strokeWidth, className)} fill={filled ? 'currentColor' : 'none'}>
      <path d="M19 21l-7-5-7 5V5a2 2 0 0 1 2-2h10a2 2 0 0 1 2 2z" />
    </svg>
  )
}

export function PlayIcon({ size = 16, className }: IconProps) {
  return (
    <svg width={size} height={size} viewBox="0 0 24 24" fill="currentColor" aria-hidden className={className}>
      <path d="M7 5v14l11-7z" />
    </svg>
  )
}

export function StopIcon({ size = 16, className }: IconProps) {
  return (
    <svg width={size} height={size} viewBox="0 0 24 24" fill="currentColor" aria-hidden className={className}>
      <rect x="6" y="6" width="12" height="12" rx="2" />
    </svg>
  )
}

export function ShareIcon({ size = 18, className, strokeWidth = 1.8 }: IconProps) {
  return (
    <svg {...base(size, strokeWidth, className)}>
      <path d="M4 12v8a2 2 0 0 0 2 2h12a2 2 0 0 0 2-2v-8M16 6l-4-4-4 4M12 2v13" />
    </svg>
  )
}

export function CalendarIcon({ size = 16, className, strokeWidth = 1.8 }: IconProps) {
  return (
    <svg {...base(size, strokeWidth, className)}>
      <rect x="3" y="4" width="18" height="18" rx="3" />
      <path d="M3 10h18M8 2v4M16 2v4" />
    </svg>
  )
}

export function PlusIcon({ size = 20, className, strokeWidth = 2.2 }: IconProps) {
  return (
    <svg {...base(size, strokeWidth, className)}>
      <path d="M12 5v14M5 12h14" />
    </svg>
  )
}

export function SendIcon({ size = 18, className, strokeWidth = 2.2 }: IconProps) {
  return (
    <svg {...base(size, strokeWidth, className)}>
      <path d="M12 19V5M5 12l7-7 7 7" />
    </svg>
  )
}

export function PhoneIcon({ size = 18, className, strokeWidth = 2.2 }: IconProps) {
  return (
    <svg {...base(size, strokeWidth, className)}>
      <path d="M22 16.9v3a2 2 0 0 1-2.2 2 19.8 19.8 0 0 1-8.6-3.1 19.5 19.5 0 0 1-6-6A19.8 19.8 0 0 1 2.1 4.2 2 2 0 0 1 4.1 2h3a2 2 0 0 1 2 1.7c.1.9.4 1.8.7 2.6a2 2 0 0 1-.5 2.1L8.1 9.7a16 16 0 0 0 6 6l1.3-1.3a2 2 0 0 1 2.1-.4c.8.3 1.7.6 2.6.7a2 2 0 0 1 1.7 2z" />
    </svg>
  )
}

export function BookIcon({ size = 22, className, strokeWidth = 1.8 }: IconProps) {
  return (
    <svg {...base(size, strokeWidth, className)}>
      <path d="M4 4h6a3 3 0 0 1 3 3v13a2 2 0 0 0-2-2H4zM20 4h-6a3 3 0 0 0-3 3v13a2 2 0 0 1 2-2h7z" />
    </svg>
  )
}

export function TargetIcon({ size = 22, className, strokeWidth = 1.8 }: IconProps) {
  return (
    <svg {...base(size, strokeWidth, className)}>
      <circle cx="12" cy="12" r="9" />
      <circle cx="12" cy="12" r="4" />
    </svg>
  )
}

export function StarIcon({ size = 22, className, strokeWidth = 1.8 }: IconProps) {
  return (
    <svg {...base(size, strokeWidth, className)}>
      <path d="M12 2l3 7 7 .5-5.5 4.5 2 7-6.5-4-6.5 4 2-7L2 9.5 9 9z" />
    </svg>
  )
}

export function GlobeIcon({ size = 20, className, strokeWidth = 1.8 }: IconProps) {
  return (
    <svg {...base(size, strokeWidth, className)}>
      <circle cx="12" cy="12" r="9" />
      <path d="M3 12h18M12 3a14 14 0 0 1 0 18M12 3a14 14 0 0 0 0 18" />
    </svg>
  )
}

export function NoteIcon({ size = 22, className, strokeWidth = 1.8 }: IconProps) {
  return (
    <svg {...base(size, strokeWidth, className)}>
      <path d="M5 3h12a2 2 0 0 1 2 2v16H7a2 2 0 0 1-2-2zM9 7h6" />
    </svg>
  )
}

export function SearchIcon({ size = 18, className, strokeWidth = 2 }: IconProps) {
  return (
    <svg {...base(size, strokeWidth, className)}>
      <circle cx="11" cy="11" r="8" />
      <path d="m21 21-4.35-4.35" />
    </svg>
  )
}

export function LockIcon({ size = 18, className, strokeWidth = 1.8 }: IconProps) {
  return (
    <svg {...base(size, strokeWidth, className)}>
      <rect x="4" y="11" width="16" height="10" rx="2" />
      <path d="M8 11V7a4 4 0 0 1 8 0v4" />
    </svg>
  )
}
