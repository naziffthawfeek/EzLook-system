import { cn } from '@/lib/utils';

interface EzLookLogoProps {
  className?: string;
}

/** Renders the official EzLook brand mark (a product of BEONZ Technologies). */
export function EzLookLogo({ className }: EzLookLogoProps) {
  return (
    <img
      src="/assets/ezlook-logo.png"
      alt="EzLook — Smart Retail Management Platform, A product of BEONZ Technologies"
      className={cn('h-12 w-auto select-none object-contain', className)}
    />
  );
}
