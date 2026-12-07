import { QueryClient, QueryClientProvider } from '@tanstack/react-query';
import { useTranslation } from 'react-i18next';
import { CheckCircle2, Clock3, Globe } from 'lucide-react';
import { EzLookLogo } from '@/components/brand/EzLookLogo';
import { Button } from '@/components/ui/button';
import { isSupabaseConfigured } from '@/lib/supabase';
import type { SupportedLanguage } from '@/lib/i18n';

const queryClient = new QueryClient({
  defaultOptions: {
    queries: {
      staleTime: 30_000,
      retry: 1,
    },
  },
});

const LANGUAGE_LABELS: Record<SupportedLanguage, string> = {
  en: 'English',
  si: 'සිංහල',
  ta: 'தமிழ்',
};

function FoundationShell() {
  const { t, i18n } = useTranslation();

  return (
    <div className="min-h-screen bg-background flex flex-col justify-between p-6 md:p-10">
      <header className="mx-auto flex w-full max-w-4xl items-center justify-between">
        <EzLookLogo className="h-12" />
        <div className="flex items-center gap-1.5 rounded-lg border bg-card p-1">
          <Globe className="ml-2 h-4 w-4 text-muted-foreground" />
          {(['en', 'si', 'ta'] as SupportedLanguage[]).map((lang) => (
            <Button
              key={lang}
              type="button"
              size="sm"
              variant={i18n.language === lang ? 'default' : 'ghost'}
              onClick={() => void i18n.changeLanguage(lang)}
            >
              {LANGUAGE_LABELS[lang]}
            </Button>
          ))}
        </div>
      </header>

      <main className="mx-auto my-12 w-full max-w-2xl rounded-xl border bg-card p-8 shadow-sm">
        <div className="space-y-4">
          <div className="inline-flex items-center gap-2 rounded-full border px-3 py-1 text-xs font-medium text-brand-navy">
            {isSupabaseConfigured ? (
              <>
                <CheckCircle2 className="h-3.5 w-3.5 text-brand-green" />
                <span>{t('common.configured')}</span>
              </>
            ) : (
              <>
                <Clock3 className="h-3.5 w-3.5 text-brand-blue" />
                <span>{t('common.pendingSetup')}</span>
              </>
            )}
          </div>
          <h1 className="text-2xl font-semibold tracking-tight text-brand-navy">
            {t('brand.name')} — {t('brand.tagline')}
          </h1>
          <p className="text-sm leading-relaxed text-muted-foreground">
            {t('common.phaseNotice')}
          </p>
        </div>
      </main>

      <footer className="mx-auto w-full max-w-4xl text-center text-xs text-muted-foreground">
        {t('brand.endorsement')}
      </footer>
    </div>
  );
}

export function App() {
  return (
    <QueryClientProvider client={queryClient}>
      <FoundationShell />
    </QueryClientProvider>
  );
}

export default App;
