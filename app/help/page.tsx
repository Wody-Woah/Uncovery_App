export default function HelpPage() {
  const email = 'george@rootawakeningfarm.org'
  const faqs: { q: string; a: React.ReactNode }[] = [
    {
      q: 'I forgot my password.',
      a: (
        <>
          On the sign-in screen, tap <strong>Forgot password?</strong> and enter your email. We&apos;ll
          send a link to set a new one. If you signed up with Apple or Google, sign in with that
          button instead.
        </>
      ),
    },
    {
      q: 'How does the reading streak work?',
      a: (
        <>
          Reading (or listening to) each day&apos;s devotion on that day counts toward your streak.
          Every seven days you read earns a grace day, which covers one missed day so a single hard
          day doesn&apos;t erase your progress. You can read any other day from the calendar
          whenever you like.
        </>
      ),
    },
    {
      q: 'Can the devotion be read to me?',
      a: (
        <>
          Yes. In the iPhone app, tap <strong>Listen</strong> on any devotion. You can choose a
          natural voice in <strong>More &rarr; Reading voice</strong>. Natural voices are a one-time
          download of about 90&nbsp;MB, best done on Wi-Fi.
        </>
      ),
    },
    {
      q: 'How do I join or leave a group?',
      a: (
        <>
          Open <strong>Groups</strong> to join an open group or enter an invite code. To leave, open
          the group, tap the group name, and choose <strong>Leave group</strong>.
        </>
      ),
    },
    {
      q: 'Someone in a group is being hurtful. What can I do?',
      a: (
        <>
          Press and hold their message to <strong>Report</strong> it, or block them so you no longer
          see their messages. Reports go to the group&apos;s moderators and to us. You can also email
          us directly.
        </>
      ),
    },
    {
      q: 'What are accountability partners?',
      a: (
        <>
          You can choose up to three people from your groups. When you&apos;re having a hard moment,
          tap <strong>Tell my accountability partners</strong> and they&apos;ll be told you could use
          support. Nothing you&apos;ve written is ever shared with them.
        </>
      ),
    },
    {
      q: 'How do I delete my account?',
      a: (
        <>
          In the iPhone app, go to <strong>More &rarr; Delete my account</strong>. On the web, visit{' '}
          <a href="/delete-account" className="text-blue-400 underline">the Delete Account page</a>.
          This permanently removes your account and its data.
        </>
      ),
    },
    {
      q: 'Who can see my journal and check-ins?',
      a: (
        <>
          Only you. See our <a href="/privacy" className="text-blue-400 underline">Privacy Policy</a>{' '}
          for the details.
        </>
      ),
    },
  ]

  return (
    <div className="max-w-2xl mx-auto px-4 py-12">
      <h1 className="text-3xl font-semibold text-white mb-2">Help &amp; Support</h1>
      <p className="text-sm text-white/50 mb-10">The Uncovery Devotional, on the web and iPhone</p>

      <div className="space-y-8 text-white/80 leading-relaxed">

        <section className="rounded-xl border border-white/15 bg-white/5 p-5">
          <h2 className="text-lg font-semibold text-white mb-2">If you&apos;re in crisis</h2>
          <p>
            The Uncovery Devotional is a devotional, not a crisis service. If you&apos;re in danger
            or thinking about hurting yourself, call or text{' '}
            <a href="tel:988" className="text-blue-400 underline">988</a>, text HOME to{' '}
            <a href="sms:741741" className="text-blue-400 underline">741741</a>, or call 911.
          </p>
        </section>

        <section>
          <h2 className="text-lg font-semibold text-white mb-3">Contact us</h2>
          <p>
            Questions, problems, or feedback? Email{' '}
            <a href={`mailto:${email}`} className="text-blue-400 underline">{email}</a>. We usually
            reply within a few days.
          </p>
        </section>

        <section>
          <h2 className="text-lg font-semibold text-white mb-3">Common questions</h2>
          <div className="space-y-6">
            {faqs.map((f) => (
              <div key={f.q}>
                <h3 className="font-semibold text-white mb-1">{f.q}</h3>
                <p>{f.a}</p>
              </div>
            ))}
          </div>
        </section>

        <section>
          <h2 className="text-lg font-semibold text-white mb-3">More</h2>
          <p>
            <a href="/privacy" className="text-blue-400 underline">Privacy Policy</a>
            {' · '}
            <a href="/terms" className="text-blue-400 underline">Terms of Service</a>
          </p>
        </section>

      </div>
    </div>
  )
}
