import Image from 'next/image'
import Link from 'next/link'
import type { LucideIcon } from 'lucide-react'
import { ArrowRight } from 'lucide-react'
import type { Locale } from '@/lib/i18n'
import { Badge } from '@/components/ui/badge'
import { Card, CardContent } from '@/components/ui/card'

type FeatureCardProps = {
  locale: Locale
  slug: string
  title: string
  summary: string
  accent: string
  image: string
  icon: LucideIcon
}

export function FeatureCard({ locale, slug, title, summary, accent, image, icon: Icon }: FeatureCardProps) {
  return (
    <Link
      href={`/${locale}/features/${slug}`}
      className="group block h-full"
    >
      <Card className="h-full overflow-hidden transition duration-300 hover:-translate-y-1 hover:border-slate-300 hover:shadow-2xl">
        <div className="relative h-44 overflow-hidden">
          <Image
            src={image}
            alt=""
            fill
            sizes="(min-width: 1024px) 33vw, (min-width: 640px) 50vw, 100vw"
            className="object-cover transition duration-500 group-hover:scale-105"
          />
          <div className="absolute inset-0 bg-gradient-to-t from-ink/70 via-ink/10 to-transparent" />
          <span
            className="absolute left-4 top-4 flex h-11 w-11 items-center justify-center rounded-md text-white shadow-lg"
            style={{ backgroundColor: accent }}
          >
            <Icon className="h-5 w-5" aria-hidden />
          </span>
        </div>
        <CardContent className="flex min-h-56 flex-col">
          <Badge variant="secondary" className="w-fit">
            Included in the app
          </Badge>
          <h3 className="mt-4 text-xl font-bold text-ink">{title}</h3>
          <p className="mt-2 text-sm leading-6 text-muted">{summary}</p>
          <span className="mt-auto inline-flex items-center gap-2 pt-5 text-sm font-semibold text-crimson">
            Learn more <ArrowRight className="h-4 w-4 transition group-hover:translate-x-1" aria-hidden />
          </span>
        </CardContent>
      </Card>
    </Link>
  )
}
