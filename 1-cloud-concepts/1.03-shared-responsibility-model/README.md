# 1.03 Shared Responsibility Model

The previous chapter asked who does the work, you or AWS. This chapter asks who is responsible when something goes wrong. AWS calls the answer the **shared responsibility model**:

- **Of the cloud:** AWS is responsible for the cloud itself: the buildings, the hardware, the network and the virtualization layer.
- **In the cloud:** you, the customer, are responsible for what you put in it, and how you set it up: your data, who can access it, and how each service is configured.

AWS often writes it in security terms, security of the cloud and security in the cloud, but the same line runs through backups, monitoring and compliance too.

The chapter first draws that line and shows how it moves from one service to another. Then it tests the line on four everyday areas: backups, security, monitoring and compliance. There is nothing to build yet.

| Area | AWS does | Stays with you |
|---|---|---|
| **Backups** | Protects your data from hardware failures | Checking which backups are on, turning on the rest, and deciding how long to keep them |
| **Security** | Gives you the sign-in system, the firewall and the encryption | Who gets in, what they may do, and what is open to the internet |
| **Monitoring** | Records the last 90 days of management actions in your account, and collects basic metrics | A longer history, the metrics from inside your servers, and the alarms |
| **Compliance** | Is checked by independent auditors, and lets you download the reports | Meeting the standard yourself, for your application, data and configuration |

## Parts

Each part has its own page.

| # | Part | What you learn |
|---|---|---|
| 1 | [The model](PART1.md) | Of the cloud and in the cloud, how the line moves between Amazon EC2, Amazon RDS, AWS Lambda and Amazon S3, and the part that never moves |
| 2 | [Four areas](PART2.md) | Backups, security, monitoring and compliance: what AWS does by default, and what stays off until you turn it on |

## Further Reading

- [AWS Shared Responsibility Model](https://aws.amazon.com/compliance/shared-responsibility-model/)
- [Shared Responsibility Model for Resiliency (AWS Well-Architected, Reliability Pillar)](https://docs.aws.amazon.com/wellarchitected/latest/reliability-pillar/shared-responsibility-model-for-resiliency.html)
- [Amazon EBS snapshots (Amazon EBS User Guide)](https://docs.aws.amazon.com/ebs/latest/userguide/ebs-snapshots.html)
- [Point-in-time backups for DynamoDB](https://docs.aws.amazon.com/amazondynamodb/latest/developerguide/Point-in-time-recovery.html)
- [Security best practices in IAM](https://docs.aws.amazon.com/IAM/latest/UserGuide/best-practices.html)
- [Working with CloudTrail event history](https://docs.aws.amazon.com/awscloudtrail/latest/userguide/view-cloudtrail-events.html)
- [What is AWS Artifact?](https://docs.aws.amazon.com/artifact/latest/ug/what-is-aws-artifact.html)

---

[⬅ Previous: 1.02 Cloud Models](../1.02-cloud-models/README.md) | [🏠 Home](../../README.md) | [Next: 2.01 AWS Global Infrastructure ➡](../../2.01-global-infrastructure/README.md)

---
## Contact

For questions or feedback, feel free to reach out:

- **Email**: eyal@levys.co.il
- **GitHub**: [https://github.com/elevy99927](https://github.com/elevy99927)
