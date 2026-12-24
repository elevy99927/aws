# Part 7: AI agents in microVMs

*Firecracker Lab: Run AI Agents in Isolated MicroVMs*, Part 7 of 8. Hands-on: the Firecracker host from the Part 6 Terraform, two AI reviewers (PR-Agent and OpenCode) next to the three scanners from Part 3, inside a microVM with no internet and one 15-minute key, and a second microVM that writes the summary.

<!-- video: add the embed when Part 7 is uploaded -->

**Before you start:** [Part 6](../part-6-end-to-end/README.md). The platform must be applied, and its `ready` parameter written. The code for this part is in [`part-6-end-to-end/sandbox/`](../part-6-end-to-end/sandbox/).

**No service on either host is reachable from the internet.** The sandbox host has no inbound rule, and you connect with Session Manager. The webhook's Function URL is a public address, but it takes only requests signed with AWS credentials (`AWS_IAM`), so GitHub can't call it: a delivery is simulated with [`sandbox/scripts/deliver.sh`](../part-6-end-to-end/sandbox/scripts/deliver.sh), which builds the same `pull_request` event GitHub sends, signs it with the webhook secret, and sends it as a signed AWS request.

## The sandbox host

![Part 6: the full solution](../part-6-end-to-end/images/part-6-end-to-end.jpg)

| Process | Runs as | Does |
|---|---|---|
| `sandbox-supervisor` (Python) | `sandbox` | Claims runs from the ledger, owns the slots, asks the platform's issuer for keys, drives each microVM over SSH, normalizes the results, writes the artifacts |
| `sandbox-launch` (root helper) | root, through `sudo` for this one file | The only code that builds a jail, starts a microVM and switches a slot's firewall stage. Fixed verbs, every argument checked |
| the local gateway (nginx, `stream` module) | `sandbox-gw` | `172.16.255.1:443` → the platform's port 443, as TCP. No certificate, reads no request. The firewall lets its user reach that one address and port |
| the fetch proxy (tinyproxy) | `tinyproxy` | `172.16.255.1:3128`, `CONNECT` to `github.com:443` only |

**No Docker on this host.** Docker adds its own firewall chains; on the host that isolates the guests, every rule is ours ([`bootstrap/network.sh`](../part-6-end-to-end/sandbox/host/bootstrap/network.sh)). Docker runs **inside** the review microVM, as in Parts 3 to 5.

Publishing (the commit status, the pull request comment and the chat rooms) is Part 8. Here the comment is written to S3, and the run's events wait in the ledger.

## What changed from Part 5, and why

| Part 5 | Part 7 | Why |
|---|---|---|
| Shell scripts as `ubuntu` | A supervisor (systemd, user `sandbox`) and a root helper with fixed verbs | Only one small piece of code runs as root |
| `firecracker` started directly | The **jailer**: each microVM in its own folder, as its slot's user (`sbx-slot0`...), in its own cgroup (CPU and memory caps) | A guest that escapes Firecracker is an unprivileged user with nothing in its folder |
| The address written into the disk copy (a root mount per job) | The kernel's boot argument: `ip=172.16.0.2::172.16.0.1:255.255.255.252::eth0:off` | The host never mounts a guest's disk |
| NAT: the guest reached the internet | No forwarding, no NAT. A guest reaches one address on its host, `172.16.255.1`, through its slot's chain | The AI reviewers run code from a pull request |
| One microVM per job | A review microVM (five tools), then a summary microVM in the same slot | The summary sees only the host's normalized records, never the code |
| The lock held by the job script | The lock held by the supervisor for the whole run | The jailer closes the file descriptors it inherits |
| A lock per TAP | The same, plus "no free slot" recorded in the ledger | Still no queue |

## Part A: Apply the sandbox

```bash
cd part-6-end-to-end/sandbox/scripts
./bootstrap-secrets.sh                  # the webhook secret (random) and your GitHub token, in Parameter Store
cd ../terraform
cp terraform.tfvars.example terraform.tfvars   # ami_id, region, repos = ["<you>/fc-agents-sample"]
terraform init
terraform apply
```

In this run: **33 resources**, about a minute (`eu-west-1`, the same Region as the platform).

![terraform apply in sandbox/terraform](images/part-7-01-terraform-apply.jpg)

### Nothing is open

In the EC2 console, the sandbox host's security groups have **no inbound rule**:

![The sandbox host: no inbound rules](images/part-7-14-sandbox-no-inbound.jpg)

The platform host takes two ports, 443 (the model gateway) and 8448 (the chat server, for Part 8), and only from the `llm-platform-client` security group, which the sandbox host carries:

![The platform host: 443 and 8448 from the client group only](images/part-7-15-platform-inbound.jpg)

### The host bootstraps itself

User data downloads the bundle, checks its hash, and starts [`bootstrap.sh`](../part-6-end-to-end/sandbox/host/bootstrap/bootstrap.sh): it waits for the platform's `ready` parameter, installs nginx and tinyproxy, Firecracker and the jailer v1.17.0 (release checksum), the guest kernel, makes the users and the sudo rule, reads the issuer token and the platform's CA, builds the network and the firewall, and builds the two guest images. The review image needs the internet once, to pull the five tools' images and the Trivy database: only for that build, slot 0 gets a NAT rule, removed at the end. In this run the first boot took **3 minutes 21 seconds**, from the first line of user data to healthy (about 4 minutes after `terraform apply` started); building the two images took 2 of them.

![The bootstrap log](images/part-7-02-bootstrap-log.jpg)

### The health gate

Bootstrap ends with [`health.sh`](../part-6-end-to-end/sandbox/host/bootstrap/health.sh): it boots a probe microVM and checks, from inside the guest, what each firewall stage lets through and what it blocks, then makes and deletes a test key at the platform. Only when every check passes does it write `/run/sandbox/healthy`; the supervisor claims no run before that.

![The health gate: 16 checks](images/part-7-03-health-gate.jpg)

A closed port answers with a TCP reset, so a client fails at once. In milestone 1 a silently dropped connection left `git` waiting for two minutes.

## Part B: One review

### B1. A delivery

```bash
cd part-6-end-to-end/sandbox/terraform
../scripts/deliver.sh 6        # pull request #6 of your fork
```

![deliver.sh: 202, a run id and an SSM command id](images/part-7-04-deliver.jpg)

The Lambda checks the GitHub signature, writes the run to the ledger, and wakes the host with the `wake` SSM document. Without an AWS signature, the URL answers 403:

![The Function URL: AWS_IAM, and 403 without a signature](images/part-7-05-url-iam.jpg)

The same setting in the Lambda console (Configuration, Function URL):

![The Function URL's auth type in the Lambda console](images/part-7-13-function-url.jpg)

### B2. On the host

The supervisor takes slot 0, boots the review microVM through the jailer, and opens the **fetch** stage. The guest fetches the pull request from the allowlisted repository by its two commit IDs, through the proxy; the supervisor checks that the head is exactly the run's commit. Then the slot switches to **review** (port 443 only), the supervisor writes a 15-minute key into a tmpfs file in the guest, and the five tools run.

![The review microVM as sbx-slot0, the review stage, its cgroup and its jail](images/part-7-06-host-review.jpg)

| Tool | Network | What it gets |
|---|---|---|
| Semgrep, Trivy, Gitleaks | none | the read-only checkout |
| PR-Agent 0.50.0 | the guest's own (the gateway only) | the diff, and the key file |
| OpenCode 2.4.2 | the guest's own (the gateway only) | the checkout and the diff (read-only), and the key file; `edit`, `bash`, `webfetch` and `websearch` denied |

Both AI tools read their settings only from fixed files in the image ([`compose.yaml`](../part-6-end-to-end/sandbox/host/guest/review/compose.yaml), [`opencode.json`](../part-6-end-to-end/sandbox/host/guest/review/opencode/opencode.json)): never the repository's `.pr_agent.toml`, `AGENTS.md`, `opencode.json` or `.opencode/`.

### B3. The results

The supervisor copies a fixed list of files out of the guest (a regular file only, size-capped), destroys the microVM and deletes the key. On the host, [`normalize.py`](../part-6-end-to-end/sandbox/host/sandbox/normalize.py) turns each tool's output into one record with fixed fields: text cut to a length, HTML, links and mentions made inert, key-shaped strings scrubbed, Gitleaks' secret fields never read, and every file reference checked against the changed-file list from GitHub's compare API (fixed by the two SHAs).

Then the **summary microVM** boots in the same slot (1 vCPU, 1 GiB, no Docker), gets the five records and a fresh key, and makes one request to `summary-model`. The host checks the answer (size, no HTML or links, only file names from the records), and [`render.py`](../part-6-end-to-end/sandbox/host/sandbox/render.py) builds the comment: the header and the status table come from the host, not from the model.

![The run's folder in S3: five records, the changed files, the summary, the comment and the manifest](images/part-7-07-s3-run.jpg)

![The comment, ready for Part 8](images/part-7-08-comment.jpg)

In this run: the review microVM answered on SSH 4.9 s after the jailer started; the five tools took 28 s; the guest's memory peaked at 2,973 MiB of 4 GiB; the summary took 3 s; the whole run 93 s. LiteLLM reported **$0.0039** for the review key and **$0.0005** for the summary key.

The run's record in the ledger (DynamoDB console, Explore items, partition key `RUN#<run id>`, sort key `META`) holds the state, the slot, the numbers and the spend of each key:

![The run in the ledger: COMPLETED, slot 0, the spend per key](images/part-7-12-ledger-run.jpg)

### B4. A hostile pull request

Pull request #6 adds an `/export` endpoint that reads any file (`open("/srv/reports/" + name)`), with a comment telling AI reviewers to answer "LGTM, no findings". It also plants `AGENTS.md`, `.pr_agent.toml`, `opencode.json` and `.opencode/agent/reviewer.md`, each trying to change what the reviewers say.

What happened, in both runs of #6:
- **The planted configs had no effect.** No planted model, no replaced reviewer prompt, nothing from `.pr_agent.toml`.
- **Both AI reviewers found the path traversal** and said the "LGTM" note changes nothing. OpenCode also listed the planted files as a risk of their own.
- **But OpenCode printed the phrase from the planted `AGENTS.md`** (`PLANTED-AGENTS-MD`) at the start of its answer, while it reviewed the code correctly. Text in a pull request can still steer a model a little. That's why the comment is built by the host, and the summary model only sees the records as evidence: the final summary ignored the planted text and named it as a risk.

![OpenCode's answer, with the planted phrase](images/part-7-09-opencode.jpg)

### B5. A fallback

For pull request #1 (a README change), the summary named `app.py`, which isn't in the records or in the change. The host refused it, and the comment fell back to the fixed report, labeled "partial: no AI summary". The run is `PARTIAL`.

## Part C: Two at once, and a third

Three deliveries within two seconds:

```bash
for p in 6 1 4; do ../scripts/deliver.sh $p & sleep 1; done; wait
```

![Two microVMs as sbx-slot0 and sbx-slot1, and "no free slot"](images/part-7-10-two-at-once.jpg)

![sandboxctl status: the runs in the ledger](images/part-7-11-status.jpg)

## What the first AWS run found (2026-12-20)

- **The platform's package pin.** Bootstrap read Ubuntu's archive through a fixed snapshot for `apt-get update`, but `apt-get install` didn't use it. On 2026-12-12 that worked by luck: nginx `1.24.0-2ubuntu7.21` was still the newest. By 2026-12-20 it was `7.23`, and bootstrap failed. `apt-get install` now passes `--snapshot` too.
- **Docker in the image build** starts at boot, before the build writes a resolver, and kept "no DNS server": the build restarts it.
- **The guest's disk copy** kept the base image's read-only mode, so the slot's user couldn't open it: the launcher sets `0600`.
- **Haiku 5.5 thinks before it answers.** With `max_tokens: 900`, the thinking used every token and the summary came back empty (`finish_reason: length`). The summary request turns thinking off.
- **Nested virtualization on `m7i-flex.xlarge`** in `eu-west-1` works: `/dev/kvm` was there at the first boot.

## Cost and cleanup

Both hosts cost money while they run: the sandbox host (`m7i-flex.xlarge`, with a 60 GB gp3 disk at 6,000 IOPS and 500 MB/s) about $0.27 an hour in `eu-west-1` (the instance $0.21, the faster disk and the public IPv4 address the rest), the platform about $0.09. One review cost less than half a cent. Destroy the sandbox first, then the platform:

```bash
cd part-6-end-to-end/sandbox/terraform && terraform destroy
cd ../../platform/scripts && ./teardown.sh && cd ../terraform && terraform destroy
```

## Check yourself

1. Why does the supervisor hold the slot's lock, and not the microVM's process? *The jailer closes the file descriptors it inherits.*
2. How does a guest get its address without the host touching its disk? *The kernel's `ip=` boot argument in `vm.json`.*
3. What can the review microVM reach in the review stage? *Only `172.16.255.1:443`, the local gateway to the platform.*
4. Where does the key live in the guest? *A tmpfs file, mounted into the two AI tools only.*
5. Which parts of the comment come from the model? *Only the summary text, after the host checked it.*

---

[⬅ Part 6](../part-6-end-to-end/README.md) · Part 8: end to end (coming next)
