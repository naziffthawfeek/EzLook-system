import fs from 'node:fs';
import path from 'node:path';
import { describe, expect, it } from 'vitest';

const MIGRATIONS_DIR = path.resolve(process.cwd(), 'supabase/migrations');

function readAllMigrations(): { name: string; sql: string }[] {
  const files = fs
    .readdirSync(MIGRATIONS_DIR)
    .filter((file) => file.endsWith('.sql'))
    .sort();
  return files.map((name) => ({
    name,
    sql: fs.readFileSync(path.join(MIGRATIONS_DIR, name), 'utf8'),
  }));
}

describe('Phase 2 database schema invariants', () => {
  const migrations = readAllMigrations();
  const combinedSql = migrations.map((m) => m.sql).join('\n');

  it('includes all 7 ordered migration files', () => {
    expect(migrations.map((m) => m.name)).toEqual([
      '202612070001_extensions_and_types.sql',
      '202612070002_business_and_subscriptions.sql',
      '202612070003_catalog_and_inventory.sql',
      '202612070004_sales_returns_expenses_audit.sql',
      '202612070005_rls_and_security_helpers.sql',
      '202612070006_transactional_rpcs.sql',
      '202612070007_storage_and_seed.sql',
    ]);
  });

  it('enables Row Level Security on every public table created', () => {
    const tableMatches = [...combinedSql.matchAll(/CREATE TABLE public\.([a-z0-9_]+)/g)].map(
      (m) => m[1],
    );
    expect(tableMatches.length).toBe(40);

    for (const table of tableMatches) {
      expect(combinedSql).toContain(`ALTER TABLE public.${table} ENABLE ROW LEVEL SECURITY;`);
    }
  });

  it('never uses floating-point types for monetary or stock columns', () => {
    expect(combinedSql).not.toMatch(/\b(float4|float8|double precision|real)\b/i);
  });

  it('enforces immutability triggers on ledgers, sale items, invoices, and audit logs', () => {
    for (const table of [
      'stock_movements',
      'sale_items',
      'sale_payments',
      'invoices',
      'audit_logs',
    ]) {
      expect(combinedSql).toContain(`ON public.${table}`);
      expect(combinedSql).toContain('prevent_ledger_mutation()');
    }
  });

  it('implements FEFO ordering, row locking, and idempotency in complete_sale', () => {
    expect(combinedSql).toContain('client_idempotency_key');
    expect(combinedSql).toContain('FOR UPDATE');
    expect(combinedSql).toContain('ORDER BY sb.expiry_date ASC NULLS LAST, sb.received_at ASC');
  });

  it('keeps export_jobs writable and records readable even after subscription expiry', () => {
    expect(combinedSql).toContain(
      'CREATE POLICY "export_jobs_insert" ON public.export_jobs FOR INSERT TO authenticated WITH CHECK (public.is_business_member(business_id) AND requested_by = auth.uid());',
    );
  });
});
