# Bookkeeper — Professional Double-Entry Bookkeeping Application

## Project Overview

A full-stack bookkeeping application that implements **double-entry accounting** principles.
Every financial transaction records equal debits and credits across two or more accounts.
The system manages a Chart of Accounts, Journal Entries (transaction headers), and Ledger Lines
(individual debit/credit lines per transaction).

**Core accounting identity enforced at all times:** `Σ Debits = Σ Credits` per journal entry.

---

## Tech Stack

| Layer     | Technology                          |
|-----------|-------------------------------------|
| Backend   | Node.js · Express · TypeScript      |
| Database  | PostgreSQL (via `pg` driver)        |
| Frontend  | React · Vite · TypeScript           |
| Styling   | TailwindCSS                         |
| Testing   | Vitest (frontend) · Jest (backend)  |

---

## Monorepo File Structure

```
bookkeeper/
├── CLAUDE.md
├── package.json                    # root workspace (npm workspaces)
├── .env.example
├── docker-compose.yml
│
├── backend/
│   ├── package.json
│   ├── tsconfig.json
│   └── src/
│       ├── index.ts                # HTTP server entry point
│       ├── app.ts                  # Express app factory (no listen call)
│       ├── config/
│       │   ├── env.ts              # zod-validated env vars
│       │   └── database.ts         # pg Pool configuration
│       ├── db/
│       │   ├── pool.ts             # singleton Pool export
│       │   ├── migrate.ts          # reads & runs /migrations in order
│       │   ├── migrations/
│       │   │   ├── 001_create_enums.sql
│       │   │   ├── 002_create_accounts.sql
│       │   │   ├── 003_create_journal_entries.sql
│       │   │   ├── 004_create_ledger_lines.sql
│       │   │   └── 005_create_triggers.sql
│       │   └── seeds/
│       │       └── chart_of_accounts.sql
│       ├── modules/
│       │   ├── accounts/
│       │   │   ├── account.model.ts
│       │   │   ├── account.repository.ts
│       │   │   ├── account.service.ts
│       │   │   ├── account.controller.ts
│       │   │   └── account.routes.ts
│       │   ├── journal/
│       │   │   ├── journal.model.ts
│       │   │   ├── journal.repository.ts   # owns DB transactions
│       │   │   ├── journal.service.ts
│       │   │   ├── journal.controller.ts
│       │   │   └── journal.routes.ts
│       │   └── ledger/
│       │       ├── ledger.model.ts
│       │       ├── ledger.repository.ts
│       │       ├── ledger.service.ts
│       │       ├── ledger.controller.ts
│       │       └── ledger.routes.ts
│       ├── middleware/
│       │   ├── errorHandler.ts     # centralized Express error handler
│       │   ├── validateRequest.ts  # zod schema validation middleware
│       │   └── asyncHandler.ts     # wraps async controllers
│       └── types/
│           ├── account.types.ts
│           ├── journal.types.ts
│           └── ledger.types.ts
│
└── frontend/
    ├── package.json
    ├── tsconfig.json
    ├── vite.config.ts
    ├── tailwind.config.ts
    ├── index.html
    └── src/
        ├── main.tsx
        ├── App.tsx
        ├── api/
        │   ├── client.ts           # base fetch/axios instance
        │   ├── accounts.ts
        │   ├── journal.ts
        │   └── ledger.ts
        ├── components/
        │   ├── ui/                 # reusable primitives
        │   │   ├── Button.tsx
        │   │   ├── Input.tsx
        │   │   ├── Table.tsx
        │   │   ├── Modal.tsx
        │   │   └── Badge.tsx
        │   ├── accounts/
        │   │   ├── AccountList.tsx
        │   │   ├── AccountForm.tsx
        │   │   └── AccountTypeTag.tsx
        │   ├── journal/
        │   │   ├── JournalEntryForm.tsx  # dynamic debit/credit line editor
        │   │   ├── JournalEntryList.tsx
        │   │   ├── LedgerLineRow.tsx
        │   │   └── BalanceIndicator.tsx  # live Σ debit vs Σ credit delta
        │   └── ledger/
        │       ├── GeneralLedger.tsx
        │       └── LedgerAccount.tsx     # T-account view per account
        ├── pages/
        │   ├── Dashboard.tsx
        │   ├── Accounts.tsx
        │   ├── JournalEntries.tsx
        │   └── Ledger.tsx
        ├── hooks/
        │   ├── useAccounts.ts
        │   ├── useJournalEntries.ts
        │   └── useLedger.ts
        └── types/
            ├── account.types.ts
            ├── journal.types.ts
            └── ledger.types.ts
```

---

## Database Schema Overview

All SQL lives in `backend/src/db/migrations/` and is applied in numeric order.

| Migration File               | What it creates                                           |
|------------------------------|-----------------------------------------------------------|
| `001_create_enums.sql`       | `account_type`, `normal_balance`, `entry_status` enums   |
| `002_create_accounts.sql`    | `accounts` table (Chart of Accounts), indexes            |
| `003_create_journal_entries.sql` | `journal_entries` table + indexes                    |
| `004_create_ledger_lines.sql`| `ledger_lines` table + check constraints + indexes       |
| `005_create_triggers.sql`    | Balance enforcement triggers + `updated_at` triggers     |

### Amount Precision Rule
All monetary columns use `DECIMAL(19,4)` — 15 integer digits, 4 decimal places. No `FLOAT`, no `NUMERIC` without precision.

### Ledger Line Invariants (enforced by DB constraints)
- Each line carries **either** a debit **or** a credit — never both, never neither (`chk_ll_exclusive_side`).
- Both `debit_amount` and `credit_amount` must be `>= 0` (`chk_ll_positive_amounts`).

### Balance Enforcement (enforced by triggers)
- `trg_check_entry_balance` — deferred constraint trigger fires after any INSERT/UPDATE/DELETE on `ledger_lines`; raises if `Σ debits ≠ Σ credits` on a `POSTED` entry.
- `trg_check_entry_balance_on_post` — fires `BEFORE UPDATE` on `journal_entries`; blocks the `DRAFT → POSTED` transition if the entry is unbalanced or empty.

### Entry Lifecycle
```
DRAFT ──► POSTED ──► VOID
```
- **DRAFT**: lines may be freely added, edited, or removed.
- **POSTED**: immutable; voiding creates a new reversing journal entry.
- **VOID**: soft-deleted; the compensating entry records the reversal.

---

## Key Architectural Decisions

### Atomic Transactions
All multi-step writes (create journal entry + insert ledger lines) use a **single `pg.PoolClient` transaction**. The repository layer owns `BEGIN / COMMIT / ROLLBACK`. Business logic (service) and HTTP handling (controller) never open or commit transactions directly.

```typescript
// Enforced pattern in journal.repository.ts
const client = await pool.connect();
try {
  await client.query('BEGIN');
  // ... all inserts and updates
  await client.query('COMMIT');
} catch (err) {
  await client.query('ROLLBACK');
  throw err;
} finally {
  client.release();
}
```

### Monetary Values in TypeScript
- Use `string` (not `number`) when serializing amounts to/from JSON to prevent floating-point loss.
- Use `big.js` or `decimal.js` for any arithmetic before persistence.

### Module Layer Responsibilities
| Layer        | Responsibility                                              |
|--------------|-------------------------------------------------------------|
| model        | TypeScript interfaces and enums                            |
| repository   | Raw SQL, owns DB transactions, returns typed rows           |
| service      | Business rules, calls repository, throws domain errors      |
| controller   | Parses HTTP req/res, calls service, never touches SQL       |
| routes       | Express Router wiring (middleware + controller)             |

---

## API Design

**Base URL:** `/api/v1`

### Accounts
| Method | Path               | Description                        |
|--------|--------------------|------------------------------------|
| GET    | `/accounts`        | List accounts (type, active filter)|
| GET    | `/accounts/:id`    | Get single account                 |
| POST   | `/accounts`        | Create account                     |
| PATCH  | `/accounts/:id`    | Update name/description/active     |
| DELETE | `/accounts/:id`    | Soft-deactivate account            |

### Journal Entries
| Method | Path                          | Description                         |
|--------|-------------------------------|-------------------------------------|
| GET    | `/journal-entries`            | List entries (date range filter)    |
| GET    | `/journal-entries/:id`        | Get entry with all ledger lines     |
| POST   | `/journal-entries`            | Create entry + lines atomically     |
| PATCH  | `/journal-entries/:id/post`   | Transition DRAFT → POSTED           |
| PATCH  | `/journal-entries/:id/void`   | Void a POSTED entry                 |

### Ledger
| Method | Path                           | Description                          |
|--------|--------------------------------|--------------------------------------|
| GET    | `/ledger`                      | General ledger (all accounts)        |
| GET    | `/ledger/:accountId`           | Account ledger with running balance  |
| GET    | `/ledger/:accountId/balance`   | Current balance for one account      |

---

## Development Workflow

```bash
# Start Postgres
docker-compose up -d db

# Run migrations
npm run migrate --workspace=backend

# Seed chart of accounts
npm run seed --workspace=backend

# Start backend (http://localhost:4000)
npm run dev --workspace=backend

# Start frontend (http://localhost:5173)
npm run dev --workspace=frontend
```

### Required Environment Variables (`.env`)
```
DATABASE_URL=postgres://bookkeeper:password@localhost:5432/bookkeeper_dev
PORT=4000
NODE_ENV=development
```

---

## Coding Conventions

- TypeScript `"strict": true` in both workspaces — no implicit `any`.
- Use `unknown` + type narrowing instead of `any`.
- All Express route handlers wrapped with `asyncHandler` — no bare try/catch in controllers.
- Validate all inbound payloads with `zod` at the controller boundary.
- Monetary arithmetic via `big.js` — never native JS `number` for money.
- SQL: uppercase keywords, `snake_case` identifiers.
- TypeScript: `camelCase` identifiers, `PascalCase` React components.

---

## Hard Constraints (Non-Negotiable)

| # | Constraint                                                                                  |
|---|---------------------------------------------------------------------------------------------|
| 1 | `DECIMAL(19,4)` for every monetary column — no exceptions.                                  |
| 2 | Every multi-table write uses a single `pg.PoolClient` transaction.                          |
| 3 | `Σ debits = Σ credits` enforced by DB trigger **and** checked in the service before posting.|
| 4 | Posted entries are immutable — void only via a reversing journal entry.                     |
| 5 | `ledger_lines.journal_entry_id` → `ON DELETE CASCADE`; `account_id` → `ON DELETE RESTRICT`.|
