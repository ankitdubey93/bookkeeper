-- Migration 003: Journal Entries (transaction headers)
-- Depends on: 001_create_enums.sql

CREATE TABLE IF NOT EXISTS journal_entries (
  id          UUID         PRIMARY KEY DEFAULT gen_random_uuid(),
  entry_date  DATE         NOT NULL,
  -- External reference: invoice number, check number, PO, receipt ID, etc.
  reference   VARCHAR(50),
  description TEXT         NOT NULL,
  status      entry_status NOT NULL DEFAULT 'DRAFT',
  -- Optional: who created this entry (user ID or name)
  created_by  VARCHAR(100),
  created_at  TIMESTAMPTZ  NOT NULL DEFAULT NOW(),
  updated_at  TIMESTAMPTZ  NOT NULL DEFAULT NOW()
);

CREATE INDEX IF NOT EXISTS idx_je_entry_date ON journal_entries (entry_date);
CREATE INDEX IF NOT EXISTS idx_je_status     ON journal_entries (status);
CREATE INDEX IF NOT EXISTS idx_je_reference  ON journal_entries (reference) WHERE reference IS NOT NULL;
