import type { Metadata } from 'next'
import Image from 'next/image'
import { CheckCircle2, Mail, QrCode, Smartphone } from 'lucide-react'
import { AppStoreBadge } from '@/components/AppStoreBadge'
import { HeroSlider } from '@/components/HeroSlider'
import { SectionWrapper } from '@/components/SectionWrapper'
import { appVersion, playStoreUrl, supportEmail } from '@/lib/site'
import type { Locale } from '@/lib/i18n'
import { pageMetadata, seoImages } from '@/lib/seo'

type DownloadPageProps = {
  params: { locale: Locale }
}

export function generateMetadata({ params }: DownloadPageProps): Metadata {
  return pageMetadata({
    title: 'Download Advent Study Hub',
    description: 'Download Advent Study Hub free on Google Play for Sabbath School lessons, Bible reading, EGW books, devotionals, hymns, notes, and offline saved resources on Android.',
    path: `/${params.locale}/download`,
    image: seoImages.download
  })
}

export default function DownloadPage() {
  const features = ['Sabbath School lessons', 'Bible reader and Bible notes', 'EGW and devotional libraries', 'Hymnal with MIDI audio for supported hymns', 'Downloaded EGW books and devotionals', 'Optional sign-in sync for highlights and notes']
  const firstSteps = [
    'Open the app and start from Home for the current lesson and daily study prompts.',
    'Use Study for Sabbath School lessons, including English and Kiswahili where source content is available.',
    'Open Library for Bible, EGW books, devotionals, hymns, mission stories, and saved highlights.',
    'Download supported books and devotionals before travel or low-connectivity moments.'
  ]

  return (
    <>
      <HeroSlider
        kicker="Download"
        title="Download on Android."
        body="Start studying without creating an account."
        primaryHref={playStoreUrl}
        primaryLabel="Download Free on Google Play"
      />

      <SectionWrapper>
        <div className="grid gap-10 lg:grid-cols-2 lg:items-center">
          <figure className="overflow-hidden rounded-md border border-slate-200 bg-black shadow-card dark:border-white/10">
            <div className="relative aspect-[4/3] min-h-[20rem]">
              <Image
                src="/images/hero-app-library.png"
                alt="Advent Study Hub Library screen shown on a phone."
                fill
                sizes="(max-width: 768px) 100vw, 50vw"
                className="object-cover object-[62%_center]"
                priority
              />
            </div>
            <figcaption className="bg-white px-4 py-3 text-sm font-semibold text-muted dark:bg-[#0f172a] dark:text-white/64">
              Library view: Bible, EGW books, devotionals, hymns, mission stories, and saved study work in one place.
            </figcaption>
          </figure>
          <div>
            <h2 className="font-display text-4xl font-bold text-ink">What is included</h2>
            <ul className="mt-6 space-y-3">
              {features.map((item) => (
                <li key={item} className="flex gap-3 rounded-md border border-slate-200 bg-white p-4">
                  <CheckCircle2 className="mt-0.5 h-5 w-5 flex-none text-crimson" aria-hidden />
                  <span className="font-semibold text-ink">{item}</span>
                </li>
              ))}
            </ul>
            <p className="mt-6 text-sm text-muted">System requirements: Android 6.0 or newer. App size may change by release and by the resources you download.</p>
            <p className="mt-3 text-sm text-muted">App version in the Android project: {appVersion}</p>
            <p className="mt-3 text-sm text-muted">Play Store URL: {playStoreUrl}</p>
          </div>
        </div>
      </SectionWrapper>

      <SectionWrapper tone="cream">
        <div className="grid gap-10 lg:grid-cols-[0.9fr_1.1fr] lg:items-center">
          <div className="rounded-md border border-slate-200 bg-white p-6 shadow-card">
            <div className="flex items-center gap-3">
              <QrCode className="h-6 w-6 text-crimson" aria-hidden />
              <h2 className="font-display text-3xl font-bold text-ink">Scan to install</h2>
            </div>
            <div className="mt-6 grid gap-6 sm:grid-cols-[auto_1fr] sm:items-center">
              <div className="w-fit rounded-md border border-slate-200 bg-white p-4">
                <Image
                  src="/images/play-store-qr.png"
                  alt="QR code linking to Advent Study Hub on Google Play."
                  width={210}
                  height={210}
                  sizes="210px"
                  className="h-[210px] w-[210px]"
                />
              </div>
              <div>
                <p className="leading-7 text-muted">
                  On a desktop? Scan this code with your Android phone to open the Google Play listing.
                </p>
                <div className="mt-5">
                  <AppStoreBadge label="Open Google Play" />
                </div>
              </div>
            </div>
          </div>

          <div>
            <div className="flex items-center gap-3 text-crimson">
              <Smartphone className="h-6 w-6" aria-hidden />
              <p className="text-sm font-extrabold uppercase tracking-[0.16em]">After install</p>
            </div>
            <h2 className="mt-4 font-display text-4xl font-bold text-ink">What to expect when you first open it</h2>
            <ol className="mt-6 space-y-3">
              {firstSteps.map((step, index) => (
                <li key={step} className="flex gap-4 rounded-md border border-slate-200 bg-white p-4 shadow-sm">
                  <span className="flex h-8 w-8 flex-none items-center justify-center rounded-full bg-crimson text-sm font-extrabold text-white">{index + 1}</span>
                  <span className="text-sm font-semibold leading-6 text-ink">{step}</span>
                </li>
              ))}
            </ol>
            <a href={`mailto:${supportEmail}?subject=iOS%20updates%20for%20Advent%20Study%20Hub`} className="mt-6 inline-flex items-center gap-2 text-sm font-bold text-crimson">
              <Mail className="h-4 w-4" aria-hidden />
              Using iPhone? Email us for update notices.
            </a>
          </div>
        </div>
      </SectionWrapper>
    </>
  )
}
