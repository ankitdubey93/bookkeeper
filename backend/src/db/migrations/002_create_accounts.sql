-- Migration 002: Chart of Accounts
-- Depends on: 001_create_enums.sql

CREATE TABLE IF NOT EXISTS accounts (
  id             UUID          PRIMARY KEY DEFAULT gen_random_uuid(),
  code           VARCHAR(20)   NOT NULL,
  name           VARCHAR(100)  NOT NULL,
  type           account_type  NOT NULL,
  -- Stored explicitly for query performance; always derivable from type.
  -- ASSET/EXPENSE → DEBIT-normal; LIABILITY/EQUITY/REVENUE → CREDIT-normal.
  normal_balance normal_balance NOT NULL,
  parent_id      UUID          REFERENCES accounts(id) ON DELETE RESTRICT,
  description    TEXT,
  is_active      BOOLEAN       NOT NULL DEFAULT TRUE,
  created_at     TIMESTAMPTZ   NOT NULL DEFAULT NOW(),
  updated_at     TIMESTAMPTZ   NOT NULL DEFAULT NOW(),

  CONSTRAINT uq_accounts_code UNIQUE (code),
  CONSTRAINT chk_accounts_normal_balance CHECK (
    (type IN ('ASSET', 'EXPENSE')              AND normal_balance = 'DEBIT')  OR
    (type IN ('LIABILITY', 'EQUITY', 'REVENUE') AND normal_balance = 'CREDIT')
  )
);

CREATE INDEX IF NOT EXISTS idx_accounts_type     ON accounts (type);
CREATE INDEX IF NOT EXISTS idx_accounts_parent   ON accounts (parent_id);
CREATE INDEX IF NOT EXISTS idx_accounts_code     ON accounts (code);
CREATE INDEX IF NOT EXISTS idx_accounts_active   ON accounts (is_active);
