import { describe, expect, it } from 'vitest';
import i18n from '@/lib/i18n';

describe('EzLook foundation', () => {
  it('loads English, Sinhala, and Tamil translation resources', () => {
    expect(i18n.t('brand.name', { lng: 'en' })).toBe('EzLook');
    expect(i18n.t('brand.endorsement', { lng: 'si' })).toContain('BEONZ Technologies');
    expect(i18n.t('brand.endorsement', { lng: 'ta' })).toContain('BEONZ Technologies');
  });
});
