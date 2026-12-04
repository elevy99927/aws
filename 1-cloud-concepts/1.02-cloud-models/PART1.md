# Part 1: Service Models in Practice

*1.02 Cloud Models*, Part 1 of 4. [Chapter overview](README.md) | [Part 2 ➡](PART2.md)

A quick reminder from [1.01, Part 3](../1.01-what-is-cloud-computing/PART3.md): on-premises, IaaS, PaaS, SaaS. Each step to the right hands more work to the provider. Real services don't fit neatly into four columns, so this page turns the columns into one line.

## From virtual servers to finished software

![From virtual servers to finished software](images/service-spectrum.jpg)

On the left, you manage more. On the right, the provider manages more. The line is a way to picture how the work shifts. It is not an official AWS ranking.

| Service | What AWS runs | What stays with you |
|---|---|---|
| **Amazon EC2** (virtual servers) | The hardware. AWS categorizes EC2 as IaaS. | The configuration and management of the server, from the operating system up |
| **AWS Elastic Beanstalk** | Sets up the servers, the load balancing, the health monitoring and the scaling for the application you upload. AWS says it is "commonly categorized" as PaaS. | Your application. You keep full control of the AWS resources it creates. |
| **Amazon RDS**, **Amazon OpenSearch Service** | Installs and patches the operating system and the database or search software | The data, the settings and the queries |
| **Amazon S3**, **Amazon DynamoDB** | The infrastructure, the operating system and the platform. There is no server for you to see. | The configuration, the data and the permissions |
| **SaaS**, for example GitHub or Gmail | The whole finished application | Who gets access, and what data goes in |

## Managed and serverless

A **managed service** is one the provider installs, patches and operates for you. **Serverless** is the far end of managed: you run code or containers, and you never see or manage the servers.

- **AWS Lambda** runs your code without you provisioning or managing servers. A **function** is a small piece of code that runs when something calls it. Lambda handles the capacity, the scaling and the patching.
- **AWS Fargate** runs containers without you managing the servers they run on. A **container** is an application packaged with everything it needs to run. You still decide how many containers run, and how they scale.

The servers still exist. You don't see them or manage them, and you pay for what you use.

> **Every serverless service is managed, but not every managed service is serverless.** With a provisioned Amazon RDS database, for example, you still choose the size of the server.

NIST defined the three service models in 2011, and newer services don't always fit one box. "Function as a Service" (FaaS) is a common industry name for the Lambda style, but it is not one of the NIST models. Instead of looking for the right label, ask one question: **what do I still manage?**

## One database, three ways

![One database, three ways](images/one-database-three-ways.jpg)

The Amazon RDS documentation has a table with eleven common database tasks, and who does each one. The same database, run three ways:

| | Your own data center | Amazon EC2 | Amazon RDS |
|---|---|---|---|
| **Tasks that are yours** | All 11 | 8 | 1 |
| **AWS takes** | Nothing | Power, network and cooling; the hardware lifecycle; server maintenance | All of those, plus OS and database installation and patching, backups, high availability and scaling |
| **Always yours** | Optimizing your application, for example tuning your queries | the same | the same |

**High availability** means the database keeps running, with less downtime, even when a server fails.

On RDS you still make choices: how long to keep backups, whether you need high availability, and which database version to run. AWS does most of the maintenance; how the database is set up and used is still up to you.

Who is responsible for **security** is the topic of the next chapter, [1.03 Shared Responsibility Model](../1.03-shared-responsibility-model/README.md).

## Control or convenience: how to choose

Ask three questions: what do you need to control, who will operate it day to day, and what will change later?

- **Start managed.** For relational databases, AWS recommends Amazon RDS as the default for most cases. As a rule of thumb, start with a managed service: if it does what you need, why run the servers yourself?
- **Move left** (more control) when you need a special operating system or software version, or full access to the machine.
- **Move right** (more managed) when you want your team to spend less time on maintenance.
- **Compare the total cost**, including your team's time, and check the service limits.
- **Mix models.** One workload can use several, for example Lambda functions with a database on RDS.

## Check yourself

1. Your team runs PostgreSQL on an EC2 instance and moves it to Amazon RDS. Name two jobs that move from your team to AWS, and one that stays with you.
2. With AWS Lambda there are "no servers to manage". Does that mean there are no servers?
3. Is every managed service serverless?

<details>
<summary>Answers</summary>

1. **To AWS:** any two of installing and patching the operating system, installing and patching the database, backups, high availability and scaling. **Stays with you:** optimizing the application, for example tuning its queries.
2. **No.** The servers exist, and AWS provisions, patches and scales them. You supply the code and pay for what you use.
3. **No.** Every serverless service is managed, but not the other way round. With a provisioned RDS database you still choose the size of the server.

</details>

[Chapter overview](README.md) | [Part 2: Deployment Models ➡](PART2.md)
