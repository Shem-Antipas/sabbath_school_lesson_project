import type { Metadata } from 'next'
import { Mail } from 'lucide-react'
import { HeroSlider } from '@/components/HeroSlider'
import { SectionWrapper } from '@/components/SectionWrapper'
import type { Locale } from '@/lib/i18n'
import { pageMetadata, seoImages } from '@/lib/seo'

type SupportPageProps = {
  params: { locale: Locale }
}

export function generateMetadata({ params }: SupportPageProps): Metadata {
  return pageMetadata({
    title: 'Support',
    description: 'Get support for Advent Study Hub, send app questions, report reproducible issues, or contact the team about content concerns.',
    path: `/${params.locale}/support`,
    image: seoImages.support
  })
}

export default function SupportPage() {
  const supportEmail = 'antipasshem@gmail.com'
  const formAction = process.env.NEXT_PUBLIC_FORMSPREE_ENDPOINT || `mailto:${supportEmail}`

  return (
    <>
      <HeroSlider
        kicker="Support"
        title="Need help?"
        body="Send app questions, bug reports, or content concerns."
      />

      <SectionWrapper>
        <div className="grid gap-10 lg:grid-cols-[1fr_0.8fr]">
          <form action={formAction} method="post" className="rounded-md border border-slate-200 bg-white p-6 shadow-card">
            <div className="grid gap-5">
              <label className="grid gap-2 text-sm font-semibold text-ink">
                Name
                <input name="name" className="min-h-12 rounded-md border border-slate-300 px-3 text-base font-normal" required />
              </label>
              <label className="grid gap-2 text-sm font-semibold text-ink">
                Email
                <input name="email" type="email" className="min-h-12 rounded-md border border-slate-300 px-3 text-base font-normal" required />
              </label>
              <label className="grid gap-2 text-sm font-semibold text-ink">
                Message
                <textarea name="message" rows={7} className="rounded-md border border-slate-300 px-3 py-3 text-base font-normal" required />
              </label>
              <button type="submit" className="min-h-12 rounded-md bg-crimson px-5 py-3 text-sm font-semibold text-white hover:bg-[#7f1726]">
                Send support request
              </button>
            </div>
          </form>

          <div className="space-y-4">
            <a href={`mailto:${supportEmail}`} className="flex gap-3 rounded-md border border-slate-200 bg-white p-5 shadow-card">
              <Mail className="h-5 w-5 flex-none text-crimson" aria-hidden />
              <span>
                <span className="block font-bold text-ink">Email support</span>
                <span className="text-sm text-muted">{supportEmail}</span>
              </span>
            </a>
          </div>
        </div>
      </SectionWrapper>
    </>
  )
}
