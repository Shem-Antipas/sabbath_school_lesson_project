import { Download } from 'lucide-react'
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
      <Download className="h-4 w-4" aria-hidden />
      <span>{label}</span>
    </ButtonLink>
  )
}
