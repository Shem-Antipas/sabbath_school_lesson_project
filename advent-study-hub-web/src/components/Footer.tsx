import Image from 'next/image'
import Link from 'next/link'
import type { Locale } from '@/lib/i18n'
import { AppStoreBadge } from './AppStoreBadge'

export function Footer({ locale }: { locale: Locale }) {
  const links = [
    ['Features', `/${locale}/features`],
    ['Download', `/${locale}/download`],
    ['Donate', `/${locale}/donate`],
    ['FAQ', `/${locale}/faq`],
    ['Support', `/${locale}/support`],
    ['Privacy', `/${locale}/privacy-policy`],
    ['Terms', `/${locale}/terms`]
  ] as const

  return (
    <footer className="border-t border-neutral-900 bg-black text-white">
      <div className="mx-auto grid max-w-6xl gap-8 px-4 py-12 sm:px-6 lg:grid-cols-[1.4fr_1fr] lg:px-8">
        <div>
          <div className="flex items-center gap-3">
            <Image src="/images/app-icon.png" alt="" width={42} height={42} className="rounded-md" />
            <div>
              <p className="font-extrabold text-white">Advent Study Hub</p>
              <p className="text-sm text-white/60">Built by Inkwell Creations.</p>
            </div>
          </div>
          <p className="mt-4 max-w-xl text-sm leading-6 text-white/64">
            Study Sabbath School lessons, read Scripture and EGW books, use devotionals and hymns, and keep your notes close on Android.
          </p>
          <div className="mt-6">
            <AppStoreBadge label="Get it on Google Play" />
          </div>
        </div>
        <nav className="grid grid-cols-2 gap-3 text-sm" aria-label="Footer navigation">
          {links.map(([label, href]) => (
            <Link key={href} href={href} className="font-semibold text-white/82 hover:text-white">
              {label}
            </Link>
          ))}
        </nav>
      </div>
      <div className="border-t border-white/10 px-4 py-5 text-center text-xs text-white/48">
        © {new Date().getFullYear()} Inkwell Creations. Sabbath School lesson content is provided through Adventech and General Conference Sabbath School resources.
      </div>
    </footer>
  )
}
