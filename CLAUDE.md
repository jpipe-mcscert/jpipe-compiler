# CLAUDE.md

This file provides guidance to Claude Code when working with this repository.

## Critical Rules

- **Stay on the session's branch.** Never create a branch without the maintainer's approval: if the work seems to need one, say so and wait. If the session is on `main` or `dev`, ask for a branch before committing anything. The default is to commit on the current branch, push it, report, and stop: the maintainer reviews the work in the pull request, not commit by commit.
- **Never commit to `main`.** It is release-only (see [Git Workflow](#git-workflow)). **Never commit to `dev`** unless explicitly asked: human authors push small changes there directly, Claude only on request.
- **Never merge a pull request or push a git tag.** Merging is a **human** action unless the maintainer explicitly asks Claude to merge a given PR into `dev`. Merges into `main` (releases and hotfixes) and tags (`vX.Y.Z`) are always **human-only**.
- **Open a pull request only when asked**, then follow the org guide's [pull request steps](https://github.com/jpipe-mcscert/.github/blob/main/CONTRIBUTING.md#pull-requests) in order: local `/code-review` and fixes → open as a **draft** against `dev` (`main` for a release or a hotfix) → fix the SonarQube issues, or justify in the report the ones kept (a suppression still needs approval, see [Code Quality Conventions](#code-quality-conventions)); the `SonarCloud Code Analysis` check carries the quality gate → request **one** Copilot review (`gh pr edit <n> --add-reviewer "@copilot"`), never re-requested → reply to every comment on GitHub, resolve the addressed threads, leave unsure or disputed ones open → `gh pr ready`. Report the threads left open, and stop.

---

## Git Workflow

The repository follows the organization's
[contributing workflow](https://github.com/jpipe-mcscert/.github/blob/main/CONTRIBUTING.md),
with the two-tier branching model of ADR-0024. On top of it, human authors may push
small changes straight to `dev`:

- **`main` — release-only.** Every commit on `main` is a released, tagged
  version; `main@HEAD` always equals the latest published release. Never commit
  or merge feature work directly to `main`.
- **`dev` — integration branch.** The default target for all day-to-day work.
  It holds "everything merged since the last release," and the `CHANGELOG.md`
  `## [Unreleased]` section lives on `dev`.
- **Topic branches** — `feat/…`, `fix/…`, `chore/…`, `docs/…`. Branch **from
  `dev`**, merge back **into `dev`**. Merging into `dev` is what adds the change
  to `[Unreleased]`.
- **A PR into `dev` is not required.** Human authors may push low-risk changes
  (version bumps, CI configuration, small fixes carried by their tests)
  straight to `dev` once `mvn verify` is green (ADR-0024). Only `main` requires
  a PR. **This relaxation is for human authors.** Claude commits on the
  session's branch, pushes it and stops; it creates a branch only with the
  maintainer's approval, and pushes to `dev` only when explicitly asked.
- **Releasing** — the full runbook is [`docs/releasing.md`](docs/releasing.md),
  driven by `scripts/release.sh`. A release is a release branch, `release/X.Y.Z`,
  cut from `dev`, that holds the release commit and goes into `main` by one pull
  request; `main` is then merged back into `dev` (ADR-0024). **The merge into
  `main` and the tag push are human-only actions** (see Critical Rules).
  Claude prepares the release commit (changelog close-out, version bump) only
  when explicitly asked, on a release branch cut with the maintainer's
  approval: it shows `scripts/release.sh prepare X.Y.Z --dry-run` first, since
  the script commits by itself.
- **Hotfixes** — branch from `main`, merge into `main`, release via a patch tag,
  then merge `main` into `dev`, as after a release (ADR-0024).
- **Merged branches are deleted** — GitHub deletes the branch of every merged
  pull request (release and hotfix branches included); `git fetch --prune` and
  `git branch -d <branch>` clear the local copy.

CI follows the model: `build.yml` runs on every push/PR (fat JAR available as a
per-run artifact); docs deploy (`docs.yml`) tracks `dev`; `sonar.yml` analyses
both branches; `release.yml` triggers on tags and requires the tag to be on
`main`. There is no rolling `unstable` pre-release — the tip of `dev` is the
latest integrated build (ADR-0024).

---

## Project Overview

**jPipe (Justified Pipelines)** is a compiler and language environment for
defining justifications that support software maintenance and CI/CD activities.

- **Language:** Java 25
- **Build system:** Maven (multi-module)
- **Key libraries:** ANTLR4 (grammar/parsing), PicoCLI (CLI), Cucumber (E2E
  tests), JUnit 6 + AssertJ (unit tests), Log4j 2 (logging)
- **Core patterns:** Typed pipeline DSL, Command pattern (model construction),
  Visitor pattern (model traversal), sealed type hierarchies

---

## Module Structure

| Module | Role |
|--------|------|
| `jpipe-lang` | ANTLR4 grammar (`JPipe.g4`); generates lexer/parser |
| `jpipe-model` | Domain model: element hierarchy, commands, visitor |
| `jpipe-operators` | Composition operators (`refine`, `assemble`) and extension point |
| `jpipe-compiler` | Compilation pipeline: source → transform → check → sink |
| `jpipe-cli` | PicoCLI entry point; fat JAR via Maven Shade |

Dependency order: `jpipe-lang` ← `jpipe-model` ← `jpipe-operators` ← `jpipe-compiler` ← `jpipe-cli`

All packages use `ca.mcscert.jpipe` as the base namespace.

---

## Build & Test

```bash
mvn package                              # build all modules
mvn test                                 # run all tests
mvn test -pl jpipe-model                 # single module
mvn test -pl jpipe-compiler              # E2E (Cucumber) tests
mvn test -pl jpipe-compiler -Dtest=Foo   # single test class
mvn verify                               # + checkstyle, coverage, fat-JAR smoke tests
mvn spotless:apply                       # auto-format (required before commit)
mvn spotless:check                       # check formatting without applying
```

Code **must** pass `mvn spotless:apply` (Google Java Format) and `mvn verify`
before committing. CI will reject unformatted code.

---

## Codebase Exploration — MCP Tools

**This project has a knowledge graph (code-review-graph MCP server). Use it
before falling back to file search.**

| Goal | Use this first |
|------|----------------|
| Find a class or function | `semantic_search_nodes` |
| Understand blast radius of a change | `get_impact_radius` |
| Trace callers / callees / imports | `query_graph` with `callers_of` / `callees_of` |
| Review changed files | `detect_changes` + `get_review_context` |
| Architecture overview | `get_architecture_overview` + `list_communities` |

Fall back to `Grep` / `Glob` / `Read` only when the graph does not cover what
you need (e.g. content of newly created files not yet indexed).

---

## Compiler Pipeline Architecture

The compiler (`jpipe-compiler`) is built on a typed pipeline DSL
(ADR-0009, [`docs/design/compiler.md`](docs/design/compiler.md)):

```
FileSource → Transformation<I,M> → … → Checker<M> → … → Sink<O>
```

The four roles:
- **`Source<I>`** — reads the source file, produces the initial pipeline value
- **`Transformation<I,O>`** — converts one type to another; subclasses
  implement `protected run(I, ctx)`, callers use `final fire(I, ctx)` which
  handles logging, null detection and fatal fast-fail; exceptions from `run`
  propagate unchanged
- **`Checker<I>`** — `Transformation<I,I>`; guaranteed not to modify its input;
  used for validation steps
- **`Sink<O>`** — serialises the final value to a file or stream

`CompilerFactory` assembles two reusable sub-chains:

```java
// parsingChain(): InputStream → List<Command>
new FileSource()
    .andThen(new CharStreamProvider())
    .andThen(new Lexer())
    .andThen(new Parser())
    .andThen(new HaltAndCatchFire<>())
    .andThen(new ActionListProvider(operators, unification))
    .andThen(new LoadResolver(operators, unification));

// unitBuilder(): List<Command> → Unit
new DuplicateModelFilter()
    .andThen(new ActionListInterpretation())
    .andThen(new ConsistencyChecker())
    .andThen(new CompletenessChecker());
```

`CompilationContext` is threaded through every step and carries the source path
and a `Diagnostic` bag. Severities: `ERROR` (non-fatal, accumulates) and
`FATAL`. `fire()` skips `run()` if the context already holds a fatal error.
`HaltAndCatchFire` is a checkpoint that promotes accumulated `ERROR`s to
`FATAL`. See [`docs/design/steps.md`](docs/design/steps.md) for the full step
reference.

---

## Domain Model Architecture

See [`docs/design/model.md`](docs/design/model.md). Key sealed hierarchies:

```
JustificationElement (sealed)
├── CommonElement — appears in Justifications and Templates
│   ├── Conclusion (required, one per model)
│   ├── SubConclusion
│   ├── Strategy
│   └── Evidence (record)
└── AbstractSupport (record) — template-only placeholder

SupportLeaf (marker interface) — implemented by SubConclusion, Evidence, AbstractSupport
```

`JustificationModel` (sealed abstract base):
- `Justification` — concrete justification; declares only `CommonElement`s,
  but holds a template's `AbstractSupport` placeholders until they are overridden
- `Template` — accepts any `JustificationElement`; abstract/reusable structure

Model construction uses the **Command pattern** (ADR-0005). Traversal uses the
**Visitor pattern** (ADR-0008): `JustificationVisitor<R>`.

---

## Composition Operators

See [`docs/design/operators.md`](docs/design/operators.md) and ADR-0018.
Operators transform a list of source models into a command list via a sealed
four-phase algorithm (partition → create → link → additional). Built-in
operators: `refine`, `assemble`. Post-composition unification is handled by
`Unifier`.

---

## Design Decisions (ADRs)

Architecture decisions live in `docs/adr/`. Notable ones:

| ADR | Topic |
|-----|-------|
| ADR-0005 | Command pattern for model construction |
| ADR-0008 | Visitor pattern for model traversal |
| ADR-0009 | Typed pipeline abstraction |
| ADR-0011 | Cucumber for compiler end-to-end tests |
| ADR-0012 | Qualified ids and template expansion |
| ADR-0016 | Error management |
| ADR-0018 | Composition operators |
| ADR-0020 | Tag-triggered release pipeline |
| ADR-0024 | Git branching model (`dev` integration, `main` release-only) |

---

## Development Conventions

- **Diagnostics:** Use `CompilationContext` to report `ERROR` or `FATAL`
  diagnostics. Avoid throwing raw exceptions: `fire()` does not wrap them, so
  a step that cannot continue reports through the context or throws
  `CompilationException` itself.
- **Pipeline steps:** New compilation phases must be implemented as
  `Transformation<I,O>` or `Checker<I>` subclasses and placed under
  `ca.mcscert.jpipe.compiler.steps`.
- **Testing:** New features must include Cucumber scenarios in
  `jpipe-compiler/src/test/resources/features` and JUnit Jupiter unit tests in
  the relevant module. Anything that only shows up once the fat JAR is
  assembled — a dependency scope, a shade transformer, a packaged resource —
  belongs in `jpipe-cli`'s `*IT` smoke tests, which run the built JAR itself;
  unit tests resolve the module classpath and cannot see those failures.
- **Logging:** Log4j 2; follow ADR-0006 conventions.
- **Changelog:** Every user-facing change must be recorded in
  [`CHANGELOG.md`](CHANGELOG.md) under `## [Unreleased]` — see
  [Keeping the Changelog Current](#keeping-the-changelog-current).

---

## Keeping the Changelog Current

The project maintains a human-readable [`CHANGELOG.md`](CHANGELOG.md) that
follows [Keep a Changelog](https://keepachangelog.com/) and semantic versioning.
**Update it as part of the same change that introduces the behaviour — never as
an afterthought.**

Rules:

- **When:** Any change a user or downstream integrator would notice — new
  syntax, CLI flags, export formats, operators, diagnostics, or bug fixes. Pure
  internal refactors, test-only changes, and CI tweaks do **not** need an entry
  unless they alter observable behaviour.
- **Where:** Add a bullet under the `## [Unreleased]` section, in the
  appropriate group: `Added`, `Changed`, `Deprecated`, `Removed`, `Fixed`, or
  `Security`. Create the group heading if it does not yet exist. If there is no
  `## [Unreleased]` section (e.g. right after a release), add one at the top.
- **How:** Write one concise, user-facing sentence describing the *effect*, not
  the implementation. Reference the PR or issue number when there is one
  (e.g. `(#136)`). Match the tone and style of existing entries.
- **Releasing (maintainer action):** `scripts/release.sh prepare X.Y.Z` performs
  the close-out — it renames `## [Unreleased]` to `## [X.Y.Z] — YYYY-MM-DD`, adds
  the git-compare link at the bottom, and opens a fresh empty `## [Unreleased]`
  above it, on the release branch. Do this by hand only if the script cannot.
  **The maintainer (human) merges the release branch into `main` and pushes the
  `vX.Y.Z` tag** — Claude does not merge or tag. Full runbook: [`docs/releasing.md`](docs/releasing.md).

Do not edit already-released sections except to correct an error.

---

## Naming Conventions

### Element IDs and qualified IDs

A plain id (`s`) is the form used in `.jd` source files. The compiler qualifies
it with the owning model or namespace at expansion time (`templateName:s`,
`ns:model:s`). `JustificationModel.findById` resolves both forms — callers
should pass the plain id when possible.

### Class naming

| Kind | Pattern | Examples |
|------|---------|---------|
| Model construction command | `Create<X>`, `Add<X>`, `Rewire<X>`, `Override<X>` | `CreateConclusion`, `AddSupport` |
| Compiler pipeline step | noun phrase for the step's role | `HaltAndCatchFire`, `SelectModel`, `LoadResolver` |
| Visitor / exporter | `<Format>Exporter`, `<Purpose>Visitor` | `DotExporter`, `PythonExporter`, `JsonExporter` |
| Validator | `<Concern>Validator` | `ConsistencyValidator`, `CompletenessValidator` |
| Test class | mirrors the class under test + `Test` suffix | `DotExporterTest`, `AddSupportTest` |

### Method naming

- Command execution entry point: `doExecute(Unit)` (called by `RegularCommand.execute`).
- Pipeline entry point: `run(I, CompilationContext)` (called by `Transformation.fire`).
- Visitor entry points: `visit(<Type>)` — one overload per node type.

---

## Code Quality Conventions

### Test code (AssertJ / JUnit 6)

- **Chain assertions**: use one `assertThat(x)` chain with multiple matchers — never
  split into separate `assertThat(x).contains(a)` + `assertThat(x).contains(b)` (S5853)
- **assertThatThrownBy**: the lambda must contain exactly the one throwing call — extract
  all setup outside the lambda (S5778)
- **hasToString**: prefer `assertThat(x).hasToString("…")` over
  `assertThat(x.toString()).isEqualTo("…")` (S5838)
- **Parameterized tests**: when 3+ test methods share identical structure with different
  inputs, use `@ParameterizedTest` + `@ValueSource` / `@CsvSource` (S5976)
- **No empty test bodies**: if a test intentionally does nothing, add
  `// intentionally empty` comment (S1186)
- **Unnamed catch variables**: use `_` instead of `e` / `ignored` when the variable is
  not read (S7467, Java 22+)

### Production code

- **No System.out/err**: use Log4j 2 (`private static final Logger logger =
  LogManager.getLogger(…)`) everywhere in production classes; add
  `@SuppressWarnings("java:S106")` only when stdout output is intentional by design (S106)
- **No raw `throws Exception`**: declare specific checked exception(s) or use the
  `RuntimeException` hierarchy (S112)
- **String constants**: if a literal appears 3+ times, extract
  `private static final String FOO = "…"` (S1192)
- **Lazy logger args**: pass expensive arguments as lambdas →
  `logger.debug("msg {}", () -> expensive)` (S2629)
- **StringBuilder.isEmpty()**: use `sb.isEmpty()` instead of `sb.length() > 0` (S7158,
  Java 15+)
- **Method references**: prefer `Foo::bar` over `x -> Foo.bar(x)` (S1612)
- **No unnecessary casts**: remove casts when the type is already compatible (S1905)
- **Cognitive complexity ≤ 15**: extract private helpers rather than nesting conditions;
  SonarQube flags methods that exceed this threshold (S3776)
- **No commented-out code**: delete dead code — git history preserves it (S125)
- **`@SuppressWarnings` requires explicit approval**: never add a suppression
  without proposing it to the user first and receiving a go-ahead. Always present
  the real alternative (refactoring, narrower type, etc.) before suggesting a
  suppression. Suppressions that are legitimately unavoidable (e.g. generated
  code, functional-interface `throws` boundaries) must still be approved and must
  carry an explanatory comment.

<!-- code-review-graph MCP tools -->
## MCP Tools: code-review-graph

**IMPORTANT: This project has a knowledge graph. ALWAYS use the
code-review-graph MCP tools BEFORE using Grep/Glob/Read to explore
the codebase.** The graph is faster, cheaper (fewer tokens), and gives
you structural context (callers, dependents, test coverage) that file
scanning cannot.

### When to use graph tools FIRST

- **Exploring code**: `semantic_search_nodes` or `query_graph` instead of Grep
- **Understanding impact**: `get_impact_radius` instead of manually tracing imports
- **Code review**: `detect_changes` + `get_review_context` instead of reading entire files
- **Finding relationships**: `query_graph` with callers_of/callees_of/imports_of/tests_for
- **Architecture questions**: `get_architecture_overview` + `list_communities`

Fall back to Grep/Glob/Read **only** when the graph doesn't cover what you need.

### Key Tools

| Tool | Use when |
| ------ | ---------- |
| `detect_changes` | Reviewing code changes — gives risk-scored analysis |
| `get_review_context` | Need source snippets for review — token-efficient |
| `get_impact_radius` | Understanding blast radius of a change |
| `get_affected_flows` | Finding which execution paths are impacted |
| `query_graph` | Tracing callers, callees, imports, tests, dependencies |
| `semantic_search_nodes` | Finding functions/classes by name or keyword |
| `get_architecture_overview` | Understanding high-level codebase structure |
| `refactor_tool` | Planning renames, finding dead code |

### Workflow

1. The graph auto-updates on file changes (via hooks).
2. Use `detect_changes` for code review.
3. Use `get_affected_flows` to understand impact.
4. Use `query_graph` pattern="tests_for" to check coverage.
