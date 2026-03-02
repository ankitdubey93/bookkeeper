-- Migration 004: Ledger Lines (individual debit/credit lines per journal entry)
-- Depends on: 002_create_accounts.sql, 003_create_journal_entries.sql
--
-- Invariants enforced here (row-level):
--   1. A line carries EITHER a debit OR a credit — never both, never neither.
--   2. Both amount columns are non-negative.
--
-- The cross-row invariant (Σ debits = Σ credits per entry) is enforced
-- by the deferred trigger in 005_create_triggers.sql.

CREATE TABLE IF NOT EXISTS ledger_lines (
  id               UUID          PRIMARY KEY DEFAULT gen_random_uuid(),
  journal_entry_id UUID          NOT NULL
                     REFERENCES journal_entries(id) ON DELETE CASCADE,
  account_id       UUID          NOT NULL
                     REFERENCES accounts(id) ON DELETE RESTRICT,
  -- Use DECIMAL(19,4): 15 integer digits + 4 decimal places.
  -- Never FLOAT or plain NUMERIC without precision for monetary amounts.
  debit_amount     DECIMAL(19,4) NOT NULL DEFAULT 0.0000,
  credit_amount    DECIMAL(19,4) NOT NULL DEFAULT 0.0000,
  -- Optional per-line memo (supplements the entry-level description)
  description      TEXT,
  created_at       TIMESTAMPTZ   NOT NULL DEFAULT NOW(),

  -- Exactly one side must be non-zero
  CONSTRAINT chk_ll_exclusive_side CHECK (
    (debit_amount  > 0 AND credit_amount = 0) OR
    (credit_amount > 0 AND debit_amount  = 0)
  ),
  -- Amounts may not be negative
  CONSTRAINT chk_ll_positive_amounts CHECK (
    debit_amount  >= 0 AND
    credit_amount >= 0
  )
);

CREATE INDEX IF NOT EXISTS idx_ll_journal_entry ON ledger_lines (journal_entry_id);
CREATE INDEX IF NOT EXISTS idx_ll_account        ON ledger_lines (account_id);
CREATE INDEX IF NOT EXISTS idx_ll_entry_account  ON ledger_lines (journal_entry_id, account_id);
