import type { Metadata } from 'next'
import { HeroSlider } from '@/components/HeroSlider'
import { SectionWrapper } from '@/components/SectionWrapper'
import type { Locale } from '@/lib/i18n'
import { pageMetadata } from '@/lib/seo'

type AboutPageProps = {
  params: { locale: Locale }
}

export function generateMetadata({ params }: AboutPageProps): Metadata {
  return pageMetadata({
    title: 'About',
    description: 'Learn why Inkwell Creations built Advent Study Hub for Sabbath School lessons, Bible reading, EGW books, devotionals, hymns, and notes.',
    path: `/${params.locale}/about`
  })
}

export default function AboutPage() {
  const timeline = [
    ['Foundation', 'An Android app for Sabbath School lessons and Bible study tools.'],
    ['Library growth', 'EGW books, devotionals, hymnal, and mission resources added.'],
    ['Community focus', 'Offline reading, saved notes, and practical mobile study became central.'],
    ['Website launch', 'Public support, privacy, download, and deep-link landing pages.']
  ]

  return (
    <>
      <HeroSlider
        compact
        kicker="About"
        title="Built for daily Adventist study."
        body="Advent Study Hub helps you keep trusted study resources close on your Android phone."
      />

      <SectionWrapper>
        <div className="grid gap-10 lg:grid-cols-[0.9fr_1.1fr]">
          <div>
            <h2 className="font-display text-4xl font-bold text-ink">Why we built this</h2>
            <p className="mt-4 text-lg leading-8 text-muted">
              Sabbath School study often happens in motion: on phones, in families, and in church groups. The app brings lessons, Bible reading, EGW books, devotionals, hymns, mission stories, highlights, reminders, and offline reading into one clear study hub.
            </p>
          </div>
          <div className="rounded-md border border-slate-200 bg-white p-6 shadow-card">
            <h3 className="text-xl font-bold text-ink">Inkwell Creations</h3>
            <p className="mt-3 leading-7 text-muted">
              Inkwell Creations builds practical, faith-centered digital products with a focus on clarity, accessibility, and everyday usefulness.
            </p>
          </div>
        </div>
      </SectionWrapper>

      <SectionWrapper tone="cream">
        <h2 className="font-display text-4xl font-bold text-ink">App history</h2>
        <div className="mt-8 grid gap-4 md:grid-cols-2">
          {timeline.map(([label, detail]) => (
            <div key={label} className="rounded-md border border-slate-200 bg-white p-5">
              <p className="text-sm font-bold uppercase tracking-[0.16em] text-crimson">{label}</p>
              <p className="mt-3 leading-7 text-muted">{detail}</p>
            </div>
          ))}
        </div>
      </SectionWrapper>

      <SectionWrapper>
        <div className="rounded-md border border-slate-200 bg-white p-6 shadow-card">
          <h2 className="font-display text-3xl font-bold text-ink">Attribution</h2>
          <p className="mt-4 leading-7 text-muted">
            Sabbath School lesson content is sourced from Adventech APIs. Other resources, including EGW and hymnal materials, remain subject to their respective source terms and attribution requirements.
          </p>
        </div>
      </SectionWrapper>
    </>
  )
}
