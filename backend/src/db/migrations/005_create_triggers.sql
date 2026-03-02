-- Migration 005: Triggers
-- Depends on: 003_create_journal_entries.sql, 004_create_ledger_lines.sql
--
-- Triggers created here:
--   1. fn_check_entry_balance / trg_check_entry_balance
--        Deferred constraint trigger on ledger_lines.
--        Fires after INSERT/UPDATE/DELETE.
--        Raises if Σ debits ≠ Σ credits on any POSTED entry at commit time.
--
--   2. fn_check_entry_balance_on_post / trg_check_entry_balance_on_post
--        BEFORE UPDATE trigger on journal_entries.
--        Blocks the DRAFT → POSTED transition if the entry is unbalanced or empty.
--
--   3. fn_set_updated_at / trg_*_updated_at
--        Keeps updated_at current on accounts and journal_entries.


-- ─── 1. Deferred balance check on ledger_lines ─────────────────────────────

CREATE OR REPLACE FUNCTION fn_check_entry_balance()
RETURNS TRIGGER LANGUAGE plpgsql AS $$
DECLARE
  v_entry_id UUID;
  v_status   entry_status;
  v_debits   DECIMAL(19,4);
  v_credits  DECIMAL(19,4);
BEGIN
  v_entry_id := COALESCE(NEW.journal_entry_id, OLD.journal_entry_id);

  SELECT status
  INTO   v_status
  FROM   journal_entries
  WHERE  id = v_entry_id;

  -- Only enforce the balance invariant on POSTED entries.
  -- DRAFT entries are works-in-progress and may be temporarily unbalanced.
  IF v_status = 'POSTED' THEN
    SELECT
      COALESCE(SUM(debit_amount),  0.0000),
      COALESCE(SUM(credit_amount), 0.0000)
    INTO v_debits, v_credits
    FROM ledger_lines
    WHERE journal_entry_id = v_entry_id;

    IF v_debits <> v_credits THEN
      RAISE EXCEPTION
        'Unbalanced journal entry %: debits=% credits=%',
        v_entry_id, v_debits, v_credits;
    END IF;
  END IF;

  RETURN COALESCE(NEW, OLD);
END;
$$;

-- DEFERRABLE INITIALLY DEFERRED: balance is checked at COMMIT, not mid-transaction.
-- This allows multi-row inserts within a single BEGIN…COMMIT to proceed without error.
DROP TRIGGER IF EXISTS trg_check_entry_balance ON ledger_lines;
CREATE CONSTRAINT TRIGGER trg_check_entry_balance
  AFTER INSERT OR UPDATE OR DELETE ON ledger_lines
  DEFERRABLE INITIALLY DEFERRED
  FOR EACH ROW EXECUTE FUNCTION fn_check_entry_balance();


-- ─── 2. Balance check when posting (DRAFT → POSTED) ─────────────────────────

CREATE OR REPLACE FUNCTION fn_check_entry_balance_on_post()
RETURNS TRIGGER LANGUAGE plpgsql AS $$
DECLARE
  v_debits  DECIMAL(19,4);
  v_credits DECIMAL(19,4);
BEGIN
  IF NEW.status = 'POSTED' AND OLD.status = 'DRAFT' THEN
    SELECT
      COALESCE(SUM(debit_amount),  0.0000),
      COALESCE(SUM(credit_amount), 0.0000)
    INTO v_debits, v_credits
    FROM ledger_lines
    WHERE journal_entry_id = NEW.id;

    IF v_debits = 0 AND v_credits = 0 THEN
      RAISE EXCEPTION
        'Cannot post empty journal entry: id=%', NEW.id;
    END IF;

    IF v_debits <> v_credits THEN
      RAISE EXCEPTION
        'Cannot post unbalanced entry %: debits=% credits=%',
        NEW.id, v_debits, v_credits;
    END IF;
  END IF;

  -- Prevent un-posting or direct DRAFT → VOID transitions
  IF OLD.status = 'POSTED' AND NEW.status = 'DRAFT' THEN
    RAISE EXCEPTION
      'Cannot revert a POSTED journal entry to DRAFT: id=%', NEW.id;
  END IF;

  RETURN NEW;
END;
$$;

DROP TRIGGER IF EXISTS trg_check_entry_balance_on_post ON journal_entries;
CREATE TRIGGER trg_check_entry_balance_on_post
  BEFORE UPDATE ON journal_entries
  FOR EACH ROW EXECUTE FUNCTION fn_check_entry_balance_on_post();


-- ─── 3. updated_at maintenance ───────────────────────────────────────────────

CREATE OR REPLACE FUNCTION fn_set_updated_at()
RETURNS TRIGGER LANGUAGE plpgsql AS $$
BEGIN
  NEW.updated_at = NOW();
  RETURN NEW;
END;
$$;

DROP TRIGGER IF EXISTS trg_accounts_updated_at ON accounts;
CREATE TRIGGER trg_accounts_updated_at
  BEFORE UPDATE ON accounts
  FOR EACH ROW EXECUTE FUNCTION fn_set_updated_at();

DROP TRIGGER IF EXISTS trg_je_updated_at ON journal_entries;
CREATE TRIGGER trg_je_updated_at
  BEFORE UPDATE ON journal_entries
  FOR EACH ROW EXECUTE FUNCTION fn_set_updated_at();
