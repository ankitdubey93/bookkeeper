-- Migration 001: Domain enums
-- Run once; idempotent via IF NOT EXISTS.

DO $$ BEGIN
  CREATE TYPE account_type AS ENUM (
    'ASSET',      -- normal balance: DEBIT  (cash, receivables, inventory, equipment)
    'LIABILITY',  -- normal balance: CREDIT (payables, loans)
    'EQUITY',     -- normal balance: CREDIT (owner equity, retained earnings)
    'REVENUE',    -- normal balance: CREDIT (sales, service income)
    'EXPENSE'     -- normal balance: DEBIT  (rent, wages, utilities)
  );
EXCEPTION WHEN duplicate_object THEN NULL;
END $$;

DO $$ BEGIN
  CREATE TYPE normal_balance AS ENUM (
    'DEBIT',
    'CREDIT'
  );
EXCEPTION WHEN duplicate_object THEN NULL;
END $$;

DO $$ BEGIN
  CREATE TYPE entry_status AS ENUM (
    'DRAFT',   -- work-in-progress; lines may be edited freely
    'POSTED',  -- immutable; Σ debits = Σ credits guaranteed
    'VOID'     -- reversed; a compensating entry exists
  );
EXCEPTION WHEN duplicate_object THEN NULL;
END $$;
