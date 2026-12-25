# 5.02 Terraform Basic Commands

## Chapter Contents

| # | Lab | Steps |
|---|-----|-------|
| 1 | **Built-in Functions in `terraform console`** – try Terraform's built-in functions at an interactive prompt: numbers, Base64, text, lists, maps and CIDR ranges. No AWS account and no files needed | [Lab 1](tf-lab-1.md) · [Solution](tf-lab-1-solution.md) · [▶ Video](https://youtu.be/1il7nk5QQck) |
| 2 | **Create an EC2 Instance with Terraform** – `vars.tf` with an AMI map, the AWS provider and an `aws_instance` in the default VPC; `init`, `plan` and `apply`, a change in place and a replacement, and what `destroy` deletes | [Lab 2](tf-lab-2.md) · [Solution](tf-lab-2-solution/README.md) · [▶ Video](https://youtu.be/P-M8K8cQGtU) |
| 3 | **A VPC, a Subnet, Two EC2 Instances and an S3 Bucket** – your own VPC and subnet, two instances in it and a bucket, connected to each other; the order Terraform creates them in, and what's still missing to reach the instances | [Lab 3](tf-lab-3.md) · [Solution](tf-lab-3-solution/README.md) · [▶ Video](https://youtu.be/EIau_UQC79M) |
| 4 | **Outputs and Provisioners** – a way in (key pair, public IP, internet gateway, route and security group), `local-exec` that saves the IPs to `LAB-IPS.txt`, outputs, and SSH from your computer | [Lab 4](tf-lab-4.md) · [Solution](tf-lab-4-solution/README.md) · [▶ Video](https://youtu.be/YUaLD6m2EBI) |
| 5 | **Remote State in S3, with a DynamoDB Lock** – move the state to a versioned S3 bucket (`terraform init -migrate-state`), lock it with a DynamoDB table, watch a second command refused, and `force-unlock` | [Lab 5](tf-lab-5.md) · [Solution](tf-lab-5-solution/README.md) · [▶ Video](https://youtu.be/BsQvI3YA7bs) |
| 6 | **User Data and remote-exec** – install nginx at first boot with user data, open HTTP from your IP, and check it over SSH with a `remote-exec` provisioner | [Lab 6](tf-lab-6.md) · [Solution](tf-lab-6-solution/README.md) |
| 7 | **Templates** – turn the user-data script into a template: `templatefile()` fills in a server name and a value from another resource, so each instance gets its own script | [Lab 7](tf-lab-7.md) · [Solution](tf-lab-7-solution/README.md) · [▶ Video](https://youtu.be/1fkFnuseZcI) |

Before you start: [5.01 Install Terraform](../5.01-install-terraform/README.md).

## From a shell variable to a Terraform variable

A shell variable named `TF_VAR_<name>` gives a value to the Terraform variable `<name>`, which the code reads as `var.<name>`:

![export TF_VAR_AWS_ACCESS_KEY=Aa123456 in the shell; Terraform removes the TF_VAR_ prefix and finds variable "AWS_ACCESS_KEY" in vars.tf; the provider block in main.tf reads it as var.AWS_ACCESS_KEY, which is "Aa123456". Without the variable block, Terraform ignores TF_VAR_AWS_ACCESS_KEY; without a value and no default, terraform plan asks: Enter a value](images/tf-var-flow.jpg)

<sub>Diagram source: [images/tf-var-flow.drawio](images/tf-var-flow.drawio) (open it in [draw.io](https://app.diagrams.net) to edit)</sub>

---

[⬅ Previous: 4.05 Support Plans & Course Review](../../4.05-support-plans-and-review/README.md) | [🏠 Home](../../README.md) | [Next: Floci: AWS on Your Computer ➡](../../floci/README.md)

---
## Contact

For questions or feedback, feel free to reach out:

- **Email**: eyal@levys.co.il
- **GitHub**: [https://github.com/elevy99927](https://github.com/elevy99927)
