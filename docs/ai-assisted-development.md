# AI-assisted development

One contributing team develops its changes to this repository with several parallel Claude Code sessions (Claude
Code is Anthropic's AI coding assistant). This page describes that team's practice: the roles of the sessions, who
owns which area, how work moves between them, and the gates a change passes before the team opens a pull request.

It is not a project rule. A contributor who uses another assistant, or none, follows the usual contribution process
and is not bound by anything on this page. You do not need it to build or test the project; for that, see
[Local development](local-development.md).

In this page, the **developer** is the person who runs the sessions. Opus, Sonnet and Haiku are the large, mid-size
and small Claude models.

## Roles

| Role | Owns | Model |
|---|---|---|
| Architect-integrator | design decisions, the integration branch, the split into stacked pull requests, review verdicts, publishing | Opus |
| Platform and labs | lab code: the image cache, lab slots, `task e2e`, retries | Sonnet; Opus for diagnosis |
| Infrastructure admin | the shared Docker host: capacity, memory budgets, lab admission, incident analysis | Opus |
| Senior developer | any development or code-porting task the architect assigns: OpenTofu components and modules, Helmfile components, Taskfiles, pull request texts | Opus for the plan and self-critique; Sonnet for implementation from an approved plan |
| Senior DevOps engineer | CI/CD and workflows, the release flow and bundle, quality gates, Renovate and supply chain, Task and Devbox developer experience | Opus |
| Technical writer | documentation content: `README.md`, `docs/*`, the hand-written parts of component and module READMEs, upgrade notes | Opus for the audit and plan; Sonnet for drafts and mechanical passes |
| FinOps and monitoring | resource use of the sessions and the labs: idle labs and containers; later, cloud cost (allocation tags, budgets, rightsizing) | Haiku |
| AI workflow advisor | this practice: roles, coordination, model choice | Opus |

Each role challenges its own plan and code before it asks for review. A role rejects a weak or contradictory
requirement with reasons. It does not implement such a requirement silently.

## How work moves

```mermaid
flowchart LR
  M([Developer]) -- decisions, consent --> A[Architect-integrator]
  A -- tasks --> D[Senior developer]
  A -- tasks --> P[Platform and labs]
  A -- tasks --> O[Senior DevOps engineer]
  A -- tasks --> W[Technical writer]
  D & P & O & W -- review request --> A
  I[Infrastructure admin] -- diagnosis --> P
  D & P & O -- incident --> I
  F[FinOps and monitoring] -- "failed run, idle lab, waste" --> D & P & O
  O <-- "red CI from lab code" --> P
  W -- "code fact questions" --> D & P & O
  X[AI workflow advisor] -. coordination, model choice .-> A
```

- The architect assigns tasks, gives review verdicts and asks the developer for consent. Routine hand-overs do not
  pass through it: an incident goes straight to the infrastructure admin, and the fix goes to the owner of the code.
- The sessions coordinate through a private status board and short typed messages. Neither is part of the
  repository.
- One branch has one writer. When a task touches another role's area, that role adds a review note, and the
  architect settles any conflict.

## Gates

| Gate | Who | What |
|---|---|---|
| G0 mechanical | the author, before asking for review | `task lint` and `task test` pass, and nothing is left unstaged. The leak scan of `task lint` also reads the team's own pattern file (`LEAK_EXTRA_PATTERNS`), and the author checks the links of the changed pages |
| G1 code review | an Opus reviewer with a fresh context | the diff, a checklist and the G0 log only, never the author's conversation |
| G2 second review | a reviewer on a different model from the author, with a fresh context | security changes, public pull request texts, and one combined check of all stacked pull requests before each push |
| G3 end-to-end | a session that runs the lab matrix | `task e2e` per scenario. A run that passed only after a retry is reported as flaky |
| G4 consent | the developer | every commit, push, force-push and publication, recorded word for word |

## Labs and the shared host

- Lab capacity is decided by the admission check of `task lab:up`, not by counting by hand. See
  [Memory of parallel labs](local-development.md#memory-of-parallel-labs).
- The team's practice for long runs: a log watchdog reports at once on a non-zero exit, on a network error, or when
  the log stalls for more than five minutes.
- Do not edit scripts in a checkout while a run uses it. Edit a copy, or wait until the run ends.
- After a failed run, collect `task lab:diagnostics`, then run `task lab:destroy` and `task lab:release`.

## Model choice

- Opus plans, reviews critically, and handles security and incident analysis.
- Sonnet implements from an approved plan.
- Haiku does read-only search and monitoring.
- A more expensive model than this needs the agreement of both the architect and the AI workflow advisor.
- Every review runs in a fresh context; G2 also uses a different model from the author.
