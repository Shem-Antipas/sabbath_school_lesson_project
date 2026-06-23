import type { Metadata } from 'next'
import Image from 'next/image'
import { CheckCircle2 } from 'lucide-react'
import { HeroSlider } from '@/components/HeroSlider'
import { SectionWrapper } from '@/components/SectionWrapper'
import { playStoreUrl } from '@/lib/site'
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
          <div className="overflow-hidden rounded-md border border-slate-200 bg-black shadow-card dark:border-white/10">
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
          </div>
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
            <p className="mt-3 text-sm text-muted">Play Store URL: {playStoreUrl}</p>
          </div>
        </div>
      </SectionWrapper>
    </>
  )
}
