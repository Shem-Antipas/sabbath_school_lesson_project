import type { Metadata } from 'next'
import { HeroSlider } from '@/components/HeroSlider'
import { SectionWrapper } from '@/components/SectionWrapper'
import type { Locale } from '@/lib/i18n'
import { pageMetadata, seoImages } from '@/lib/seo'

type PrivacyPageProps = {
  params: { locale: Locale }
}

export function generateMetadata({ params }: PrivacyPageProps): Metadata {
  return pageMetadata({
    title: 'Privacy Policy',
    description: 'Privacy policy for Advent Study Hub, covering Firebase Auth, synced highlights, local storage, notifications, and Google Play Services.',
    path: `/${params.locale}/privacy-policy`,
    image: seoImages.legal
  })
}

export default function PrivacyPolicyPage() {
  const sections = [
    ['Information we collect', 'Advent Study Hub may store app settings, downloaded content references, highlights, reading progress, reminders, and account identifiers when you choose to sign in.'],
    ['Firebase Auth', 'The app may use Firebase Authentication for email or anonymous sign-in. Authentication is used to identify your account and support synced features such as highlights.'],
    ['Synced and local data', 'Highlights and related study data can be stored locally on your device and synced to cloud storage when you are signed in. Downloaded lessons, EGW books, devotionals, Bible datasets, and settings may be stored locally for offline use.'],
    ['Notifications', 'Reminder notifications are scheduled on your device for daily lesson study and weekly Sabbath reminders. Android may require notification and exact alarm permissions for reliable reminders.'],
    ['Third-party services', 'The app may rely on Google Play Services, Firebase services, Adventech, and other content providers for content delivery, authentication, storage, analytics, or platform operation.'],
    ['No sale of data', 'We do not sell personal data. Data is used to operate, improve, support, and secure Advent Study Hub.'],
    ['Your choices', 'You can disable notifications, remove downloaded content, sign out, or uninstall the app. For account-related deletion requests, contact support.'],
    ['Contact', 'Questions about privacy can be sent to antipasshem@gmail.com.']
  ]

  return (
    <>
      <HeroSlider kicker="Legal" title="Privacy Policy" body="How app and website data is handled." />
      <SectionWrapper>
        <article className="mx-auto max-w-3xl">
        <p className="mt-4 text-sm text-muted">Last updated: June 22, 2026</p>
        <p className="mt-6 text-lg leading-8 text-muted">
          This policy explains how Advent Study Hub handles app and website data.
        </p>
        <div className="mt-10 space-y-7">
          {sections.map(([title, body]) => (
            <section key={title}>
              <h2 className="text-2xl font-bold text-ink">{title}</h2>
              <p className="mt-3 leading-7 text-muted">{body}</p>
            </section>
          ))}
        </div>
      </article>
      </SectionWrapper>
    </>
  )
}
