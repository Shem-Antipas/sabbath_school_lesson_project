'use client'

import Image from 'next/image'
import Link from 'next/link'
import { Menu, X } from 'lucide-react'
import { useState } from 'react'
import type { Locale } from '@/lib/i18n'
import { AppStoreBadge } from './AppStoreBadge'
import { ThemeToggle } from './ThemeToggle'

type HeaderProps = {
  locale: Locale
  messages: {
    nav: Record<string, string>
  }
}

export function Header({ locale, messages }: HeaderProps) {
  const [open, setOpen] = useState(false)
  const links = [
    ['home', `/${locale}`],
    ['features', `/${locale}/features`],
    ['blog', `/${locale}/blog`],
    ['download', `/${locale}/download`],
    ['support', `/${locale}/support`]
  ] as const

  return (
    <header className="sticky top-0 z-40 border-b border-slate-200 bg-white/95 backdrop-blur dark:border-white/10 dark:bg-black/92">
      <div className="mx-auto flex min-h-16 max-w-6xl items-center justify-between gap-4 px-4 sm:px-6 lg:px-8">
        <Link href={`/${locale}`} className="flex items-center gap-3">
          <Image src="/images/app-icon.png" alt="" width={38} height={38} className="rounded-md" priority />
          <span className="text-base font-extrabold text-navy dark:text-white">Advent Study Hub</span>
        </Link>

        <nav className="hidden items-center gap-6 lg:flex" aria-label="Primary navigation">
          {links.map(([key, href]) => (
            <Link key={key} href={href} className="text-sm font-semibold text-ink hover:text-crimson dark:text-white/82 dark:hover:text-white">
              {messages.nav[key] ?? key}
            </Link>
          ))}
        </nav>

        <div className="hidden items-center gap-3 lg:flex">
          <ThemeToggle />
          <AppStoreBadge label="Download" className="min-h-10 px-4 py-2" />
        </div>

        <button
          type="button"
          className="inline-flex h-10 w-10 items-center justify-center rounded-md border border-slate-200 text-ink dark:border-white/15 dark:text-white lg:hidden"
          aria-label="Toggle menu"
          aria-expanded={open}
          onClick={() => setOpen((value) => !value)}
        >
          {open ? <X className="h-5 w-5" aria-hidden /> : <Menu className="h-5 w-5" aria-hidden />}
        </button>
      </div>

      {open ? (
        <div className="border-t border-slate-200 bg-white px-4 py-4 dark:border-white/10 dark:bg-black lg:hidden">
          <nav className="mx-auto flex max-w-6xl flex-col gap-3" aria-label="Mobile navigation">
            {links.map(([key, href]) => (
              <Link
                key={key}
                href={href}
                className="rounded-md px-2 py-2 text-sm font-semibold text-ink hover:bg-cream dark:text-white dark:hover:bg-white/10"
                onClick={() => setOpen(false)}
              >
                {messages.nav[key] ?? key}
              </Link>
            ))}
            <div className="flex items-center gap-3 pt-2">
              <ThemeToggle />
              <AppStoreBadge label="Download" className="min-h-10 px-4 py-2" />
            </div>
          </nav>
        </div>
      ) : null}
    </header>
  )
}
