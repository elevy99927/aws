# Part 1: Why a forge for agents

*Entire Lab: A Git Forge for AI Agents*, Part 1 of 4. A talk, no terminal: the problem, the company, the product, how it addresses the problem, and a critical look.

<!-- video: add the embed when Part 1 is uploaded -->

**Before you start:** nothing to install, no account, no cost. You should know Git and pull requests, and have used a coding agent (Claude Code or similar) at least once.

> This is an independent course. It is not affiliated with or sponsored by Entire. Numbers and claims come from Entire's own posts and docs unless the text says otherwise. Entire is a young product: facts marked "as of December 2026" may have changed.

## The problem: review can become the bottleneck

Coding agents write code fast, and several of them can run in parallel. When the changes arrive faster than the team can validate them, writing stops being the slow part. The work waits in the review queue.

The pull request was built for one human reviewing another human's code. When an agent writes the change and other agents review it, the PR fills up with a long thread of bot comments. Thomas Dohmke, Entire's CEO, put it this way in the [launch post](https://entire.com/blog/the-git-forge-for-agent-human-collaboration):

> "The pull request has become an audit log that only the agent reads."

The human needs one answer: **is it safe to merge?** A pull request does show the diff, the checks and the merge blocks, but the evidence is spread along the timeline, and the human has to put the answer together.

This is a condition, not a law. A team with a few agent changes a day may not feel it at all.

Two side problems sit next to review:

- **Memory.** A new agent session may lack the decisions and the failed attempts from earlier work: why the code looks the way it does, and what was already tried. Some tools already keep part of that context.
- **Load.** Agents push constantly, and the forge itself (the service that hosts the repositories and the review and merge flow around them, like GitHub or GitLab) can become a bottleneck.

## About the company

![Entire timeline](images/entire-timeline.jpg)
<sub>Diagram source: [images/entire-timeline.drawio](images/entire-timeline.drawio)</sub>

- **The founder.** Entire was founded by Thomas Dohmke, GitHub's CEO from 2021 to 2025, the years of GitHub Copilot. He announced he was leaving GitHub on August 11, 2025 ([GitHub blog](https://github.blog/news-insights/company-news/goodbye-github/)).
- **The funding.** On February 10, 2026, Entire launched with a $60M seed round led by Felicis ([Hello Entire World](https://entire.com/blog/hello-entire-world)). TechCrunch reported a $300M valuation ([TechCrunch](https://techcrunch.com/2026/02/10/former-github-ceo-raises-record-60m-dev-tool-seed-round-at-300m-valuation/)). Funding is context, not proof that the product works.
- **The first product.** On the same day, Entire released the open-source CLI with **Checkpoints**.
- **The forge.** On October 26, 2026, the full forge launched: Trails, Gates, Git hosting and Continuous Memory.

## About the product

![Entire is two layers](images/entire-two-layers.jpg)
<sub>Diagram source: [images/entire-two-layers.drawio](images/entire-two-layers.drawio)</sub>

Entire comes in two layers:

- **Open and local: the Entire CLI** ([repo](https://github.com/entireio/cli), MIT).
  - It captures agent sessions into your own Git repository as **checkpoints**. A checkpoint is the saved record of an agent session, linked to a commit: the prompts, the transcript and the files touched.
  - Checkpoints are stored as Git refs and pushed with the code.
  - It works in any Git repository, including a plain GitHub one, with no account.
  - Part 2 uses only this layer.
- **Hosted: the forge on entire.com.**
  - Git hosting, Trails, review agents, Gates and memory sync.
  - It needs an account (`entire login`).
  - Part 3 uses it.

Entire is compatible with Git, and repositories can be hosted in several regions. As of December 2026 the [docs](https://docs.entire.com/guides/repositories/repository.md) list seven: the US, the EU, the UK, India, Singapore, Australia and Brazil. Four of them were live at launch.

You don't have to leave GitHub. In **mirror mode**, GitHub stays the origin and the source of truth, and Entire keeps a synchronized copy in the region you pick ([docs](https://docs.entire.com/guides/repositories/mirrors.md)). There is a catch: on a mirror, clones and fetches come from Entire, but pushes still go to GitHub.

![Mirror vs native repository](images/entire-mirror-vs-native.jpg)
<sub>Diagram source: [images/entire-mirror-vs-native.drawio](images/entire-mirror-vs-native.drawio)</sub>

The CLI works with coding agents such as Claude Code (the default), Codex, Cursor and others ([docs](https://docs.entire.com/agents/overview.md)).

## How it addresses the problem

### Review: from push to merge

![From push to merge on Entire](images/entire-review-flow.jpg)
<sub>Diagram source: [images/entire-review-flow.drawio](images/entire-review-flow.drawio)</sub>

1. **Push.** A developer or a coding agent pushes a change.
2. **Review agents run.** The review agents whose triggers and filters match run in isolated cloud sandboxes. A **review agent** is an AI agent that reviews a push and reports a score, a rationale and findings. A **finding** is a single issue it raises.
   - Entire ships three presets: Code review, Security review and Slop.
   - You can add your own ([docs](https://docs.entire.com/guides/trails/agents.md)).
3. **The Trail shows the results.** The **Trail** is Entire's replacement for the pull request ([docs](https://docs.entire.com/guides/trails/overview.md)). It shows the scores at the top, next to the last five runs, and they are recalculated on every matching push.
4. **Tests, scans and CI still run.** The agents don't replace them.
5. **The Gate enforces the merge rules.** A **Gate** is a merge requirement, set per repository ([docs](https://docs.entire.com/guides/trails/gates.md)). There are four:
   - **Up to Date**
   - **Human Review:** a minimum number of approvals.
   - **Findings:** a severity threshold.
   - **Checks:** CI checks, on GitHub mirrors only.

A green score is not proof that the code is safe. The agents produce scores and findings, and the Gates enforce the requirements. A human still decides whether those evaluations and requirements are enough.

### Pull request vs Trail

| | Pull request | Trail |
|---|---|---|
| Built for | a human reviewing a human | agents and humans together |
| How the evidence is shown | diff, checks and comments, spread along a timeline | scores and open findings at the top |
| On a push | automated checks can rerun | configured agent evaluations rerun on matching pushes |
| Merge rule | approvals, required checks, rulesets | Gates: up to date, human review, findings, checks |
| Starts from | a branch of code | an intent or task; branches attach as changes |

A PR has the evidence too. The difference is how a Trail organizes and shows it, around the question "is it safe to merge?". On a GitHub mirror, the pull request still exists underneath, and a change uses it for CI and merging.

### Memory and load

![Continuous Memory: three layers](images/entire-memory-layers.jpg)
<sub>Diagram source: [images/entire-memory-layers.drawio](images/entire-memory-layers.drawio)</sub>

**Memory.** Entire calls it **Continuous Memory**: memory that lives in the repository and carries across sessions. In the launch post's words, "The repository is the only memory your agent should need." It has three layers:

- **Checkpoints**: what happened in each agent session.
- **Graph** ([entire-graph](https://github.com/entireio/entire-graph), MIT): a map of the code's structure, built locally with tree-sitter, with no network or model calls.
- **Brain** ([entire-brain](https://github.com/entireio/entire-brain), MIT): decisions, gotchas, rules and sessions, searchable. It's local by default, and syncing it to Entire is opt-in.

The next agent can retrieve that context through Graph and Brain. Memory can still be missing or out of date, and the agent still has to check it against the code. Saving a transcript is not the same as using it well.

**Load.** Entire runs a new Git server built for push volume ([A Git Forge Without a Center](https://entire.com/blog/a-git-forge-without-a-center)). Native hosting changes the write path. A GitHub mirror only offloads reads, because pushes still go to GitHub.

## A critical look

### Who it's likely for

Our hypothesis is that Entire pays off for teams running many agents in parallel, and that a team with a few human PRs a day will feel less of a difference. Parts 2–4 test this; it isn't a finding yet.

### What it costs

As of December 2026, Entire bills only for review-agent usage, through prepaid credits. The other features are free ([Billing](https://docs.entire.com/billing.md)). Charges depend on the model tokens and the web searches the agents use, and repeated review loops can raise the spend.

### Not verified for this lab

Public repositories and self-hosting the forge itself. A launch-day report listed both as upcoming. Entire's docs don't say either way. (Self-hosted *review agents* do exist; that's a different thing.)

### Questions to ask before you adopt it

These are questions to check, not proven flaws.

- **Where does the data go?** The code, the checkpoint transcripts, and the review agents' inference: which model provider.
- **Who can read it?** Anyone with read access to the repository can read its checkpoints, and redaction is "a safety net rather than a guarantee" ([Security](https://docs.entire.com/security.md)). Part 2 covers this in detail.
- **What can you take with you?** Git is portable. Git compatibility doesn't prove that Trails, approvals, Gates and memories export as easily.

### The vendor's numbers

- **"Up to 89x faster than GitHub"** for pushes ([launch post](https://entire.com/blog/the-git-forge-for-agent-human-collaboration)).
  - Entire's table shows 418 pushes per second for Entire and 4.7 for GitHub.
  - That's a throughput ratio. It doesn't mean a single push is 89 times faster, or that development is.
  - The posts don't state the workload behind it.
  - The benchmark, [ForgeMark](https://github.com/entireio/forgemark), is open source, and its README warns that github.com applies rate limits above concurrency 16.
- **"Up to 71%" token savings** for Graph, "depending on the coding scenario" ([docs](https://docs.entire.com/guides/graph/overview.md)).
  - Part 4 tests Graph in our own scenario. It doesn't verify the 71%.

We found no independent measurement of either number.

## The roadmap

| Part | What we do | Account |
|---|---|---|
| 1 | This page: the problem, the company, the product, a critical look | No |
| 2 | [Checkpoints](../part-2-checkpoints-capture-agent-sessions/README.md): capture Claude Code sessions with the open-source CLI | No |
| 3 | Trails, review agents and Gates on a mirrored GitHub repo | Yes |
| 4 | Continuous Memory: Graph and Brain (optional) | Partly |

**Next:** [Part 2, *Checkpoints: capture agent sessions*](../part-2-checkpoints-capture-agent-sessions/README.md).

## Sources

- Entire, [The Git forge for agent-human collaboration](https://entire.com/blog/the-git-forge-for-agent-human-collaboration) (launch post, 2026-10-26)
- Entire, [Hello Entire World](https://entire.com/blog/hello-entire-world) (2026-02-10)
- Entire, [A Git Forge Without a Center](https://entire.com/blog/a-git-forge-without-a-center) (2026-10-27)
- Entire docs: [Trails](https://docs.entire.com/guides/trails/overview.md), [Agents](https://docs.entire.com/guides/trails/agents.md), [Gates](https://docs.entire.com/guides/trails/gates.md), [Mirrors](https://docs.entire.com/guides/repositories/mirrors.md), [Repositories](https://docs.entire.com/guides/repositories/repository.md), [Billing](https://docs.entire.com/billing.md), [Security](https://docs.entire.com/security.md), [Graph](https://docs.entire.com/guides/graph/overview.md)
- GitHub repos: [entireio/cli](https://github.com/entireio/cli), [entire-graph](https://github.com/entireio/entire-graph), [entire-brain](https://github.com/entireio/entire-brain), [forgemark](https://github.com/entireio/forgemark)
- Thomas Dohmke, [Goodbye, GitHub](https://github.blog/news-insights/company-news/goodbye-github/) (2025-08-11)
- TechCrunch, [Former GitHub CEO raises record $60M dev tool seed round at $300M valuation](https://techcrunch.com/2026/02/10/former-github-ceo-raises-record-60m-dev-tool-seed-round-at-300m-valuation/) (2026-02-10, reported valuation)
