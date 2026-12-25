# 5.01 Install Terraform

**▶ Video walkthrough** (4 min):

[![Video: Terraform – Install Terraform on macOS, Windows and Linux](https://img.youtube.com/vi/Dd8pARzyJqE/maxresdefault.jpg)](https://youtu.be/Dd8pARzyJqE)

Terraform describes your infrastructure as code: you write the AWS resources you want in `.tf` files, and Terraform creates, changes and deletes them for you. This chapter installs it. Several chapters (2.04 before this one, and 3.03, 3.05, 3.06 and 3.08 after it) include a Terraform version of their lab next to the Console steps, and with Terraform installed you can run that code. The Terraform language and its commands are taught in [5.02 Terraform Basic Commands](../5.02-terraform-basic-commands/README.md), at the end of the course.

The commands below come from HashiCorp's official page, [Install Terraform](https://developer.hashicorp.com/terraform/install). Check it for other systems and for the latest version (1.17.0 at the time of writing).

## Install (choose your system)

Follow only the part for your own system.

**macOS (Homebrew)**

With [Homebrew](https://brew.sh) already installed:

```bash
brew tap hashicorp/tap
brew install hashicorp/tap/terraform
```

To update later: `brew upgrade hashicorp/tap/terraform`.

**Windows**

1. Download the zip for your computer from the [install page](https://developer.hashicorp.com/terraform/install): **AMD64** for most PCs, **ARM64** for Arm laptops.
2. Unzip it. It contains a single file, `terraform.exe`. Move it to a folder such as `C:\terraform`.
3. Add the folder to your `PATH`: in the Start menu, open **Edit environment variables for your account**. Under **User variables**, select **Path → Edit → New**, enter `C:\terraform`, and choose **OK**.
4. Open a **new** terminal (PowerShell or Command Prompt), so it reads the new `PATH`.

**Linux: Ubuntu / Debian**

```bash
wget -O - https://apt.releases.hashicorp.com/gpg | sudo gpg --dearmor -o /usr/share/keyrings/hashicorp-archive-keyring.gpg
echo "deb [arch=$(dpkg --print-architecture) signed-by=/usr/share/keyrings/hashicorp-archive-keyring.gpg] https://apt.releases.hashicorp.com $(grep -oP '(?<=UBUNTU_CODENAME=).*' /etc/os-release || lsb_release -cs) main" | sudo tee /etc/apt/sources.list.d/hashicorp.list
sudo apt update && sudo apt install terraform
```

If apt also installs other packages, such as `git`, it asks *Do you want to continue? [Y/n]*. Type **Y**.

**Linux: Amazon Linux (EC2 and AWS CloudShell)**

```bash
sudo yum install -y yum-utils shadow-utils
sudo yum-config-manager --add-repo https://rpm.releases.hashicorp.com/AmazonLinux/hashicorp.repo
sudo yum install -y terraform
```

> **AWS CloudShell** keeps only your home directory between sessions. Terraform is installed outside it, so run these three commands again when you start a new session.

## Verify

```bash
terraform -version
```

```text
Terraform v1.17.0
on darwin_arm64
```

The version and platform depend on your computer (`linux_amd64`, `windows_amd64`, …). If you see `command not found` (or *not recognized* on Windows), open a new terminal; on Windows, also check the `PATH` step.

---

[⬅ Previous: 2.04 VPC and Networking](../../2.04-vpc-and-networking/README.md) | [🏠 Home](../../README.md) | [Next: 3.01 Compute: Amazon EC2 ➡](../../3.01-ec2/README.md)

---
## Contact

For questions or feedback, feel free to reach out:

- **Email**: eyal@levys.co.il
- **GitHub**: [https://github.com/elevy99927](https://github.com/elevy99927)
