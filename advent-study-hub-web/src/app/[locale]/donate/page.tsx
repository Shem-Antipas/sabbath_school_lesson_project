import type { Metadata } from 'next'
import { HeartHandshake, LockKeyhole, Repeat, Sparkles, type LucideIcon } from 'lucide-react'
import { HeroSlider } from '@/components/HeroSlider'
import { SectionWrapper } from '@/components/SectionWrapper'
import { ButtonLink } from '@/components/ui/button'
import { Card, CardContent } from '@/components/ui/card'
import type { Locale } from '@/lib/i18n'
import { pageMetadata, seoImages } from '@/lib/seo'
import { monthlyDonationUrl, oneTimeDonationUrl } from '@/lib/site'

type DonatePageProps = {
  params: { locale: Locale }
}

const impactItems: Array<{ title: string; body: string; icon: LucideIcon }> = [
  { title: 'App maintenance', body: 'Support ongoing fixes, updates, and compatibility work.', icon: Sparkles },
  { title: 'Study tools', body: 'Help improve reading, notes, downloads, and related study flows.', icon: HeartHandshake },
  { title: 'Secure giving', body: 'Donation checkout is handled through Paystack payment pages.', icon: LockKeyhole }
]

export function generateMetadata({ params }: DonatePageProps): Metadata {
  return pageMetadata({
    title: 'Donate',
    description: 'Support Advent Study Hub with a monthly gift or one-time contribution through Paystack to help maintain the Android app and study tools.',
    path: `/${params.locale}/donate`,
    image: seoImages.donate
  })
}

export default function DonatePage() {
  return (
    <>
      <HeroSlider
        kicker="Support the ministry"
        title="Help keep Advent Study Hub growing."
        body="Give monthly or once to support app maintenance, development, and ministry resources."
        primaryHref={monthlyDonationUrl}
        primaryLabel="Donate Monthly"
        secondaryHref={oneTimeDonationUrl}
        secondaryLabel="Give Once"
      />

      <SectionWrapper>
        <div className="mx-auto max-w-3xl text-center">
          <h2 className="font-display text-4xl font-bold text-ink">Partner with the work behind the app.</h2>
          <p className="mt-4 text-lg leading-8 text-muted">
            The Android app includes a Support the Ministry flow with monthly support and one-time gifts. The website opens the same secure Paystack donation pages.
          </p>
        </div>

        <div className="mt-12 grid gap-5 lg:grid-cols-2">
          <Card className="border-crimson/30 bg-white/95">
            <CardContent>
              <div className="flex items-start justify-between gap-4">
                <div className="flex h-12 w-12 items-center justify-center rounded-md bg-crimson text-white">
                  <Repeat className="h-6 w-6" aria-hidden />
                </div>
                <span className="rounded-full bg-crimson/10 px-3 py-1 text-xs font-extrabold text-crimson">Recommended</span>
              </div>
              <h3 className="mt-6 text-2xl font-extrabold text-ink">Monthly Support</h3>
              <p className="mt-3 leading-7 text-muted">Become a steady partner in keeping Advent Study Hub maintained and growing.</p>
              <ButtonLink href={monthlyDonationUrl} className="mt-7 w-full" target="_blank" rel="noreferrer">
                Donate Monthly
              </ButtonLink>
            </CardContent>
          </Card>

          <Card className="bg-white/95">
            <CardContent>
              <div className="flex h-12 w-12 items-center justify-center rounded-md bg-navy text-white">
                <HeartHandshake className="h-6 w-6" aria-hidden />
              </div>
              <h3 className="mt-6 text-2xl font-extrabold text-ink">One-Time Gift</h3>
              <p className="mt-3 leading-7 text-muted">Make a single contribution toward development and ministry costs.</p>
              <ButtonLink href={oneTimeDonationUrl} className="mt-7 w-full" target="_blank" rel="noreferrer">
                Donate Once
              </ButtonLink>
            </CardContent>
          </Card>
        </div>
      </SectionWrapper>

      <SectionWrapper tone="cream">
        <div className="grid gap-5 md:grid-cols-3">
          {impactItems.map(({ title, body, icon: Icon }) => (
            <Card key={title} className="bg-white/95">
              <CardContent>
                <Icon className="h-6 w-6 text-crimson" aria-hidden />
                <h3 className="mt-4 text-xl font-extrabold text-ink">{title}</h3>
                <p className="mt-3 text-sm leading-6 text-muted">{body}</p>
              </CardContent>
            </Card>
          ))}
        </div>
      </SectionWrapper>
    </>
  )
}
