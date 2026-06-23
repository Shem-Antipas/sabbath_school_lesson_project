'use client'

import { useMemo } from 'react'
import { Smartphone } from 'lucide-react'
import { appPackageName, playStoreUrl, siteUrl } from '@/lib/site'

type DeepLinkButtonProps = {
  path: string
  label: string
}

export function DeepLinkButton({ path, label }: DeepLinkButtonProps) {
  const href = useMemo(() => {
    const host = siteUrl.replace(/^https?:\/\//, '')
    return `intent://${host}${path}#Intent;scheme=https;package=${appPackageName};S.browser_fallback_url=${encodeURIComponent(
      playStoreUrl
    )};end`
  }, [path])

  return (
    <a
      href={href}
      data-fallback={playStoreUrl}
      className="inline-flex min-h-12 items-center justify-center gap-2 rounded-md bg-crimson px-5 py-3 text-sm font-semibold text-white shadow-card transition hover:bg-[#7f1726]"
      onClick={(event) => {
        const isAndroid = /Android/i.test(navigator.userAgent)
        if (!isAndroid) {
          event.preventDefault()
          window.location.href = playStoreUrl
        }
      }}
    >
      <Smartphone className="h-4 w-4" aria-hidden />
      <span>{label}</span>
    </a>
  )
}
