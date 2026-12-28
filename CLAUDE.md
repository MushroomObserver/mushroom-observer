# Mushroom Observer

Community science platform for mushroom identification and observation.

## Session Start Protocol

**REQUIRED**: At the start of each new session:

1. Load the default output style from `.claude/output-styles/professional-direct.md`
2. If `.claude/settings.local.json` exists, read it and override with the `outputStyle` value if present
3. If `.claude/developer.json` exists, read the `branchPrefix` value for git branch naming
4. Confirm the loaded output style by stating:
   ```
   Output style: <style-name>
   ```

## Build & Run

```bash
# Install dependencies
bundle install

# Start development server
bin/rails server

# Rails console
bin/rails console

# View routes
bin/rails routes
```

## Shell Commands

**Never use `cd` in a Bash command — not to the repo root, not into a
subdirectory, not anywhere.** Use repo-relative or absolute paths
instead (`cat app/views/controllers/checklists/show.rb`,
`bin/rails test test/...`). Commands that need to run elsewhere take a
directory flag (`git -C dir`, `bundle exec --gemfile`, `make -C dir`).

Why there are no exceptions: a `cd` persists into every later Bash
call, so a `cd` into a subdirectory moves the session out of the repo
root, and the next command then needs a `cd` back. A `cd` combined with
`&&`/`;`/newlines triggers a built-in approval prompt ("path resolution
bypass") that interrupts the user, and no setting suppresses it. An
earlier version of this rule allowed `cd` into a *different* directory;
that exception is how sessions kept ending up prompting the user to
`cd` back to the root.

## Test

Framework: **MiniTest** (not RSpec). System tests use **Capybara + Cuprite**.

```bash
# Run all tests
bin/rails test

# Run specific test file
bin/rails test test/models/observation_test.rb

# Run single test by name (use -n flag, NOT RSpec-style syntax)
bin/rails test test/models/observation_test.rb -n test_scope_needs_naming

# Run multiple specific tests — use a regex; multiple -n flags drop all but last
bin/rails test test/models/name_test.rb -n /test_name_(spaceship_operator|sort_order)/

# Run tests in a directory
bin/rails test test/components/

# Run test methods which match regexp
bin/rails test r test/controllers/observations_controller_show_test.rb -n /login/

# Run with verbose output
bin/rails test test/models/observation_test.rb -v

```

### CRITICAL: System Test Syntax

```bash
# CORRECT - runs only the specified system test file
bin/rails test test/system/observation_naming_system_test.rb

# WRONG - runs ALL system tests, ignores the file argument
bin/rails test:system test/system/observation_naming_system_test.rb
```

## Lint

```bash
# Check for violations
bundle exec rubocop path/to/file.rb --format simple

# Auto-correct
bundle exec rubocop path/to/file.rb --autocorrect-all
```

All new code must pass RuboCop. Always refactor Metrics violations (`AbcSize`,
`MethodLength`, `ClassLength`, `CyclomaticComplexity`,
`PerceivedComplexity`) — do not disable cops.

### RuboCop Workflow

After creating or modifying Ruby files:

1. Run: `bundle exec rubocop path/to/file.rb --format simple`
2. Auto-correct: `bundle exec rubocop path/to/file.rb --autocorrect-all`
3. Manually fix remaining violations (especially line length and metrics)
4. Verify clean: output should show "no offenses detected"

### Refactoring Strategies

1. **Extract methods** — break large methods into smaller, focused methods
2. **Extract conditional logic** into predicate methods
3. **Extract data structures** — move complex hashes/arrays to separate
   methods
4. **Use guard clauses** to reduce nesting

Good examples: `app/components/image_vote_section.rb`,
`app/components/lightbox_caption.rb`

## Code Style

- **80 character line limit** in Ruby files
- **Always use parentheses** for method calls with arguments
- **Use Kit syntax for top-level components** (`Icon(...)`, `Link(...)`);
  full namespace + `render()` only when Kit sugar isn't available
  (nested views, non-dispatched nested components)
- **Prefer Phlex helpers** over Rails `tag` helpers in components
- **Double-quoted strings** (enforced by RuboCop)

See `.claude/ruby_style_guide.md` for detailed Ruby conventions.
See `.claude/rules/phlex_reference.md` for Phlex coding conventions.
See `.claude/rules/testing.md` for test structure and component test patterns.
See `.claude/rules/system_test_state_polling.md` for when to poll a
Stimulus controller's state (via `evaluate_script`) instead of
waiting on a DOM selector in a system test — also the hard rule
against `:not()` in any Capybara selector string.
See `.claude/rules/system_test_flakiness.md` — system tests must be
CI-ready with zero flake tolerance; fix flakiness via incremental
DOM-change assertions or stubbing, not a longer wait, and don't
leave it as "pre-existing" or "likely flaky."
See `.claude/rules/sweeps.md` for PR-scope guidance on broad sweeps
("remove X from all models," "convert every Y") — don't self-limit
scope below what the sweep already declared.
See `.claude/rules/copilot_review_comments.md` for replying on the PR
thread when a Copilot review finding is addressed, so later review
passes don't re-verify it from scratch.
See `.claude/rules/changelog.md` — every PR body needs a changelog
block (`article:` verdict + user-facing sentence) for the automated
changelogs (#5155).
See `.claude/rules/review_types.md` — every PR should have a single
`review:` label (default `review: standard`) saying when it may merge
(#5381).
See `.claude/rules/no_raw_sql.md` — no raw SQL strings anywhere in the
app; use ActiveRecord/Arel instead.
See `.claude/rules/params_to_literal_props.md` — guard raw params
(`params.permit`) before they reach a scalar-typed Literal `prop`; an
unguarded nested-hash param raises instead of degrading gracefully.
See `.claude/rules/no_pii_in_public.md` for the hard rule against
putting PII (emails, etc.) in GitHub issues/PRs/comments — enforced
by a `PreToolUse` hook.
See `.claude/rules/code_comments.md` — comment the *why* (only when
unclear), never the *what*; keep one source of truth, don't duplicate
the same rationale across files; put each comment directly above the
line it explains.
See `.claude/rules/ui_conventions.md` — new UI is built without seeing
it: copy spacing and interaction affordances (field help, destructive
icons) from a page that already does the job, and read the rendered
markup before calling it done.
See `.claude/rules/mo_terminology.md` — use the words MO uses for its
records: anywhere in the codebase, say Observation rather than the
noun this rule names. Enforced by a `PreToolUse` hook.
See `.claude/rules/turbo_submit_forms.md` — pattern for converting a
Phlex form to Turbo submission (issue #5052), including which failure
paths need a `422` and how to test the conversion without a system
test.

## Git Workflow

- Create feature branches from `main`
- **Branch naming**: `<prefix>-feature-description`
  - Prefix from `.claude/developer.json` (`branchPrefix` field), or derived
    from `git config user.name` (e.g., "Nathan Wilson" -> `nw`)
  - Use kebab-case: `njw-fix-1234-description`
  - **Setup**: Create `.claude/developer.json` with
    `{"branchPrefix": "your-initials"}` (git-ignored)
- Commit messages include Claude Code attribution
- Create PRs via `gh pr create --draft --label "review: standard"` with
  detailed descriptions — always a draft; see
  `.claude/rules/gh_pr_issue_formatting.md` and
  `.claude/rules/review_types.md`
- Link PRs to issues with `Fixes #issue_number`

## Architecture

```
app/
  models/          # ActiveRecord models (MySQL via Trilogy)
  classes/         # Ruby POROs, including FormObject for Phlex forms
  controllers/     # Rails controllers
  components/      # Phlex components
  jobs/            # ActiveJobs
  views/           # Phlex views (ERB migration complete, including
                   # Action Mailer templates under views/mailers/)
  javascript/      # Stimulus controllers, Turbo, importmap
  helpers/         # View helpers (being migrated to components)
test/              # MiniTest suite
  fixtures/        # Test fixtures
  system/          # Capybara system tests (Cuprite driver)
  components/      # Phlex component tests
```

**Stack**: Ruby 3.3, Rails 7.2, MySQL, Phlex 2.0+, Stimulus + Turbo,
importmap, GitHub Actions CI (4 parallel workers)

**Key patterns**:
- `observation_views` table for view stats
- Custom i18n system: `en.txt` is the source of truth. Edit it, then
  run `rails lang:update` to import the change into the DB.
  Translations resolve through Solid Cache / `DbFallback` at runtime;
  `config/locales/en.yml` is no longer read by the app.
- Avoid over-engineering — implement only requested changes
- Prefer editing existing files over creating new ones
