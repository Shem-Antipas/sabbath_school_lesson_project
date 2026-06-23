import type { Metadata } from 'next'
import { BookOpen, CalendarDays } from 'lucide-react'
import { DeepLinkButton } from '@/components/DeepLinkButton'
import { HeroSlider } from '@/components/HeroSlider'
import { SectionWrapper } from '@/components/SectionWrapper'
import { getLessonPreview } from '@/lib/adventech'
import type { Locale } from '@/lib/i18n'
import { pageMetadata, seoImages } from '@/lib/seo'

type LessonPageProps = {
  params: { locale: Locale; quarter: string; week: string }
}

export const revalidate = 86400

export function generateMetadata({ params }: LessonPageProps): Metadata {
  return pageMetadata({
    title: `Sabbath School Lesson ${params.week}`,
    description: 'Preview this Sabbath School lesson, review the memory text, and open the full lesson in Advent Study Hub for Android.',
    path: `/${params.locale}/lessons/${params.quarter}/${params.week}`,
    image: seoImages.lesson
  })
}

export default async function LessonPreviewPage({ params }: LessonPageProps) {
  const lesson = await getLessonPreview(params.locale, params.quarter, params.week)
  const title = lesson?.title ?? lesson?.name ?? `Lesson ${params.week}`
  const memoryText = lesson?.memory_text ?? lesson?.memoryText
  const days = lesson?.days ?? []
  const path = `/${params.locale}/lessons/${params.quarter}/${params.week}`

  return (
    <>
      <HeroSlider
        kicker="Sabbath School Preview"
        title={title}
        body="Open the app for full reading and offline study."
      />

      <SectionWrapper>
        <div className="grid gap-8 lg:grid-cols-[1fr_0.8fr]">
          <article className="rounded-md border border-slate-200 bg-white p-6 shadow-card">
            <div className="flex items-center gap-3 text-crimson">
              <BookOpen className="h-5 w-5" aria-hidden />
              <p className="text-sm font-bold uppercase tracking-[0.16em]">Memory text</p>
            </div>
            <p className="mt-4 text-lg leading-8 text-muted">
              {memoryText ?? 'Memory text preview will appear here when Adventech returns lesson details for this route.'}
            </p>
            <div className="mt-6">
              <DeepLinkButton path={path} label="Read full lesson in the app" />
            </div>
          </article>

          <aside className="rounded-md border border-slate-200 bg-cream p-6">
            <div className="flex items-center gap-3 text-navy">
              <CalendarDays className="h-5 w-5" aria-hidden />
              <h2 className="font-bold text-ink">Daily readings</h2>
            </div>
            <div className="mt-5 space-y-3">
              {days.length > 0 ? (
                days.map((day, index) => (
                  <div key={`${day.date ?? index}-${day.title ?? day.name}`} className="rounded-md bg-white p-3 text-sm font-semibold text-ink">
                    {day.title ?? day.name ?? `Day ${index + 1}`}
                  </div>
                ))
              ) : (
                ['Sunday', 'Monday', 'Tuesday', 'Wednesday', 'Thursday', 'Friday', 'Sabbath'].map((day) => (
                  <div key={day} className="rounded-md bg-white p-3 text-sm font-semibold text-ink">
                    {day}
                  </div>
                ))
              )}
            </div>
          </aside>
        </div>
      </SectionWrapper>
    </>
  )
}
