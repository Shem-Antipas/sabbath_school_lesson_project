import type { Metadata } from 'next'
import { DeepLinkButton } from '@/components/DeepLinkButton'
import { HeroSlider } from '@/components/HeroSlider'
import { ScriptureQuote } from '@/components/ScriptureQuote'
import { SectionWrapper } from '@/components/SectionWrapper'
import type { Locale } from '@/lib/i18n'
import { pageMetadata, seoImages } from '@/lib/seo'

type DevotionalPageProps = {
  params: { locale: Locale; date: string }
}

export function generateMetadata({ params }: DevotionalPageProps): Metadata {
  return pageMetadata({
    title: `Daily Devotional ${params.date}`,
    description: 'Preview today’s devotional and continue reading the full devotional experience in the Advent Study Hub Android app.',
    path: `/${params.locale}/devotional/${params.date}`,
    image: seoImages.devotional
  })
}

export default function DevotionalPreviewPage({ params }: DevotionalPageProps) {
  const path = `/${params.locale}/devotional/${params.date}`

  return (
    <>
      <HeroSlider
        kicker="Daily Devotional"
        title={`Devotional for ${params.date}`}
        body="Continue reading in the Android app."
      />

      <SectionWrapper>
        <div className="mx-auto max-w-3xl rounded-md border border-slate-200 bg-white p-6 shadow-card">
          <ScriptureQuote quote="Thy word is a lamp unto my feet, and a light unto my path." cite="Psalm 119:105" />
          <div className="mt-8 flex justify-center">
            <DeepLinkButton path={path} label="Continue reading in Advent Study Hub" />
          </div>
          <p className="mt-8 text-center leading-7 text-muted">
            This preview points readers back to the Android app for the full devotional experience.
          </p>
        </div>
      </SectionWrapper>
    </>
  )
}
