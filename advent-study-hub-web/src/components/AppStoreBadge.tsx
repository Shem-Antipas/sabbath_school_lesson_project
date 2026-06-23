import { playStoreUrl } from '@/lib/site'
import { ButtonLink } from '@/components/ui/button'

type AppStoreBadgeProps = {
  label?: string
  className?: string
}

export function AppStoreBadge({ label = 'Download Free on Google Play', className = '' }: AppStoreBadgeProps) {
  return (
    <ButtonLink
      href={playStoreUrl}
      className={className}
    >
      <GooglePlayIcon className="h-5 w-5" />
      <span>{label}</span>
    </ButtonLink>
  )
}

function GooglePlayIcon({ className }: { className?: string }) {
  return (
    <svg viewBox="0 0 24 24" className={className} aria-hidden="true" focusable="false">
      <path d="M4.4 3.5c-.3.3-.4.7-.4 1.2v14.6c0 .5.2.9.5 1.2l8.1-8.5-8.2-8.5Z" fill="#34A853" />
      <path d="m12.6 12 2.8-2.9L5.8 3.8c-.4-.2-.8-.3-1.1-.1l7.9 8.3Z" fill="#FBBC04" />
      <path d="m12.6 12-8 8.3c.3.2.7.1 1.1-.1l9.7-5.4-2.8-2.8Z" fill="#4285F4" />
      <path d="m15.4 9.1-2.8 2.9 2.8 2.8 3.6-2c1.3-.7 1.3-1.9 0-2.6l-3.6-2.1Z" fill="#EA4335" />
    </svg>
  )
}
