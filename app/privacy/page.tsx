export default function PrivacyPage() {
  return (
    <div className="max-w-2xl mx-auto px-4 py-12">
      <h1 className="text-3xl font-semibold text-white mb-2">Privacy Policy</h1>
      <p className="text-sm text-white/50 mb-10">Last updated: December 28, 2026</p>

      <div className="space-y-8 text-white/80 leading-relaxed">

        <section>
          <h2 className="text-lg font-semibold text-white mb-3">1. Who We Are</h2>
          <p>
            The Uncovery Devotional is a daily devotional app for people in recovery, available on
            the web and on iPhone. This policy covers both. If you have any questions about it, contact
            us at{' '}
            <a href="mailto:george@rootawakeningfarm.org" className="text-blue-400 underline">
              george@rootawakeningfarm.org
            </a>.
          </p>
        </section>

        <section>
          <h2 className="text-lg font-semibold text-white mb-3">2. What Information We Collect</h2>
          <p className="mb-3">We only collect what the app needs to work. Depending on the features you use, that includes:</p>
          <ul className="list-disc list-inside space-y-2 pl-2">
            <li><strong>Account information</strong> — your name and email address. If you sign in with Apple or Google, we receive the name and email they share with us (Apple lets you hide your email).</li>
            <li><strong>Profile</strong> — your display name and, if you add one, a profile photo. These are shown to members of groups you join.</li>
            <li><strong>Recovery information</strong> — your clean date and the milestones you reach, if you choose to enter them.</li>
            <li><strong>Check-ins</strong> — your daily check-ins: whether you stayed clean, your mood, what you are grateful for, and any note you add.</li>
            <li><strong>Reading activity</strong> — which devotions you read and when, used for your streak and progress.</li>
            <li><strong>Journal entries, highlights, and bookmarks</strong> — notes and reflections you write and devotions you save.</li>
            <li><strong>Group activity</strong> — groups you join, messages you send, reactions, read receipts, and any reports or blocks you make.</li>
            <li><strong>Accountability partners</strong> — the people you choose as partners, the phone number you add so they can call or text you, and the alerts you send when you ask for help.</li>
            <li><strong>Settings</strong> — your time zone, reminder time, and app preferences.</li>
            <li><strong>Bug reports</strong> — what you write when you report a problem, plus your app version and device model.</li>
            <li><strong>Usage</strong> — the days you open the app, so we can count active users. We do not track what you tap or how you move through the app.</li>
            <li><strong>Notifications</strong> — on the web, if you turn on notifications, a push subscription for your browser. On iPhone, reminders are scheduled on your phone and nothing is sent to us.</li>
          </ul>
        </section>

        <section>
          <h2 className="text-lg font-semibold text-white mb-3">3. Information That Stays on Your Device</h2>
          <ul className="list-disc list-inside space-y-2 pl-2">
            <li><strong>Face ID and passcode</strong> — if you lock your journal, your iPhone checks your face or passcode. We never receive biometric data.</li>
            <li><strong>Natural voices</strong> — the voices that read devotions aloud run entirely on your iPhone. The text being read is never sent anywhere.</li>
          </ul>
        </section>

        <section>
          <h2 className="text-lg font-semibold text-white mb-3">4. Who Can See What</h2>
          <ul className="list-disc list-inside space-y-2 pl-2">
            <li><strong>Only you</strong> — your journal, highlights, bookmarks, check-ins, clean date, and reading history.</li>
            <li><strong>Members of your groups</strong> — your display name, profile photo, the messages you post, and whether you read that day&apos;s devotion.</li>
            <li><strong>Your accountability partners</strong> — the alerts you send them and your phone number, so they can reach you.</li>
            <li><strong>The app&apos;s administrators</strong> — reports of messages that break the community rules, bug reports, and basic account details needed to run and protect the app.</li>
          </ul>
        </section>

        <section>
          <h2 className="text-lg font-semibold text-white mb-3">5. How We Use Your Information</h2>
          <p className="mb-3">We use your information to:</p>
          <ul className="list-disc list-inside space-y-2 pl-2">
            <li>Run your account and show your personal content</li>
            <li>Show your streaks, clean time, milestones, and progress</li>
            <li>Run groups, group chat, and accountability partner alerts</li>
            <li>Send reminders and notifications you turn on</li>
            <li>Send account emails, such as password resets</li>
            <li>Keep the community safe and respond to reports</li>
            <li>Fix problems and improve the app</li>
          </ul>
          <p className="mt-3">
            We do not sell your personal information. We do not show ads, and we do not use your
            information for advertising or share it with data brokers.
          </p>
        </section>

        <section>
          <h2 className="text-lg font-semibold text-white mb-3">6. Tips and Monthly Support</h2>
          <p>
            Tips and the monthly supporter option on iPhone are processed by Apple through the App
            Store. We never see your payment details. Apple tells us that a purchase happened so the
            app can thank you and show the supporter heart on your profile.
          </p>
        </section>

        <section>
          <h2 className="text-lg font-semibold text-white mb-3">7. How We Store Your Information</h2>
          <p>
            Your information is stored with Supabase, our database and sign-in provider. It is
            encrypted in transit, and database security rules make sure each person can only reach the
            information they are allowed to see.
          </p>
        </section>

        <section>
          <h2 className="text-lg font-semibold text-white mb-3">8. Third-Party Services</h2>
          <p className="mb-3">The app relies on these services, each with its own privacy policy:</p>
          <ul className="list-disc list-inside space-y-2 pl-2">
            <li><strong>Supabase</strong> — database, sign-in, file storage, and live chat</li>
            <li><strong>Vercel</strong> — hosts the website</li>
            <li><strong>Resend</strong> — sends account emails</li>
            <li><strong>Apple</strong> — Sign in with Apple, App Store purchases, and crash reports from people who choose to share them with app developers</li>
            <li><strong>Google</strong> — Sign in with Google, if you use it</li>
            <li><strong>Hugging Face</strong> — hosts the natural voice files your iPhone downloads once. Like any download, Hugging Face sees the request, but no account information is sent.</li>
          </ul>
        </section>

        <section>
          <h2 className="text-lg font-semibold text-white mb-3">9. Keeping and Deleting Your Information</h2>
          <p className="mb-3">
            We keep your information while your account is open. You can delete your account at any
            time on iPhone under More, then Delete my account. On the web, email us and we will delete
            it for you. Deleting your account permanently removes your profile, journal, check-ins,
            clean date, reading history, bookmarks, partner connections, and group messages.
          </p>
          <p>
            Bug reports you sent are kept without your name so we can still fix the problem. Copies
            in backups are removed as the backups expire.
          </p>
        </section>

        <section>
          <h2 className="text-lg font-semibold text-white mb-3">10. Your Rights</h2>
          <p className="mb-3">You can:</p>
          <ul className="list-disc list-inside space-y-2 pl-2">
            <li>See and edit most of your information directly in the app</li>
            <li>Ask for a copy of the information we hold about you</li>
            <li>Ask us to correct or delete your information</li>
          </ul>
          <p className="mt-3">
            To make a request, email{' '}
            <a href="mailto:george@rootawakeningfarm.org" className="text-blue-400 underline">
              george@rootawakeningfarm.org
            </a>{' '}
            and we will respond within 30 days.
          </p>
        </section>

        <section>
          <h2 className="text-lg font-semibold text-white mb-3">11. Children&apos;s Privacy</h2>
          <p>
            The app is not meant for children under 13, and we do not knowingly collect information
            from them. If you believe a child has given us their information, contact us and we will
            delete it.
          </p>
        </section>

        <section>
          <h2 className="text-lg font-semibold text-white mb-3">12. Changes to This Policy</h2>
          <p>
            If we change this policy, we will update the date at the top of this page. If a change
            affects how your information is used in an important way, we will also let you know in the
            app.
          </p>
        </section>

        <section>
          <h2 className="text-lg font-semibold text-white mb-3">13. Contact Us</h2>
          <p>
            Questions or concerns about your privacy? Contact us at{' '}
            <a href="mailto:george@rootawakeningfarm.org" className="text-blue-400 underline">
              george@rootawakeningfarm.org
            </a>.
          </p>
        </section>

      </div>
    </div>
  )
}
