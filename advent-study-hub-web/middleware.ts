import { NextRequest, NextResponse } from 'next/server'
import { defaultLocale, locales } from './src/lib/i18n'

const PUBLIC_FILE = /\.(.*)$/

function pickLocale(request: NextRequest) {
  const header = request.headers.get('accept-language') ?? ''

  if (header.toLowerCase().includes('sw')) {
    return 'sw'
  }

  return defaultLocale
}

export function middleware(request: NextRequest) {
  const { pathname } = request.nextUrl

  if (
    pathname.startsWith('/_next') ||
    pathname.startsWith('/api') ||
    pathname.startsWith('/.well-known') ||
    PUBLIC_FILE.test(pathname)
  ) {
    return NextResponse.next()
  }

  const hasLocale = locales.some(
    (locale) => pathname === `/${locale}` || pathname.startsWith(`/${locale}/`)
  )

  if (hasLocale) {
    return NextResponse.next()
  }

  const url = request.nextUrl.clone()
  url.pathname = `/${pickLocale(request)}${pathname === '/' ? '' : pathname}`
  return NextResponse.redirect(url)
}

export const config = {
  matcher: ['/((?!_next|.*\\..*).*)']
}
