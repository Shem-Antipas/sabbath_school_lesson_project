'use client'

import Image from 'next/image'
import Link from 'next/link'
import { usePathname } from 'next/navigation'
import { Menu, X } from 'lucide-react'
import { useState } from 'react'
import type { Locale } from '@/lib/i18n'
import { cn } from '@/lib/utils'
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
  const pathname = usePathname()
  const links = [
    ['home', `/${locale}`],
    ['features', `/${locale}/features`],
    ['blog', `/${locale}/blog`],
    ['download', `/${locale}/download`],
    ['donate', `/${locale}/donate`],
    ['support', `/${locale}/support`]
  ] as const

  function isActive(href: string) {
    return href === `/${locale}` ? pathname === href : pathname === href || pathname.startsWith(`${href}/`)
  }

  return (
    <header className="sticky top-0 z-40 border-b border-slate-200 bg-white/95 backdrop-blur dark:border-white/10 dark:bg-black">
      <div className="mx-auto flex min-h-16 max-w-6xl items-center justify-between gap-4 px-4 sm:px-6 lg:px-8">
        <Link href={`/${locale}`} className="flex items-center gap-3">
          <Image src="/images/app-icon.png" alt="" width={38} height={38} className="rounded-md" priority />
          <span className="text-base font-extrabold text-navy dark:text-white">Advent Study Hub</span>
        </Link>

        <nav className="hidden items-center gap-5 lg:flex" aria-label="Primary navigation">
          {links.map(([key, href]) => {
            const active = isActive(href)
            return (
              <Link
                key={key}
                href={href}
                aria-current={active ? 'page' : undefined}
                className={cn(
                  'rounded-full px-3 py-2 text-sm font-semibold transition',
                  active
                    ? 'bg-crimson text-white shadow-sm dark:bg-white dark:text-black'
                    : 'text-ink hover:bg-cream hover:text-crimson dark:text-white/80 dark:hover:bg-white/10 dark:hover:text-white'
                )}
              >
                {messages.nav[key] ?? key}
              </Link>
            )
          })}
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
            {links.map(([key, href]) => {
              const active = isActive(href)
              return (
                <Link
                  key={key}
                  href={href}
                  aria-current={active ? 'page' : undefined}
                  className={cn(
                    'rounded-md px-3 py-2 text-sm font-semibold transition',
                    active
                      ? 'bg-crimson text-white dark:bg-white dark:text-black'
                      : 'text-ink hover:bg-cream dark:text-white dark:hover:bg-white/10'
                  )}
                  onClick={() => setOpen(false)}
                >
                  {messages.nav[key] ?? key}
                </Link>
              )
            })}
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
