import type { Metadata } from 'next'
import { HeroSlider } from '@/components/HeroSlider'
import { SectionWrapper } from '@/components/SectionWrapper'
import type { Locale } from '@/lib/i18n'
import { pageMetadata, seoImages } from '@/lib/seo'

type TermsPageProps = {
  params: { locale: Locale }
}

export function generateMetadata({ params }: TermsPageProps): Metadata {
  return pageMetadata({
    title: 'Terms',
    description: 'Terms of use for Advent Study Hub, including app use, content sources, account sync, service availability, and contact information.',
    path: `/${params.locale}/terms`,
    image: seoImages.legal
  })
}

export default function TermsPage() {
  const sections = [
    ['Use of the app', 'Advent Study Hub is provided for personal study, worship, and educational use. Do not misuse the app, interfere with services, or use content in ways that violate source rights.'],
    ['Content sources', 'Sabbath School lesson content is sourced from Adventech APIs. EGW, hymnal, Bible, devotional, and other resources remain subject to their own source terms, licenses, and attribution requirements.'],
    ['Accounts and sync', 'Some features may require sign-in. You are responsible for maintaining access to your account and for any data you choose to sync.'],
    ['Availability', 'We aim to keep the app useful and reliable, but services, APIs, and content availability can change. Offline features may depend on what you have already downloaded.'],
    ['No professional advice', 'The app supports religious study and devotional reading. It does not replace pastoral, medical, legal, financial, or professional advice.'],
    ['Changes', 'These terms may be updated as the app, website, and integrations evolve. Continued use after updates means you accept the revised terms.'],
    ['Contact', 'Questions about these terms can be sent to antipasshem@gmail.com.']
  ]

  return (
    <>
      <HeroSlider kicker="Legal" title="Terms of Use" body="Use terms for Advent Study Hub." />
      <SectionWrapper>
        <article className="mx-auto max-w-3xl">
        <p className="mt-4 text-sm text-muted">Last updated: June 22, 2026</p>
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
