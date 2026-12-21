# Entire Lab: A Git Forge for AI Agents — plan

**Status:** 2026-12-07, draft for the author's approval. Nothing is built or recorded yet. After approval, each part goes through the videomaker workflow: pre-writer → outline.md (checkpoint 1) → lab-planner → lab-plan.md (checkpoint 1b) → build → script.md (checkpoint 2).

**Name:** *Entire Lab: A Git Forge for AI Agents*. Folder: `02-entire-agent-forge`. A standalone lab: it doesn't reference the Firecracker lab.

**What Entire is:** a Git-compatible forge from Entire (CEO Thomas Dohmke, formerly CEO of GitHub), launched 2026-10-26. The Trail replaces the pull request: review agents score every push, and Gates decide what a merge needs. Agent sessions are captured into the repo as checkpoints ("Continuous Memory"). The CLI and the graph and brain plugins are open source (MIT).

**Not AWS:** this lab uses no AWS service. It sits in the advanced labs as DevOps tooling for AI agents. No AWS disclaimer is needed, and no AWS cost.

## Sources (primary)

| What | URL |
|---|---|
| Launch post (2026-10-26) | https://entire.com/blog/the-git-forge-for-agent-human-collaboration |
| CLI repo (MIT, v0.13.6 at planning time; v0.14.1 on 2026-12-20) | https://github.com/entireio/cli |
| Docs | https://docs.entire.com (index: https://docs.entire.com/llms.txt) |
| Quickstart, install, Claude Code | https://docs.entire.com/quickstart · /installation · /agents/claude-code |
| Trails review agents, Gates | https://docs.entire.com/guides/trails/agents · /guides/trails/gates |
| Mirrors, GitHub migration | https://docs.entire.com/guides/repositories/mirrors · /migration/migrate-from-github |
| Graph and Brain | https://docs.entire.com/guides/graph/set-up-graph · /guides/brain/overview |
| Benchmark (vendor-run) | https://github.com/entireio/forgemark |

Pricing: Entire's docs have a Billing page (prices as of 2026-11-23): only review-agent usage is billed, through prepaid credits; other features are free. Third-party claims (a $100 starter credit, "private repos only") are not confirmed by Entire.

## Parts

| # | Part (video) | Kind | Account | End state (the check) |
|---|---|---|---|---|
| 1 | **Why a forge for agents** | Talk, slides, diagrams | No | The viewer can explain the PR problem, Trail, review agent, Gate, checkpoint and mirror, and when Entire is worth it |
| 2 | **Checkpoints: capture agent sessions** | Hands-on, terminal | No | A Claude Code session in a sample repo leaves a checkpoint linked to the commit, readable with `entire checkpoint explain`, and pushed to GitHub as `refs/entire/checkpoints/...` |
| 3 | **Trails, review agents and Gates** | Hands-on, browser and terminal | Yes | The GitHub repo is mirrored on Entire; a Trail shows scores from the built-in agents and one custom agent on each push; a Gate blocks the merge until the findings are cleared |
| 4 | **Continuous Memory: Graph and Brain** *(optional)* | Hands-on, terminal | Partly | The graph and brain plugins are installed; a new agent session answers from the repo's memory |

### Part 1 — Why a forge for agents

A talk, no terminal. 6–8 minutes. **The author approved these five discussion points on 2026-12-07.** They are the part's structure, in this order.

1. **The problem: review became the bottleneck.**
   - Agents write code fast, and several run in parallel, so writing code is no longer the slow part.
   - The pull request was built for one human reviewing another human's code. With an agent writing and another agent reviewing, it turns into a long comment thread. In Dohmke's words: "the pull request has become an audit log that only the agent reads".
   - The human needs one answer, "is it safe to merge?", and the PR doesn't give it directly.
   - Two side problems:
     - **Memory:** every agent session starts from zero, without knowing why the code looks the way it does or what was already tried.
     - **Load:** agents push constantly, and the forge itself becomes a bottleneck.
   - *Visual:* a PR with 40 bot comments and a question mark at the end.
2. **About the company.**
   - Entire was founded by Thomas Dohmke, formerly CEO of GitHub through the Copilot years.
   - A $60M seed round at a $300M valuation, February 2026, led by Felicis.
   - The timeline: the CLI (Checkpoints) in February 2026, the full forge on 2026-10-26.
   - *Visual:* a timeline with three points.
   - **Verify against a primary source:** the seed round details (so far only from a third-party blog) and Dohmke's GitHub dates.
3. **About the product.**
   - Two layers:
     - **An open-source CLI (MIT):** captures agent sessions into the repo, works with plain GitHub, no account.
     - **The hosted forge:** Git hosting, Trails, Gates and memory.
   - Git-compatible, hosted in several regions (seven in the docs as of December 2026; four at launch).
   - **Mirror mode:** GitHub stays the source of truth, and Entire works on top of it. Clones and fetches come from Entire; pushes still go to GitHub.
   - Works with Claude Code, Codex, Cursor and others.
   - *Visual:* two boxes, "open and local" vs "hosted".
4. **How it solves the problem, at a high level.**
   - **Review:** push → review agents run in cloud sandboxes → each returns a score and a rationale → the **Trail** shows a scoreboard instead of a thread → the **Gate** decides what a merge needs → the human handles only what really needs a human.
   - **Memory:** Checkpoints (what happened), Graph (the code's structure), Brain (why the code looks the way it does). The next agent starts with the context.
   - **Load:** a new Git server built for push volume.
   - *Visual:* the flow diagram, and next to it a table of PR vs Trail.
5. **A critical look: who it's for.**
   - **For** teams running many agents in parallel. A team with a few human PRs a day will feel less of a difference.
   - **Cost:** the forge is free; review agents are billed by usage through prepaid credits (docs, Billing).
   - **Not verified yet:** public repos and self-hosting the forge. Check in the account before recording.
   - **Questions before adopting:** where the code and transcripts go, and what you can take with you if you leave.
   - **The vendor's numbers:** "89x faster than GitHub" and "71% token savings" are Entire's own measurements.
   - **Transition:** the roadmap for Parts 2–4.

Deliverables: one draw.io diagram (developer and agents → push → Trail → review agents in sandboxes → Gate → merge; GitHub mirror on the side), the PR vs Trail table, and the company timeline.

### Part 2 — Checkpoints: capture agent sessions

No account needed: the CLI's local capture works with plain GitHub. **Revised 2026-12-20** after the pre-writer's research against CLI v0.14.1 and the author's decisions (outline and lab plan approved). The lab page draft is in `part-2-checkpoints-capture-agent-sessions/`.

1. Install: `brew install --cask entireio/tap/entire`. On Linux, `curl -fsSL https://entire.com/install.sh | bash`. Check with `entire version`.
2. In a private sample repo (`entire-checkpoints-demo`, the files in `sample/`), on a branch: `entire enable --yes --agent claude-code --telemetry=false`. `--yes` alone would accept anonymous telemetry. Show what it changed: lifecycle hooks in `.claude/settings.json`, `.entire/settings.json` and `.entire/.gitignore`, and the Git hooks. Commit the settings before the agent session.
3. Run a short Claude Code session that fixes the slugify bug (the prompt ends with "Don't commit"), then commit ourselves. Answer the question "Link this commit to session context?", and show the `Entire-Checkpoint` trailer.
4. `entire checkpoint list`, `entire checkpoint explain --commit HEAD` and `--full`: the prompts, the transcript and the files touched.
5. Before the push: `git for-each-ref refs/entire/checkpoints/` and `entire checkpoint list --outgoing`.
6. **Security segment (mandatory, before the push):** anyone with access to the repository can read its checkpoints, so a private repo still exposes them to every collaborator. Redaction is a safety net, not a guarantee.
7. `git push`, then `git ls-remote origin 'refs/entire/checkpoints/*'`: the checkpoint is on the checkpoint destination remote.
8. Where transcripts go: with the code, a separate private repo (`entire configure --checkpoint-remote github:<owner>/<repo>`), or local only (`entire configure --local --skip-push-sessions`, shown live). These are flags of `entire configure` and `entire enable`, not of `git push`.
9. `entire session resume <branch>` (in a fresh clone if the rehearsal works), then `entire disable`. Plain disable only stops the capture; `entire disable --uninstall` and `entire checkpoint delete` are on the lab page. Part 3 reuses the repo.

### Part 3 — Trails, review agents and Gates

Needs an Entire account and the Entire GitHub App on the sample repo. Review agents spend model tokens.

1. `entire login`. Mirror the GitHub repo (`entire repo mirror add`, or in the web UI). Pick the region.
2. Turn on the presets: Code review, Security, Slop.
3. Push a change with a planted problem (a hard-coded token, an `eval`), then `entire trail create --title "..." --type feature`. Read the scores and findings in the browser.
4. A custom review agent: the docs show it's defined in the web UI, not in a repo file. Write one with one clear instruction (for example "every new endpoint has a test").
5. A Gate: findings cleared plus one human approval. Show the merge blocked, fix the finding, push again, and show the merge allowed.
6. Mirror mode: GitHub stays the source of truth, and Trails run on top of the pull request.
7. The clean-up: remove the mirror, uninstall the GitHub App, check the token usage.

### Part 4 — Continuous Memory: Graph and Brain *(optional)*

Decide after Part 3. `entire plugin install` for graph and brain, then build the code map. Ask an agent the same question with and without the map, and compare the tokens it uses ourselves. Don't quote the vendor's 71%.

## Open questions for the author

1. **The sample repo:** a new repo in `elevy99927-demos`, or an existing course repo? It must be **private** for Part 2, because transcripts are pushed.
2. **The Entire account:** sign-up, the GitHub App install and the actual pricing and credit are your steps. Part 3 waits for them.
3. **Part 4:** keep it, or fold one Graph segment into Part 2?
4. **Video language and voice:** the course default (English, Fish `15f5d161…`)?

## Pronunciation terms (early list)

Entire, Trail(s), Gate(s), Dohmke, checkpoint, Daytona, E2B, Codex, Buildkite, Depot, ForgeMark, tree-sitter, `entire enable`, `refs/entire/checkpoints`, `.entire`, `settings.json` (→ "settings dot Jason"), CLI, MIT.
