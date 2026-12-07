import i18n from 'i18next';
import { initReactI18next } from 'react-i18next';
import enCommon from '@/locales/en/common.json';
import siCommon from '@/locales/si/common.json';
import taCommon from '@/locales/ta/common.json';

export const SUPPORTED_LANGUAGES = ['en', 'si', 'ta'] as const;
export type SupportedLanguage = (typeof SUPPORTED_LANGUAGES)[number];

void i18n.use(initReactI18next).init({
  resources: {
    en: { common: enCommon },
    si: { common: siCommon },
    ta: { common: taCommon },
  },
  lng: 'en',
  fallbackLng: 'en',
  defaultNS: 'common',
  interpolation: {
    escapeValue: false,
  },
});

export default i18n;
