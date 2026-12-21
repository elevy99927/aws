# Part 2: Checkpoints: capture agent sessions

*Entire Lab: A Git Forge for AI Agents*, Part 2 of 4. Hands-on, terminal only: install the open-source Entire CLI, capture a Claude Code session as a checkpoint, read it back, and decide who gets to read it.

<!-- video: add the embed when Part 2 is uploaded -->
<!-- DRAFT 2026-12-20: written before the lab run. Every "TBD from the run" comment is filled from the real output. -->

**Before you start:**

- [Part 1](../part-1-why-a-forge-for-agents/README.md) of this lab.
- Git 2.29 or later ([Installation](https://docs.entire.com/installation.md)).
- Claude Code, signed in. <!-- TBD from the run: "tested with Claude Code <version>" -->
- A **private** GitHub repository with the three files from [sample/](sample/). Private, because the agent's transcript is pushed to it: [who can read it](#step-10-who-can-read-it) explains why that matters.
- No Entire account, and no cost from Entire.

> This is an independent course. It is not affiliated with or sponsored by Entire. Commands and quotes come from Entire's docs for CLI v0.14.1 (December 2026). Entire is a young product: check `entire version` and the docs if something looks different.

![From an agent session to a checkpoint on GitHub](images/entire-checkpoint-flow.jpg)
<sub>Diagram source: [images/entire-checkpoint-flow.drawio](images/entire-checkpoint-flow.drawio)</sub>

Two kinds of hooks do the work. "Agent hooks capture the session. Git hooks connect it to a commit." ([Quickstart](https://docs.entire.com/quickstart.md)) A **hook** is a script that Git or the agent runs automatically at a fixed moment, such as before a commit or at the end of a turn.

## Part 1: Install and enable

### Step 1: Install the CLI

macOS, with Homebrew:

```bash
brew install --cask entireio/tap/entire
```

Linux, with the install script (it puts the binaries in `~/.local/bin`):

```bash
curl -fsSL https://entire.com/install.sh | bash
```

Check it:

```bash
entire version
```

You should see three lines: the CLI version, the Go version, and the OS and architecture ([Installation](https://docs.entire.com/installation.md)).

<!-- TBD from the run: the real output -->

### Step 2: Look at the sample, and work on a branch

Create a private repository, copy the three files from [sample/](sample/) into it, commit and push. Then:

```bash
cat slugify.py
python3 -m unittest -v
```

One test fails: `slugify('Café Olé')` returns `caf-ol`, because accented letters are dropped. That's the bug the agent will fix.

```bash
git switch -c fix/slugify-accents
```

Work on a branch: `entire session resume` takes a branch name ([session reference](https://docs.entire.com/cli-reference/session.md)).

### Step 3: Enable Entire in the repository

```bash
entire enable --yes --agent claude-code --telemetry=false
entire status
```

- `--agent claude-code` picks the agent without questions, and `--yes` accepts the defaults ([enable reference](https://docs.entire.com/cli-reference/enable.md)).
- `--yes` would also accept anonymous usage analytics, so we add `--telemetry=false`. You can also set `ENTIRE_TELEMETRY_OPTOUT=1` ([Security and privacy](https://docs.entire.com/security.md)).
- The output ends by naming the **checkpoint destination**: the one remote that receives checkpoints when you push. Here it's `origin` ([checkpoint destination](https://docs.entire.com/guides/checkpoints/checkpoint-destination.md)).
- No login is needed.

<!-- TBD from the run: the enable output and the status output -->

### Step 4: See what changed, and commit it

```bash
git status --short
cat .claude/settings.json
ls -a .entire
cat .entire/settings.json
ls .git/hooks | grep -v '\.sample$'
```

Enable touched three places:

| Where | What | In Git? |
|---|---|---|
| `.claude/settings.json` | Claude Code lifecycle hooks that call `entire`. Your other Claude Code settings are kept ([Claude Code integration](https://docs.entire.com/agents/claude-code.md)) | Yes, commit it |
| `.entire/settings.json`, `.entire/.gitignore` | The shared settings, and an ignore file that keeps Entire's local files out of commits ([Entire-generated files](https://docs.entire.com/guides/configuration/entire-files.md)) | Yes, commit them |
| `.git/hooks/` | Git hooks that call `entire` on commit and on push. An existing hook is kept as `<hook>.pre-entire` and still runs ([Git hooks](https://docs.entire.com/guides/configuration/git-hooks.md)) | No. Hooks are per clone |

<!-- TBD from the run: the hook names in .claude/settings.json and in .git/hooks, as installed -->

Commit the settings now, so the next commit holds only the fix:

```bash
git add .claude/settings.json .entire/settings.json .entire/.gitignore
git commit -m "Enable Entire session capture"
```

Because Git hooks are never cloned, a teammate who clones this repository runs `entire enable` too.

## Part 2: Capture a session

### Step 5: One short Claude Code session

Start a **new** Claude Code session. Agent processes that were already running don't load the new hooks ([Set up an agent](https://docs.entire.com/agents/setup.md)).

```bash
claude
```

Give it this prompt:

```text
The test_accents test fails: slugify('Café Olé') returns 'caf-ol'.
Fix slugify so accented letters are transliterated (é → e).
Standard library only, no new dependencies. Don't commit.
```

When the agent is done, run the tests and leave the session:

```bash
python3 -m unittest -v
```

All three tests pass. Nothing about Entire was visible while the agent worked, and nothing was added to your branch: "Entire never adds commits to your branch" ([CLI README](https://github.com/entireio/cli)).

<!-- TBD from the run: the diff the agent made -->

### Step 6: Commit: the link and the trailer

```bash
git add -A
git commit -m "Transliterate accented letters in slugify"
```

Entire sees recent agent work and asks **"Link this commit to session context?"** with `[Y]es / [n]o / [a]lways`. Answer `Y` ([Capture sessions and their checkpoints](https://docs.entire.com/guides/checkpoints/capture-checkpoints.md)).

```bash
git log -1 --format=%B
```

The commit message now ends with a **trailer**, a `Key: value` line like `Signed-off-by`:

```text
Entire-Checkpoint: <26-character ID>
```

- The trailer holds only an ID. It "contains no prompt or file content" ([Security and privacy](https://docs.entire.com/security.md)).
- In this workflow the commit creates the linked checkpoint. Ending the agent session alone doesn't.

<!-- TBD from the run: the real prompt text and the trailer line (ID shortened) -->

## Part 3: Read the checkpoint

### Step 7: List

```bash
entire checkpoint list
```

One checkpoint, for the one commit. Its ID matches the trailer.

<!-- TBD from the run: the output and its columns -->

### Step 8: Explain

```bash
entire checkpoint explain --commit HEAD
entire checkpoint explain --commit HEAD --full
```

The first form is a summary. `--full` prints the whole parsed transcript ([checkpoint reference](https://docs.entire.com/cli-reference/checkpoint.md)). Find your prompt in it: **"Standard library only"**.

That line is why this checkpoint is worth keeping. The diff shows `unicodedata`; it doesn't show why the fix avoided a library. The prompt does.

Two things to know about what you're reading:

- "Files touched" is a list of paths, not a second copy of your source. Checkpoints "hold metadata and transcripts, not source files" ([Security and privacy](https://docs.entire.com/security.md)).
- The transcript itself can still contain code and output that the agent read or printed.

Everything so far was read locally. Nothing has been pushed.

<!-- TBD from the run: the summary output -->

## Part 4: Push, and who can read it

### Step 9: Look before you push

```bash
git for-each-ref refs/entire/checkpoints/
entire checkpoint list --outgoing
git log --oneline -3
```

- The checkpoint is a Git **ref** of its own (a named pointer, like a branch or a tag) under `refs/entire/checkpoints/`, outside your branch ([Session storage](https://docs.entire.com/guides/checkpoints/checkpoint-storage.md)).
- `--outgoing` lists the checkpoints your next `git push` will send. It reads locally.
- Your branch has only your commits.

<!-- TBD from the run: the ref name and the outgoing row -->

### Step 10: Who can read it

Stop here before pushing. Entire's docs say it plainly:

> "Anyone with access to your repository can read the checkpoints in it." "If your repository is public, so are they." ([Security and privacy](https://docs.entire.com/security.md))

- A transcript holds what you typed and what the agent read and printed: prompts, tool output, pasted errors.
- In a private repository, "anyone with access" is every collaborator.
- In a public repository it's everyone. That's why this lab uses a private one.
- What never enters the agent's context can't leak through a transcript. The docs' advice: "Keep sensitive files out of agent context."

### Step 11: Redaction is a safety net

Before each write to checkpoint storage, Entire replaces the secrets it detects: API keys, access tokens, URLs with passwords, database connection strings, private keys ([Privacy and redaction](https://docs.entire.com/guides/configuration/privacy-and-redaction.md)).

> "Treat redaction as a safety net rather than a guarantee." ([Security and privacy](https://docs.entire.com/security.md))

What it doesn't promise, from the same page:

- "Detection is pattern- and entropy-based", and "it does not catch every secret".
- "It does not scan your source code."
- Personal data (emails, phone numbers, IP addresses) is not redacted by default; it's an optional setting.
- During a live session, local *shadow branches* hold raw, unredacted snapshots of your source files. Entire doesn't push them.

A secret that reached a remote is a leaked secret: rotate it.

### Step 12: Push

```bash
git push -u origin fix/slugify-accents
git ls-remote origin 'refs/entire/checkpoints/*'
```

A normal `git push` to the checkpoint destination also uploads the checkpoint: the pre-push hook sends the ref. `git ls-remote` shows it on GitHub.

The push went to GitHub. Entire receives checkpoint data only when you push to a repository hosted on Entire, or through the Entire GitHub App ([Security and privacy](https://docs.entire.com/security.md)); neither is set up here.

<!-- TBD from the run: the push output, the ls-remote line, and what github.com shows -->

### Step 13: Choose where transcripts go

![Where do the transcripts go?](images/entire-transcript-destinations.jpg)
<sub>Diagram source: [images/entire-transcript-destinations.drawio](images/entire-transcript-destinations.drawio)</sub>

| Destination | Command | Notes |
|---|---|---|
| With the code (the default) | none | Every reader of the repository can read the transcripts |
| A separate private repository | `entire configure --checkpoint-remote github:<owner>/<repo>` | The repository must be separate and empty ([guide](https://docs.entire.com/guides/checkpoints/store-checkpoints-in-another-repo.md)) |
| Local only | `entire configure --local --skip-push-sessions` | Capture continues; teammates can't open these checkpoints ([guide](https://docs.entire.com/guides/checkpoints/keep-checkpoints-local.md)) |

Try the last one:

```bash
entire configure --local --skip-push-sessions
entire status
```

It writes `"push_sessions": false` under `strategy_options` in `.entire/settings.local.json`. No flag turns it back on: set the key to `true` or delete it. **Do that now if you continue to Part 3**, which needs the checkpoints on the remote.

<!-- TBD from the run: the status output; the manual push policy, only if `entire configure --help` lists it -->

**Already pushed something you regret?** `entire checkpoint delete <full ID>` removes one checkpoint locally and from the remotes that hold it. Try `--dry-run` first. The docs warn that "deleting a checkpoint is not a full purge": other checkpoints of the same session can still carry the transcript ([checkpoint reference](https://docs.entire.com/cli-reference/checkpoint.md)).

## Part 5: Resume and clean up

### Step 14: Resume the session

<!-- TBD from the run: fresh clone or same clone, and the exact steps a fresh clone needs -->

```bash
entire session resume fix/slugify-accents
```

Entire checks out the branch, finds the session from the branch's commits, restores the session log if it isn't on this machine, and then offers to start the agent or prints the command that reopens it, `claude -r <session id>` ([session reference](https://docs.entire.com/cli-reference/session.md)).

Resume can switch branches, and if the branch has newer commits without checkpoints it may offer to reset to the last checkpointed commit. Read the question before you answer, and don't use `--force` here.

This is Part 1's memory problem at the smallest scale: the next session starts from the last one.

### Step 15: Clean up

```bash
entire disable
entire status
```

| Command | What it does | What stays |
|---|---|---|
| `entire disable` | Stops the capture. `entire enable` turns it back on | The hooks (they exit silently), the settings, all checkpoints |
| `entire disable --uninstall` | Removes the `.entire/` directory, Git hooks, agent hooks, session state and shadow branches | Commit trailers; checkpoint refs, locally and on GitHub |
| `entire checkpoint delete <full ID>` | Removes one checkpoint, locally and on the remotes | Other checkpoints; the trailers |

Source: [disable reference](https://docs.entire.com/cli-reference/disable.md), [checkpoint reference](https://docs.entire.com/cli-reference/checkpoint.md).

To remove the CLI itself: `brew uninstall --cask entireio/tap/entire`, or on Linux `rm -f "$HOME/.local/bin/entire" "$HOME/.local/bin/git-remote-entire"`. This doesn't remove repository settings or checkpoints.

**If you continue to Part 3:** run `entire enable` again and keep the repository.

## Troubleshooting

| Symptom | Check |
|---|---|
| The commit has no `Entire-Checkpoint` trailer | Did you start a **new** agent session after `entire enable`? Is `entire status` "enabled"? Did you answer `n` to the link question? Are the hooks in `.git/hooks`? |
| `git ls-remote` shows no checkpoint ref | Is this remote the checkpoint destination (`entire status`)? Is `push_sessions` set to `false`? What does `entire checkpoint list --outgoing` show? |
| `entire session resume` finds no session | Are the session's commits on the branch you named? In a fresh clone, is Entire enabled there? |

## The roadmap

| Part | What we do | Account |
|---|---|---|
| 1 | [Why a forge for agents](../part-1-why-a-forge-for-agents/README.md): the problem, the company, the product, a critical look | No |
| 2 | This page: Checkpoints, with the open-source CLI and Claude Code | No |
| 3 | Trails, review agents and Gates on a mirrored GitHub repo | Yes |
| 4 | Continuous Memory: Graph and Brain (optional) | Partly |

**Next:** Part 3, *Trails, review agents and Gates*.

## Sources

- Entire CLI, [README](https://github.com/entireio/cli) and [releases](https://github.com/entireio/cli/releases) (v0.14.1, 2026-12-15)
- Entire docs: [Quickstart](https://docs.entire.com/quickstart.md), [Installation](https://docs.entire.com/installation.md), [Claude Code integration](https://docs.entire.com/agents/claude-code.md)
- Entire docs: [Capture sessions and their checkpoints](https://docs.entire.com/guides/checkpoints/capture-checkpoints.md), [Session storage](https://docs.entire.com/guides/checkpoints/checkpoint-storage.md), [Checkpoint destination](https://docs.entire.com/guides/checkpoints/checkpoint-destination.md)
- Entire docs: [Security and privacy](https://docs.entire.com/security.md), [Privacy and redaction](https://docs.entire.com/guides/configuration/privacy-and-redaction.md)
- Entire CLI reference: [enable](https://docs.entire.com/cli-reference/enable.md), [checkpoint](https://docs.entire.com/cli-reference/checkpoint.md), [session](https://docs.entire.com/cli-reference/session.md), [configure](https://docs.entire.com/cli-reference/configure.md), [disable](https://docs.entire.com/cli-reference/disable.md)
