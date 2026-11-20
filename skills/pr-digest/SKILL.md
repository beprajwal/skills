---
name: pr-digest
description: Turn a branch, PR or git diff into a reviewer-friendly GitHub-markdown digest for backend services and workers — API route and payload diffs, DB schema changes as Mermaid ERDs, event/queue payload changes, behavior changes, risky logic to review, and a tree of touched code. Output is ready to paste as a PR description or comment. Use when the user asks to "write a PR description", "summarize this diff/PR/branch", "digest the changes", "explain what changed for reviewers", or runs /pr-digest.
---

# PR Digest

Produce a PR description a reviewer can absorb in two minutes: what changed in the contract (API, data, events), what behaves differently, and where to look hard. Everything renders in GitHub-flavored markdown.

## Principles

- **Contract first.** Routes, payloads, schemas, events, config. Those break other people. Internal refactors get one line.
- **Show, don't narrate.** A 6-line `diff` block of a payload beats a paragraph. Use tables for lists of like things.
- **Only real content.** Every claim comes from the diff. Never invent fields, routes or intent. Unsure? Say "unclear from diff" or ask.
- **Omit empty sections.** No "Schema changes: none". Fewer sections = easier read.
- **Shape, not code.** Payload and schema blocks show structure and types, not implementation.
- **Flag breaking changes loudly** with a GitHub alert block.

## Workflow

### 1. Get the diff

Pick the source from what the user gave:

| Input | Commands |
| --- | --- |
| PR number / URL | `gh pr view <n> --json title,body,baseRefName,headRefName,headRefOid,files` then `gh pr diff <n>` |
| Current branch | `base=$(git merge-base HEAD origin/main)` (use repo default branch: `gh repo view --json defaultBranchRef -q .defaultBranchRef.name`), then `git diff $base...HEAD` |
| Uncommitted | `git diff HEAD` |
| Commit range | `git diff <a>..<b>` |

Always start with the overview before reading hunks:

```bash
git diff --stat $base...HEAD
git diff --name-status -M $base...HEAD
git log --oneline $base..HEAD
```

For permalinks later: `gh repo view --json nameWithOwner -q .nameWithOwner` and `git rev-parse HEAD`.

### 2. Classify files

Bucket every changed file. See [references/detection.md](references/detection.md) for framework-specific path and content patterns.

| Bucket | Typical signals |
| --- | --- |
| API surface | routers, controllers, handlers, `@app.get`, `router.post`, OpenAPI/proto/GraphQL schema |
| Payloads / DTOs | pydantic models, zod schemas, serializers, request/response types, protobuf messages |
| Data schema | migrations, ORM models, `schema.prisma`, `*.sql` |
| Async | workers, consumers, producers, queue/topic names, cron schedules, job payloads |
| Core logic | services/domain code touching money, auth, permissions, state machines, retries, idempotency, concurrency |
| Config / ops | env vars, feature flags, Dockerfile, CI, IaC, deps lockfiles |
| Tests | `test_*`, `*.spec.*`, `__tests__` |
| Noise | formatting, generated code, lockfile-only churn, renames without edits |

### 3. Read the high-signal hunks

Read full hunks for API, payload, schema, async and core-logic buckets. Open the surrounding file when a hunk lacks context (e.g. which route a handler binds to, a column's old type). Skim the rest. For large diffs read per file: `git diff $base...HEAD -- <path>`.

While reading, answer:
- Which routes were added, removed, renamed, or changed method/auth/status codes?
- Which request/response fields were added, removed, renamed, retyped, or changed required/optional/default?
- Which tables/columns/indexes/constraints/relations changed? Is the migration reversible? Does it lock, rewrite, or backfill a big table?
- Which events/jobs changed payload, topic, schedule, retry or idempotency?
- What now behaves differently for the same input?
- What is the riskiest 5–30 lines a reviewer must read?

### 4. Write the digest

Use the template below. Section order is fixed; drop any section with nothing in it. Full worked example: [references/example.md](references/example.md).

### 5. Deliver

- Default: print the markdown in a single fenced block (` ````markdown ` with four backticks so inner fences survive) so it can be copied.
- If the user asks, write to a file, or apply with `gh pr edit <n> --body-file <file>` / `gh pr comment <n> --body-file <file>`. Never post without being asked.
- GitHub caps PR bodies at 65,536 chars. If close, collapse more into `<details>`.

## Template

````markdown
## Summary

<1–2 sentences: what and why.>

- <key change>
- <key change>

> [!WARNING]
> **Breaking:** <who breaks and how>. <migration path>.

## Change map

```text
src/
├── api/
│   └── routes/
│       ├── orders.py          ~  +42 −10   PATCH /orders/{id} added
│       └── legacy_orders.py   −  −120      removed
├── models/
│   └── order.py               ~  +8 −2     currency column
└── workers/
    └── settlement.py          +  +95       new consumer
migrations/
└── 0042_add_currency.py       +  +30
```

## API changes

| | Method | Route | Change |
| --- | --- | --- | --- |
| 🟢 | `PATCH` | `/v1/orders/{id}` | new |
| 🟡 | `POST` | `/v1/orders` | request: `currency` added |
| 🔴 | `GET` | `/v1/legacy/orders` | removed — **breaking** |

#### `POST /v1/orders`

```diff
 // request
 {
   customer_id: uuid
-  amount: int              // cents
+  amount: decimal          // major units  ⚠ breaking
+  currency?: string        // ISO-4217, default "USD"
 }

 // response 201
 {
   id: uuid
   status: "pending" | "paid"
+  currency: string
 }
```

## Data model

```mermaid
erDiagram
    ORDER {
        uuid id PK
        decimal amount "CHANGED was int"
        string currency "ADDED not null default USD"
        string legacy_ref "REMOVED"
    }
    SETTLEMENT {
        uuid id PK "NEW TABLE"
        uuid order_id FK
    }
    ORDER ||--o{ SETTLEMENT : "settles (NEW)"
```

| Migration | Reversible | Locking / backfill |
| --- | --- | --- |
| `0042_add_currency` | ✅ | adds nullable col, backfills in batches, then sets NOT NULL |

## Events & jobs

| | Kind | Name | Change |
| --- | --- | --- | --- |
| 🟢 | consumer | `orders.paid` → `settlement` worker | new |
| 🟡 | cron | `reconcile_daily` | `0 2 * * *` → `0 */6 * * *` |

```diff
 // orders.paid payload
 {
   order_id: uuid
+  currency: string
 }
```

## Behavior changes

| Scenario | Before | After |
| --- | --- | --- |
| Order without currency | stored as cents | defaults to USD, major units |
| Duplicate `orders.paid` | double settlement | deduped by `order_id` |

## Review focus

1. **Idempotency guard** — [`workers/settlement.py#L40-L62`](<permalink>): dedupe relies on unique constraint; check race between check and insert.
2. **Amount conversion** — [`services/pricing.py#L88-L97`](<permalink>): rounding mode changed to `ROUND_HALF_EVEN`.

## Config & deploy

- New env: `SETTLEMENT_QUEUE_URL` (required)
- Deploy order: run migration → deploy API → deploy worker
- Flag: `orders.currency_v2` (default off)

## Testing

- Added: `tests/test_settlement.py` (dedupe, retry)
- Not covered: migration backfill on large tables

<details>
<summary>All changed files (14)</summary>

| Status | File | +/− |
| --- | --- | --- |
| M | `src/api/routes/orders.py` | +42 −10 |
| ... | | |

</details>
````

## Formatting rules

### Markers (use consistently)

| Meaning | Tables | Tree / diff |
| --- | --- | --- |
| Added | 🟢 | `+` |
| Changed | 🟡 | `~` |
| Removed | 🔴 | `−` |
| Renamed / moved | 🔵 | `→` (`old.py → new.py`) |

### Change map (tree)

- `text` fence. Box-drawing chars (`├──`, `└──`, `│`).
- Only touched paths plus their parent dirs. Collapse a dir with many touched files: `tests/   (6 files) ~ +210 −40`.
- Columns: name, marker, `+N −M`, short note for anything contract-relevant. Align columns with spaces.
- Split into multiple roots for monorepos (one per service/package).

### API payload diffs

- `diff` fence. Lines starting with a space are context, `+` added, `-` removed. Keep the leading space on context lines, or GitHub won't color it right.
- Language-neutral typed shape: `field: type`, `field?: type` for optional, `"a" | "b"` for enums, `T[]` for arrays, `// note` for units/defaults/constraints.
- Retype = `-` old line then `+` new line. Rename = same, with `// renamed from x`.
- Show only the changed object plus 1–2 context fields. Nest just deep enough to locate the change; elide with `...`.
- Include status code in the response label if it changed or isn't obvious.
- Also cover: auth/permission changes, path/query params, headers, error codes, pagination, rate limits.
- For proto/GraphQL/OpenAPI files, diff the schema in its own language (`diff` fence still) if short.

### Mermaid ERD

GitHub renders `mermaid` fences. ERD has no native diff colors, so mark changes in attribute comments:

- Comment keywords: `ADDED`, `REMOVED`, `CHANGED was <old>`, `NEW TABLE`, `DROPPED TABLE`, `RENAMED from <old>`.
- Include only changed tables plus directly related tables needed for context. In context tables show only PK/FK.
- Relationship changes: label like `"places (NEW)"` or `"owns (REMOVED)"`.
- Syntax safety (GitHub's mermaid breaks easily):
  - Entity names: `A-Z a-z 0-9 _` only. Uppercase them.
  - Types: single word, no parentheses/commas — `varchar` not `varchar(255)`, `decimal` not `numeric(10,2)`. Put precision in the comment.
  - Keys: `PK`, `FK`, `UK` (comma-separated if several: `PK, FK`).
  - Comments: double-quoted, no inner double quotes.
- Follow the ERD with a migration table: reversible?, locking/rewrite risk, backfill, index creation (`CONCURRENTLY`?), defaults on large tables.
- Index/constraint-only changes: skip the ERD, use a small `diff` of the DDL.

### Alerts

GitHub alert syntax: `> [!NOTE]`, `> [!WARNING]`, `> [!CAUTION]`. Use:

- `[!WARNING]` — breaking API/event contract, required new env var, required deploy order.
- `[!CAUTION]` — destructive migration (drop column/table, data rewrite), irreversible change.
- At most 2–3 alerts total. Put them right under the summary.

### Review focus

- 2–6 items, ranked by risk. Each: bold label, permalink, one line on *what to check*, not what the code does.
- Permalink: `https://github.com/<owner>/<repo>/blob/<head-sha>/<path>#L<a>-L<b>`. Use the head commit SHA, not the branch name. No remote/SHA available? Use `` `path:line` ``.
- Good candidates: auth/permission checks, money math, state transitions, retry/idempotency, concurrency/locking, transaction boundaries, error swallowing, N+1 queries, timeouts, cache invalidation, deleted validation.

### Behavior changes

Before/after table. Phrase as observable behavior (status code, side effect, timing, data written), not code structure. Include silent changes: defaults, ordering, rounding, timezone, retries, error handling.

### Length

- Small PR (< ~200 lines, no contract change): Summary + Change map + Review focus. That's it.
- Collapse long sections into `<details><summary>…</summary>` — keep a blank line after `<summary>` so markdown inside renders.
- Prefer one table over many bullets of the same shape.

## Pitfalls

- Don't paste large code hunks. Link to them.
- Don't list every file outside the collapsed `<details>`.
- Don't describe tests file-by-file; one line per test intent.
- Generated files (lockfiles, `*.pb.go`, OpenAPI bundles, migrations snapshots) count as noise unless they're the only evidence of a contract change.
- A renamed field in an internal model is not an API change unless it reaches a serializer/response.
- If the PR already has a body with intent/context the diff can't show (ticket links, motivation), keep it — put it in the Summary.
