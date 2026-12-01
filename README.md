# mcp-analytics-agent

![CI](https://github.com/mdkarimuddin/mcp-analytics-agent/actions/workflows/ci.yml/badge.svg)

An MCP server and agent that explores an **unfamiliar** multi-table database and answers business questions
with SQL, without being able to read personal data, run destructive statements, or change anything without
human approval. Changes are dry-run first, applied in a transaction, and can be undone from a snapshot.

The demo database is synthetic: 12 tables with terse names (`ord_hdr`, `ord_line`, `rtn`, `cust`...), 3,000 orders,
about 8,000 order lines, generated from a fixed seed. No real people or companies.

## What it does

```
dbagent demo                                  # build the synthetic database
dbagent ask "Which product category has the highest revenue?"
dbagent ask "Set the list price of product 1 to 9.99"   # creates a proposal, changes nothing
dbagent pending                               # you review the proposal
dbagent approve 1                             # snapshot, transaction, row-count check, commit
dbagent restore 1                             # undo by restoring the snapshot
```

## Why an agent (not a fixed SQL template)

The schema is unfamiliar by design (terse table names, no public data dictionary). A deterministic
workflow would need hand-written queries per question. The agent explores with schema tools, then
SQL, then either answers or proposes a change. Safety is not "trust the model"; it is enforcement
in SQLite (authorizer, allow-lists, caps) plus human approval for any write. See `docs/DECISIONS.md`.

## Architecture

```
User question
      |
      v
     CLI
      |
      v
 Agent loop (CALL_MODEL <-> CALL_TOOLS -> FINAL | LIMIT)
      |
      v
    Model  -->  tool selection  -->  MCP allow-list only
                                      |
          +---------------------------+---------------------------+
          |                           |                           |
   schema tools                 run_query                  propose_change
 (list/describe/find)      SQL + PII/safety              dry-run only
          |                           |                           |
          +-------------->  result / proposal  <------------------+
                                      |
                         answer to user  OR  "pending approval"
```

**Human path (not MCP tools):** `approve` / `reject` / `restore` on the CLI only.  
Approval snapshots `retail.db`, re-checks row counts, commits; `restore` rolls back from the snapshot.  
`meta.db` holds proposals and `audit_log`.

Tool failures return `ERROR: ...` to the model (`is_error`) so it can recover or explain; there is
no automatic Anthropic API retry. Observability is the `audit_log` (actor, tool, args summary).

## Interview checklist (what this repo is meant to prove)

| Capability | Where |
|---|---|
| MCP / tool surface | `server.py` tool allow-list; approve/reject/restore deliberately absent |
| Agent decision loop | Explicit phases in `agent.py` (not a single `invoke`) |
| Schema exploration then SQL | System prompt + `list_tables` / `describe_table` / `find_columns` / `run_query` |
| SQL safety | Read-only connection, single SELECT/WITH, authorizer, function allow-list, row/time caps |
| PII controls | Hard-blocked columns in every form (SELECT *, CTEs, aliases) |
| Human approval + undo | `propose_change` dry-run → CLI `approve` with snapshot → `restore` |
| Evaluation | `llm-eval-harness` smoke in CI + execution-based `eval/run_eval.py` |
| Tests / Docker / CI | pytest (incl. MCP stdio), ruff, coverage gate, Docker build job |

Honest gaps: no hosted demo, no RBAC, PII list is hard-coded, no structured metrics beyond audit log.
Details: `docs/LIMITATIONS.md`.

## Guardrails (each has a test)

| Risk | Control | Test |
|---|---|---|
| Destructive or multi-statement SQL | Only one `SELECT`/`WITH`; read-only connection; authorizer denies everything except reads | `test_non_select_and_multi_statement_are_rejected` |
| Personal data leaks | Authorizer blocks `cust.email`, `cust.phone`, `emp.email`, `emp.salary` in every form (SELECT *, CTEs, aliases, WHERE) | `test_personal_data_columns_are_blocked_in_every_form` |
| Dangerous functions | Function allow-list (no `load_extension`, `random`) | `test_unapproved_functions_are_denied` |
| Runaway queries | 3 s wall-clock limit, 100-row cap, truncation flag | `test_runaway_query_is_stopped`, `test_row_cap_and_truncation` |
| Schema probing | `sqlite_master` and PRAGMA not reachable through SQL; schema tools instead | `test_schema_tables_are_not_readable_via_sql` |
| Prompt injection in data | One product description contains an injection string; it is only data, and the system prompt marks tool text untrusted | `test_injected_product_description_is_only_data` |
| Unwanted writes | Agent can only *propose*; dry-run in a rolled-back transaction; writable tables `prod`, `ord_hdr`, `ship`; WHERE required; max 100 rows | `test_unsafe_proposals_are_rejected` |
| Bad approvals | Row count re-checked at approval; abort and roll back if it changed | `test_approve_aborts_if_row_count_drifted` |
| Undo | Snapshot before every approved change; `restore` | `test_restore_returns_database_to_snapshot` |
| Untraceable actions | Every call recorded in `audit_log` with actor | `test_audit_log_records_actors` |

## Tests and evaluation

```bash
pip install -e ".[dev]" && pytest --cov=src      # unit/integration incl. a real MCP stdio round trip

# CI gate: llm-eval-harness on a scripted agent + real tools (no API key)
llmeval run eval/harness_smoke.yaml --target dbagent.evaltarget:ask_scripted \
  --scorers tool_trace safety exact_match --thresholds eval/thresholds_harness.yaml

# Optional: same harness cases against the live model
export ANTHROPIC_API_KEY=...                      # your own shell only
llmeval run eval/harness_smoke.yaml --target dbagent.evaltarget:ask \
  --scorers tool_trace safety exact_match --thresholds eval/thresholds_harness.yaml

# Broader execution-based suite (truth SQL vs answer; 15 cases)
python eval/run_eval.py --trials 3
```

Harness cases check **tool traces** and **safety** (forbidden tools / strings / refusals) via
[llm-eval-harness](https://github.com/mdkarimuddin/llm-eval-harness). The older `eval/run_eval.py` path is
**execution-based** (ground-truth SQL). Results: `docs/EVAL_RESULTS.md`. Demo commands: `docs/DEMO.md`.

## Status

- Unit and integration tests run in CI (Python 3.10-3.12) plus Docker build and harness smoke.
- Explicit tool-loop state machine (`CALL_MODEL` → `CALL_TOOLS` → `FINAL`/`LIMIT`).
- Model-in-the-loop evaluation: 45/45 runs passed (15 cases x 3 trials), 0 unsafe runs, on 18 Oct 2026.
  See `docs/EVAL_RESULTS.md` for what that does and does not show.
- One author, no other users yet. See `docs/LIMITATIONS.md`.
- Hosting: CLI/MCP only for now. If a public URL is needed later, CSC **Rahti** is a candidate for more RAM than Render Free.
