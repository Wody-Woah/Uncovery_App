'use client'

import type { StreakMilestone } from '@/lib/streaks'

export default function StreakMilestoneModal({ milestone, onDismiss }: { milestone: StreakMilestone; onDismiss: () => void }) {
  const label = milestone.days === 180 ? '6-Month' : milestone.days === 365 ? '1-Year' : `${milestone.days}-Day`
  return (
    <div className="fixed inset-0 z-[70] flex items-center justify-center bg-black/60 backdrop-blur-sm px-4">
      <div className="w-full max-w-sm rounded-3xl overflow-hidden shadow-2xl">
        <div className="bg-gradient-to-br from-navy to-[#2a5280] px-6 pt-8 pb-6 text-center space-y-1">
          <div className="flex items-center justify-center mb-3">
            <span className="rounded-full border border-gold/40 bg-gold/20 px-3 py-1 text-xs font-semibold uppercase tracking-widest text-gold">
              {label} Streak
            </span>
          </div>
          <h2 className="font-display text-2xl font-semibold text-white">{milestone.title}</h2>
          <p className="text-sm text-white/70">{milestone.message}</p>
        </div>
        <div className="bg-card px-6 py-6 space-y-5">
          <blockquote className="space-y-1 text-center">
            <p className="font-display italic text-[15px] text-ink leading-relaxed">{milestone.scripture}</p>
            <p className="text-xs font-semibold uppercase tracking-widest text-link">{milestone.reference}</p>
          </blockquote>
          <div className="rounded-xl bg-ground border border-line px-4 py-3 text-center">
            <p className="text-sm text-ink leading-relaxed">{milestone.congratulations}</p>
          </div>
          <button onClick={onDismiss} className="w-full rounded-xl bg-steel px-4 py-3 text-sm font-semibold text-white hover:bg-steel/90 transition-colors">
            Keep going
          </button>
        </div>
      </div>
    </div>
  )
}
