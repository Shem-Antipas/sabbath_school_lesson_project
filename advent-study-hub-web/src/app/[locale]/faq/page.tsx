import type { Metadata } from 'next'
import { HeroSlider } from '@/components/HeroSlider'
import { SectionWrapper } from '@/components/SectionWrapper'
import { faqs } from '@/content/faqs'
import type { Locale } from '@/lib/i18n'
import { pageMetadata } from '@/lib/seo'

type FaqPageProps = {
  params: { locale: Locale }
}

export function generateMetadata({ params }: FaqPageProps): Metadata {
  return pageMetadata({
    title: 'FAQ',
    description: 'Answers about offline access, app language support, Firebase sign-in, notifications, data usage, and content sources.',
    path: `/${params.locale}/faq`
  })
}

export default function FaqPage() {
  return (
    <>
      <HeroSlider compact kicker="FAQ" title="Common questions" body="Quick answers about offline reading, languages, sign-in, notifications, content sources, and data use." />
      <SectionWrapper>
        <div className="mx-auto max-w-3xl">
        <div className="mt-10 space-y-4">
          {faqs.map(([question, answer]) => (
            <div key={question} className="rounded-md border border-slate-200 bg-white p-5 shadow-card">
              <h2 className="text-lg font-bold text-ink dark:text-white">{question}</h2>
              <p className="mt-2 leading-7 text-muted dark:text-white/64">{answer}</p>
            </div>
          ))}
        </div>
      </div>
      </SectionWrapper>
    </>
  )
}
