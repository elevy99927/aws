# Part 1: The Model

*1.03 Shared Responsibility Model*, Part 1 of 2. [Chapter overview](README.md) | [Part 2 ➡](PART2.md)

[1.02, Part 1](../1.02-cloud-models/PART1.md) asked one question about every service: what do I still manage? This page asks the next one: what am I still responsible for? AWS's answer is the **shared responsibility model**.

## Of the cloud, in the cloud

AWS describes the line with two small words: **of** and **in**.

| | Responsible for | What that covers |
|---|---|---|
| **AWS** | The cloud itself, **of** the cloud | The infrastructure that runs every service: the buildings, the hardware, the network and the virtualization layer |
| **You** | What you put **in** the cloud | Your data, who can access it, and how each service is configured |

Shared doesn't mean that both sides do the same job. AWS has its jobs, and you have yours. If you skip one of yours, AWS doesn't do it for you.

You'll often see the line written in security terms. In AWS's words, "Security and Compliance is a shared responsibility between AWS and the customer": AWS is responsible for security **of** the cloud, and you for security **in** the cloud. AWS draws the [same line for resiliency](https://docs.aws.amazon.com/wellarchitected/latest/reliability-pillar/shared-responsibility-model-for-resiliency.html), keeping a workload running and its data recoverable: resiliency **of** the cloud is AWS's, and resiliency **in** the cloud, including your backups, is yours. [Part 2](PART2.md) follows the line through backups, security, monitoring and compliance.

## The line moves with the service

Where the line is depends on the service. A simple rule covers most cases: **whatever you manage, you're responsible for.**

| Service | AWS is responsible for | You are responsible for |
|---|---|---|
| **Amazon EC2** (virtual servers) | The hardware under the server | The operating system, including its updates and security patches, the software you install, and the firewall rules around the server |
| **Amazon RDS** (managed databases) | The hardware, the operating system and the database software. Required patches are applied in a weekly maintenance window that you choose. | Who can connect, the database users, and whether the data is encrypted |
| **AWS Lambda** (runs your code) | The hardware, the operating system and, by default, the patches of the runtime your code runs on | Your code, and the libraries you package with it |
| **Amazon S3** (stores files), **Amazon DynamoDB** (a managed database that keeps data in tables) | The infrastructure, the operating system and the platform | Your data, and the permissions on it |

The more managed the service, the more AWS takes on. That is the same line as in [1.02, Part 1](../1.02-cloud-models/PART1.md), read from the responsibility side.

### Patching: one job, two owners

Patching shows the split clearly. AWS patches and fixes flaws in the infrastructure. You patch what you manage: on EC2, the operating system and your applications. On Lambda, AWS's runtime patches don't touch the libraries you packaged with your code, so updating those stays with you.

## The part that never moves

On every service, three things stay with you:

- **your data**: what you store, and what happens to it;
- **access**: who can reach it, and what they may do;
- **configuration**: how you set the service up.

[Part 2](PART2.md) tests this on four areas: backups, security, monitoring and compliance.

## Check yourself

1. A security patch is released for the Linux version that runs on your EC2 server. Who installs it?
2. You move the same database from EC2 to Amazon RDS. Which security jobs move to AWS, and which stay with you?
3. An S3 bucket was made public by mistake, and a file leaked. S3 is a fully managed service. Who is responsible?

<details>
<summary>Answers</summary>

1. **You.** On EC2 the operating system is yours, including its updates and security patches. AWS patches the hardware and the virtualization layer under it.
2. **To AWS:** patching the operating system and the database software. **Stay with you:** who can connect, the database users, and the choice to encrypt the data.
3. **You.** AWS runs the infrastructure and the platform, but the data and the permissions on it are yours on every service, however managed it is.

</details>

[Chapter overview](README.md) | [Part 2: Four Areas ➡](PART2.md)
