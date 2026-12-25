# 3.13 Databases

## Topics

- Relational vs. non-relational (NoSQL) databases
- Amazon RDS – managed relational databases: engines, Multi-AZ, read replicas, automated backups and snapshots
- Amazon Aurora – MySQL/PostgreSQL-compatible, cloud-native
- Amazon DynamoDB – serverless NoSQL key-value database
- Other databases: Amazon ElastiCache, Amazon Redshift, Amazon Neptune, Amazon DocumentDB
- Migration: AWS Database Migration Service (DMS)
- Managed database vs. database on EC2 – the shared responsibility view
- Terraform: the same resources as code

## Labs

| Lab | What you build |
|---|---|
| [Advanced DynamoDB: A Serverless File Catalog](advanced-dynamodb/README.md) | An S3 upload triggers a Lambda function that writes to a DynamoDB table; a second function serves the catalog as an HTML page at a public Function URL. Built in the Console in five chapters, then imported into Terraform with Terraformer |

---

[⬅ Previous: 3.06 Containers: ECR, ECS & Fargate](../3.06-containers/README.md) | [🏠 Home](../README.md) | [Next: 3.07 Advanced VPC ➡](../3.07-advanced-vpc/README.md)

---
## Contact

For questions or feedback, feel free to reach out:

- **Email**: eyal@levys.co.il
- **GitHub**: [https://github.com/elevy99927](https://github.com/elevy99927)
