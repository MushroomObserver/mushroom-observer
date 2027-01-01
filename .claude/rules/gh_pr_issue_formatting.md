# PR and issue title & body formatting

## Titles: backtick every code identifier

**Every `gh pr create`/`gh pr edit`/`gh issue create`/`gh issue edit` `--title` must wrap code in backticks** — class/module names (`` `Image::Processor` ``), method calls (`` `ssh_sizes` ``), file paths (`` `app/models/foo.rb` ``) — exactly like a PR body already does. A title is one line with no code-block cues, which is exactly why this is easy to draft without thinking about it — that's not a reason to skip it, it's the reason to check every time.

```
# Right
Fix `Image::Processor#ssh_sizes` logging false failures

# Wrong
Fix Image::Processor#ssh_sizes logging false failures
```

This lives in this file (not just something said in conversation) because every file under `.claude/rules/` is auto-loaded into context every session regardless of whether `CLAUDE.md` links to it — that's the mechanism that makes a rule actually stick across sessions. Something only ever stated in conversation does not persist once that conversation ends; a rule file does.

### Single-quote any title containing backticks

In a double-quoted shell argument the backticks are command substitution — the shell runs what's between them and substitutes the output, usually nothing:

```bash
# ❌ the shell runs `updated_since` and substitutes its empty output
gh issue create --title "Deleted sources (`updated_since` cannot see it)"
#   creates: Deleted sources ( cannot see it)

# ✅
gh issue create --title 'Deleted sources (`updated_since` cannot see it)'
```

`--body-file` sidesteps this for bodies (see below); there is no equivalent for titles, so quoting is the only protection. This is the more dangerous of the two cases: a mangled body renders visibly wrong, while a mangled title is created silently and reads like an ordinary typo — and if the backticked text happens to be a runnable command, the shell runs it before `gh` ever sees it.

Escaping each backtick inside double quotes is equally safe, and is the way out when the title also contains an apostrophe, where single-quoting needs the awkward `'\''` dance:

```bash
gh issue create --title "Fix \`Name\`'s handling"
```

**Do not carry that habit into a body heredoc.** In a double-quoted argument the shell consumes the backslash and `gh` receives a bare backtick; inside a quoted heredoc (`<<'EOF'`) nothing is expanded, so the backslash survives and ships to GitHub, which is the mangling described under "Why" below. Same two characters, opposite outcomes:

```bash
printf '%s\n' "a \`b\` c"   # -> a `b` c      (backslash consumed)
cat <<'EOF'
a \`b\` c                    # -> a \`b\` c    (backslash kept)
EOF
```

Since the section above requires backticks around every code identifier in a title, essentially every title needs one of the two forms. Single quotes are the default; reach for escaped double quotes when an apostrophe forces it. After creating, check what landed:

```bash
gh issue view <n> --json title --jq .title
```

## Create every PR as a draft

`gh pr create --draft --label "review: standard" …`, always (the label is covered in `review_types.md`). Marking it ready (`gh pr ready <n>`) is Nathan's call unless he asks the session to do it; when asked, wait until the PR is at least two minutes old and the session's own checks (tests, RuboCop) have passed.

Two reasons. Nathan wants session-created PRs to arrive as drafts so a PR is visibly "Claude's proposal" until a human has looked at it. And it sidesteps a Copilot review failure: the repo ruleset requests a Copilot review the moment a non-draft PR opens, and that request sometimes aborts after ~45 s ("Copilot encountered an error") — a fast pre-review failure that then sticks to the PR number, so re-requesting keeps failing and only a fresh PR recovers (#5162→#5169, #5173→#5176, #5177→#5178). Drafts get no automatic request (`review_draft_pull_requests` is off); the request fires on "ready for review," once the PR's merge ref has had time to exist. See `copilot_review_comments.md` for the stuck-PR remedy.

## Bodies: write to a file, never HEREDOC

When using `gh pr create` or `gh pr edit`, **always** write the body to a file first and pass it via `--body-file`. Never use a HEREDOC (`$(cat <<'EOF' ... EOF)`) for a PR body that contains backticks for code formatting.

## No hard-wrapped paragraphs

**Never hard-wrap a paragraph at ~70-72 columns.** Write each paragraph as a single logical line in the source. The only line breaks in a Markdown body should be: between paragraphs (one blank line), in code blocks, in lists, in tables. Inside a paragraph: no breaks.

GitHub renders soft-wrapped paragraphs perfectly. Hard-wrapping does nothing for the reader and makes the body harder to edit, harder to diff, and harder to copy a sentence out of. The user has flagged this enough times that it's a hard rule.

Wrong:

```
Adds `Location.dubious_reasons_for(user:, place_name:, approved:)` that
encapsulates the `user_format` + `dubious_name?(…, true)` pattern that
lived as 2-3 lines in 4 controllers across 6 call sites.
```

Right:

```
Adds `Location.dubious_reasons_for(user:, place_name:, approved:)` that encapsulates the `user_format` + `dubious_name?(…, true)` pattern that lived as 2-3 lines in 4 controllers across 6 call sites.
```

Lists and tables and code blocks still use their natural line structure — this rule is about prose paragraphs only.

## No "real"/"genuine"/"actually" as intensifiers

**Don't use "real," "genuine," or "actually" as hedge words** in a PR or issue title, body, or comment — "a real caller," "a genuine risk," "this actually broke." These work like a preemptive move to shut off the reader's skepticism before they've raised any, which reads as trying to convince rather than stating the fact, and makes the claim read as less trustworthy, not more.

Cut the word outright rather than substituting a synonym ("truly," "legitimately," etc. have the same problem). "A real caller" → "a caller." "This actually broke" → "this broke." If the sentence needs support for the claim, add the evidence instead of an intensifier.

## Present tense, for the change and for the behavior it changes

**Write the body in the present tense** (nimmolo, 2026-12-07). A reviewer reads a PR before it merges, so a change written as though it already happened describes a state that does not exist yet. The behavior the PR changes takes the present tense too: it is what the code does today, and stays so right up to the merge.

Wrong:

```
In addition, the time estimates for observation imports were off, because the stored averages they are built from had counted time the import spent waiting in the job queue as time spent importing.
```

Right:

```
In addition, the time estimates for observation imports are off, because the stored averages they are built from count time the import spends waiting in the job queue as time spent importing.
```

## Summary: what changed for a user, not how it works

**Open with what someone can now do, and where.** A paragraph explaining how things work today, so the next sentence can say "this changes it", is the most common opening and the least useful one. The before state is in the diff and in the issue.

Wrong:

```
The iNat import count rendered only on the External Sites tab, which takes a site admin in admin mode to open, and it was a synchronous iNat query made while the page rendered, held in `Rails.cache` for ten minutes. This moves the count to the Updates tab and stores it in the database.
```

Right:

```
On the project Updates tab a project admin can now see how many iNaturalist observations are waiting to be imported. The number is stored along with the date iNaturalist answered it, so opening the page doesn't wait on an iNaturalist API call.
```

**Name things as a user sees them, not as the code spells them.** No class, job, queue, column, or view-file names, and no "X moved to Y" file moves — the diff carries all of it, and a reviewer who wants the mechanism reads the code. The exceptions are commands the reviewer types (`bin/rails db:migrate`) and issue or PR numbers. When a thing has no name a user would recognize and the sentence needs it anyway, name the class and put it in backticks — the rule is to avoid reaching for code names, not to strip the formatting off one that has to be there. An MO record name is not one of these. Write the word a user reads: Observation, Name, fungarium — that last one is `Herbarium` in the code, and swapping it is exactly what this rule asks for.

Wrong:

```
Two columns on `project_external_sites` hold the number and when iNaturalist answered it. `InatCandidateCountJob` asks iNat and broadcasts a replace of the count region. It runs on `:default` rather than `:inat_lookups`, since that pool runs one thread. A change to `remote_project_id` or `use_constraints` clears both columns, and `save_site` queues a fresh count.
```

Right:

```
Two settings on the External Sites tab decide what an import looks for: which iNaturalist project it mirrors, and whether it narrows that by the project's constraints. Saving a change to either clears the stored number and asks for a new one.
```

**One word per thing.** A noun that could mean two things ("the search", "the count") either gets named concretely or gets replaced. Two paragraphs using one such word in different senses read as a contradiction, and a reviewer cannot tell which sense was meant.

**A bug fix says what was wrong and what the PR does about it**, not the mechanism behind the bug. A reviewer reads the summary to decide what to look at; a sentence that makes them work out cause and effect from an image ("a clock left running through waiting") spends their attention instead of saving it. Name the symptom, name the fix, and leave the explanation to the code. Don't repeat an instruction the Deploying section already carries.

Wrong:

```
Also here: the time estimate an import shows was built from a clock that had been left running through waiting, so some stored averages read as minutes or hours an observation rather than seconds. New imports time themselves per observation, and a script repairs the stored figures, dry run by default.
```

Right:

```
In addition, the time estimates for observation imports were off, because the stored averages they are built from had counted time the import spent waiting in the job queue as time spent importing. This PR fixes the timing bug and includes a script for repairing the stored averages.
```

**Strike the sentence that argues for the change.** A summary states what the PR does; the case for doing it belongs in the issue, and a reviewer reading a justification has to work out what the code does from it. The tell is a sentence contrasting the old reason with the new one.

Wrong:

```
Nobody ticks a box to enable imports: the count decides. A site admin was the gate while an import of unknown size was the worry; the count and the cap are that gate now.
```

Right:

```
Nobody ticks a box to enable imports: the count decides.
```

**Where several discrete changes land together, list them.** Three settings changing in one PR is a numbered list of three, not one paragraph a reviewer has to split up themselves. And when a change renames something a user reads, say so in those words — "Import automatically" becomes "Add automatically" — rather than leaving the reader to infer the rename from a description of the new behavior.

**Background another ticket owns gets a pointer, not an explanation.** One clause naming the issue, in the sentence it bears on: "that is deferred to #5853, which also changes the Updates tab to a Review tab." Not a sentence or two explaining what the deferred work is for. This is the same rule as the one below about out-of-scope work, applied inside a paragraph rather than at the end.

**Out-of-scope and follow-up work is one line, not a section.** Anyone who wants the detail opens the issue. Don't cite a merged PR for lineage — link the issue instead.

Wrong:

```
### Known gap, left for PR 4

`InatTargetRefreshJob`'s daily re-confirmation can adopt a new taxon id, which changes what the search covers without touching the stored count — so the number stays stale until someone refreshes it, and the date does not reveal that. Keeping the count maintained by the daily jobs or the alert cycle is PR 4's half of #5729, so this PR stops short of it.

Part of #5729, following PR #5806.
```

Right:

```
Part of #5729. Remaining work: "Keeping N current without asking iNat per page".
```

Aim for three or four short paragraphs. When the summary wants more, the extra is usually mechanism.

## Test plan: name records the reviewer can open

**Point at existing data, with clickable local URLs.** A reviewer should not have to build a fixture to see the change. Every reviewer here runs a stripped production snapshot locally (`db/download_checkpoint`), so list the records that already show each state, and say what each one is worth seeing. A table of three or four, chosen for different states, beats one generic example.

Wrong:

```
Setup: `bin/rails db:migrate` for the two new columns, and a Project with iNaturalist imports enabled — on its External Sites tab in admin mode, enter an iNat project, check Enable imports, Save.
```

Right:

```
Setup: `bin/rails db:migrate`.

| Project | Targets looked up | Worth seeing |
| --- | --- | --- |
| [416 FUNDIS Hygrocybe flavifolia](http://localhost:3000/projects/416) | 0 of 1 | quickest route from a lookup to a number |
| [327 Northeast Rare Fungi Challenge](http://localhost:3000/projects/327) | 35 of 35 | a number and its date, no lookups wanted |
```

**Write the whole URL, and make it an example rather than a template.** `http://localhost:3000/obs/614405`, not `/obs/614405` and not `http://localhost:3000/obs/nnn`. A bare path in a GitHub body resolves against github.com, and a placeholder id hands the reviewer the job the test plan was supposed to do for them: finding a record that shows the behavior. When no single record shows it, say what to look for instead of inventing an id.

**Pick the smallest action that exercises the behavior.** Adding one target Name shows a widened search; re-pointing the project's iNaturalist id shows the same thing and is a bigger move to undo.

**Steps say what the reviewer should see**, in the words on the screen.

Wrong:

```
2. Click Refresh Count. `InatCandidateCountJob` is queued on the default queue and broadcasts a replace of the count region when iNat answers.
```

Right:

```
2. Press Refresh Count. The progress line gives way to a number and its date, and the Observation grid stays where it was, with no reload.
```

**Don't list the automated tests.** No test files, no test counts, no RuboCop, no `zeitwerk:check`. CI runs all of it on every PR and everyone knows it; in the body it is noise.

Wrong:

```
Automated, run locally and green: `test/classes/inat/candidate_count_test.rb` (15 tests), `test/controllers/projects/updates_controller_test.rb` (27). RuboCop clean on all 17 changed files; `bin/rails zeitwerk:check` passes.
```

**Don't add a checklist line like "Full suite -- ask the user to run"**, or any variant implying the full suite is an open step. CI runs it on every PR whether or not the session does anything, so a checklist item misrepresents it as something someone has to remember. When a broader local run would be useful before opening the PR, ask the user in chat — that is a chat request, not a line in the body.

## Update `.claude/local/todos.md` as part of opening/merging the PR

Before `gh pr create`, check whether the PR resolves, partially resolves, or creates follow-up for anything already tracked in `.claude/local/todos.md`, and update that file in the same pass — delete a resolved item, trim a partially-resolved one to what's left, or add a new entry for a follow-up found along the way. Don't wait to be asked; that file is gitignored and local to this machine, so nothing else keeps it in sync.

## Why

Inside `$(...)`, backticks must be escaped as `` \` ``. The escape
character passes through `gh` to the GitHub API and GitHub Markdown
then renders the backslash as a literal character before the tick.
A line that should display as `Foo::Bar` ships as `\Foo::Bar\` — the
classes/methods/files in the PR description lose their monospace
treatment, and the diff between intent and rendering goes unnoticed
unless someone (the human author) catches it after the fact. This has
been caught on multiple PRs.

The user has flagged this enough times that it's now a permanent rule,
not a "remember next time" thing.

## Do

```bash
cat > /tmp/pr_body.md <<'EOF'
## Summary
A curator can now merge two fungaria from a fungarium page. Every `HerbariumRecord` held by either one moves to the survivor.

## Test plan
1. Open [the New York Botanical Garden](http://localhost:3000/herbaria/2) and press Merge.

### Changelog
<!-- changelog -->
article: yes
Merge two fungaria from a fungarium page
<!-- /changelog -->
EOF

gh pr create --title "..." --body-file /tmp/pr_body.md
# or, for edits:
gh pr edit 1234 --body-file /tmp/pr_body.md
```

The Markdown body file is plain — no shell escaping. Backticks render
correctly. Multi-line code blocks, links, lists, all work.

## Don't

```bash
# ❌ HEREDOC mangles backticks via $(...) escaping:
gh pr create --title "..." --body "$(cat <<'EOF'
- \`Foo::Bar\` renamed   # ← backslashes render literally on GitHub
EOF
)"
```

If you absolutely cannot write to a file (extremely rare), use
single-quoted string concatenation rather than `$(...)`. But the file
path is always available and is always the right choice.

## Verify

After creating or editing, spot-check the rendered body:

```bash
gh pr view <num> --json body --jq .body | head -20
```

If you see `\\\`` anywhere, the body got mangled — re-edit with
`--body-file`.
