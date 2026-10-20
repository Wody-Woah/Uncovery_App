import { redirect } from 'next/navigation'

// The dashboard merged into /today (the landing tab). Old links and the PWA start URL keep working.
export default function DashboardRedirect() {
  redirect('/today')
}
