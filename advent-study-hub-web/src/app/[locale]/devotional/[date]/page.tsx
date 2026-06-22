import type { Metadata } from 'next'
import { DeepLinkButton } from '@/components/DeepLinkButton'
import { HeroSlider } from '@/components/HeroSlider'
import { ScriptureQuote } from '@/components/ScriptureQuote'
import { SectionWrapper } from '@/components/SectionWrapper'
import type { Locale } from '@/lib/i18n'
import { pageMetadata } from '@/lib/seo'

type DevotionalPageProps = {
  params: { locale: Locale; date: string }
}

export function generateMetadata({ params }: DevotionalPageProps): Metadata {
  return pageMetadata({
    title: `Daily Devotional ${params.date}`,
    description: 'Preview today’s devotional and continue reading in Advent Study Hub.',
    path: `/${params.locale}/devotional/${params.date}`
  })
}

export default function DevotionalPreviewPage({ params }: DevotionalPageProps) {
  const path = `/${params.locale}/devotional/${params.date}`

  return (
    <>
      <HeroSlider
        compact
        kicker="Daily Devotional"
        title={`Devotional for ${params.date}`}
        body="Open Advent Study Hub to continue daily devotional reading in the app."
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
