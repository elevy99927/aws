# Part 2: Four Areas

*1.03 Shared Responsibility Model*, Part 2 of 2. [⬅ Part 1](PART1.md) | [Chapter overview](README.md)

[Part 1](PART1.md) drew the line: AWS is responsible for security of the cloud, and you for security in the cloud. This page tests the line on four everyday areas. In each one, AWS gives you a base and the tools, and the rest waits for you to turn it on.

The defaults and numbers on this page are from the AWS documentation in December 2026. They change, so check the linked pages before you rely on one.

## Backups

### Durable is not backed up

AWS protects your data from hardware failures. Amazon S3, for example, by default stores every file on several devices, in separate data centers. If a disk fails, you don't notice. That is called **durability**.

Durability is not a backup. By default, when you delete a file, or your code overwrites it, S3 carries out the request on every copy. Backups protect you from your own mistakes, from a bug in your code and from a stolen password, and they are yours to turn on.

### What you turn on

Each service has its own backup feature, with its own default.

| Service | By default | What you do |
|---|---|---|
| **Amazon EC2** (the server's disk, an EBS volume) | Nothing is backed up. AWS says: "AWS does not automatically back up the data stored on your EBS volumes." | Take **snapshots** of the disk, or schedule them. A snapshot is a copy of the disk at one point in time. |
| **Amazon S3** | **Versioning** is disabled. | Turn versioning on. S3 then keeps the earlier versions of every file, so you can get a file back after a delete or an overwrite. Someone with permission can still delete a specific version for good. |
| **Amazon DynamoDB** | **Point-in-time recovery** is disabled. | Turn it on. You can then restore the table, into a new table, as it was at any moment in the recovery period, up to 35 days back. It can't go back to a time before you turned it on. |
| **Amazon RDS** | Automated backups are on. A database created in the Console keeps them for 7 days, and one created with the CLI or the API for 1 day. | Decide how long to keep them, from 0 to 35 days. Setting 0 turns them off. |

Two details about RDS:

- When you delete a database, its automated backups are deleted with it, unless you choose to retain them. Snapshots you took yourself stay.
- This is the split from [1.02, Part 1](../1.02-cloud-models/PART1.md): AWS runs the backups, and you decide how long to keep them.

So, if you delete a DynamoDB table by mistake, can AWS bring it back? Only if you turned the backups on before you deleted it.

**AWS Backup** is a service that schedules and tracks the backups of several services in one place. It is covered in [3.02 Storage: EBS & EFS](../../3.02-storage/README.md).

## Security

### Who gets in

AWS runs the sign-in and permission system. It is called **IAM**, Identity and Access Management, and it checks every request that reaches your account. The decisions are yours:

- **who gets access**;
- **whether sign-in needs a second step**, like a code from your phone. This is called multi-factor authentication (MFA);
- **what each person can do.** Give people only the permissions their job needs. This is called least privilege.

If a password leaks and sign-in has no second step, or an access key leaks, whoever has it can act as that user. AWS carries out anything that user is allowed to do, including a delete. That is one more reason to have backups.

You build all of this in [2.02 Identity and Access Management](../../2.02-iam/README.md).

### What is open, and what is encrypted

| | AWS gives you | Your decision |
|---|---|---|
| **The network** | A firewall around every EC2 server, called a **security group** | Its rules. If the server is reachable from the internet and you open the remote login port (SSH) to every address, anyone can try to connect. |
| **S3 buckets** (where S3 keeps your files) | New buckets block public access by default. | Making a bucket public: you have to turn that protection off yourself. |
| **Encryption of stored data** | S3 encrypts every new file automatically, and DynamoDB tables are always encrypted. | On RDS, you choose encryption when you create the database. |
| **Encryption on the network** | Support for encrypted connections (TLS) | Using them between your application and your database |

AWS gives you safe defaults and the tools. When you change a default, that decision is yours.

Security groups are covered in [2.04 VPC and Networking](../../2.04-vpc-and-networking/README.md), and encryption keys (AWS KMS) in [2.03 Secrets Management](../../2.03-secrets-management/README.md).

## Monitoring

Monitoring answers two questions.

| Question | AWS does by default | Stays with you |
|---|---|---|
| **Who did what in my account?** | **AWS CloudTrail** records the management actions in your account: who created, changed or deleted a resource, and when. You can look back 90 days, at no charge. | A history longer than 90 days: you create a trail, which stores the records in an S3 bucket. Records of who read or wrote the data itself, for example a file in S3, are not kept by default. |
| **How are my servers doing?** | **Amazon CloudWatch** collects basic metrics from an EC2 server at no charge, such as CPU and network traffic every 5 minutes, and the server's status checks. | Memory and disk space. CloudWatch measures the server from the outside, and these are inside the operating system. You get them when you install and configure the **CloudWatch agent**, a small program that runs on the server. |
| **Who is told when something is wrong?** | Nobody | Create an **alarm**: a rule that watches a metric against a value you set. You also tell it who to notify. |

A managed service brings more with it. Amazon RDS, for example, sends its metrics to CloudWatch every minute by default.

Both services are covered in [3.04 Monitoring & Auditing](../../3.04-monitoring/README.md).

## Compliance

**Compliance** means proving that you meet a law, a regulation or an industry standard.

- **AWS's part.** You can't walk into an AWS data center and inspect it. Independent auditors check AWS's side, and their reports are your evidence for it. You download them, free of charge, from a service called **AWS Artifact**, and hand them to your own auditors.
- **Your part.** The reports cover AWS only. Your application, your data and your configuration have to meet the standard too, and you have to show it. How that is checked depends on the standard and on your setup.

For example, take an online shop that accepts credit cards and runs on EC2 and RDS. AWS is certified for **PCI DSS**, the security standard of the card industry, but AWS states: "Customers must manage their own PCI DSS compliance certification."

What will you be asked to show? Things like your backups, your access rules and your logs: the three areas above.

AWS Artifact is covered in [4.01 Network & Application Protection, Compliance](../../4.01-network-application-protection-compliance/README.md).

## Two policies worth knowing

- **The [AWS Acceptable Use Policy](https://aws.amazon.com/aup/)** lists what you may not do with AWS services.
- **[Penetration testing](https://aws.amazon.com/security/penetration-testing/).** You may run security tests against your own AWS resources. For a list of permitted services, AWS allows it without prior approval. Other tests and simulated events have their own rules on that page.

## Check yourself

1. Amazon S3 keeps several copies of every file. Why do you still need versioning or a backup?
2. Your EC2 server runs out of disk space at night, and nobody is alerted. What was missing, and whose job was it?
3. Something in your account was deleted four months ago, and you want to know who did it. Can you find out?
4. Your company's application runs on AWS services that are certified for PCI DSS. Is the application compliant?

<details>
<summary>Answers</summary>

1. **The copies protect against hardware failures, not against your own actions.** A delete or an overwrite is carried out on every copy. Versioning keeps the earlier versions, so you can undo it.
2. **Two things, both yours.** CloudWatch doesn't see disk space inside the server until you install and configure the CloudWatch agent, and nobody is alerted until you create an alarm and tell it who to notify.
3. **Only if you set it up beforehand.** CloudTrail's event history covers the management actions of the past 90 days. For a longer history you need a trail that stores the records in an S3 bucket.
4. **Not automatically.** AWS's certification covers AWS's part. The company still has to meet the standard itself, for its own application, data and configuration.

</details>

[⬅ Part 1: The Model](PART1.md) | [Chapter overview](README.md)
