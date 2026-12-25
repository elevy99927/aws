# 3.01 Compute: Amazon EC2

## Chapter Contents

| # | Lab | Steps |
|---|-----|-------|
| 1 | **Launch Your First EC2 Instance** – the *Launch an instance* page, step by step: AMI, instance type and the Free Tier, a key pair, network settings and storage | [Lab 1](lab-1.md) · [Solution](lab-1-solution.md) · [▶ Video](https://youtu.be/guJMkW6rb7g) |
| 2 | **Connect with SSH, Run a Container, and Clean Up** – SSH with your key, open port 80, install Docker, run `elevy99927/color:blue`, browse to it, then stop and terminate the instance | [Lab 2](lab-2.md) · [Solution](lab-2-solution.md) · [▶ Video](https://youtu.be/paAiY6g03wQ) |
| 3 | **EC2 or Containers? From Virtual Machines to Firecracker MicroVMs** (theory) – VMs, containers and microVMs, KVM, Firecracker's architecture, VirtIO, the boot, and how AWS Lambda uses it | [Read](EC2-or-Containers.md) · [▶ Video](https://youtu.be/fPMxxSC3wiM) |
| 4 | **Firecracker Lab: Run Your Own MicroVM** – nested virtualization on `m7i-flex.large`, Firecracker v1.17.0, a guest kernel and a BusyBox rootfs, the API, an HTTP app, pause/resume and a snapshot | [Walkthrough](firecracker-lab-walkthrough.md) · [▶ Video](https://youtu.be/65BVRBkMyGU) |

Rows 3 and 4 belong to the optional [Advanced Track](../README.md#advanced-track). On a first pass through the course, do Labs 1 and 2 and continue to the next chapter.

Before you start: the network from [2.04 VPC and Networking – Lab 1](../2.04-vpc-and-networking/lab-1.md) (`ecs-vpc`), or a default VPC.

![lab-ec2 (t3.micro, Amazon Linux 2023) in ecs-public-1a of ecs-vpc, inside the security group lab-ec2-sg, with an 8 GiB gp3 root volume and a Docker container on port 80](images/ec2-labs.jpg)

<sub>Diagram source: [images/ec2-labs.drawio](images/ec2-labs.drawio) (open it in [draw.io](https://app.diagrams.net) to edit)</sub>

---

## Topics

- EC2 basics – instances, instance types and families, AMIs, key pairs
- Launching and managing an instance – start, stop, reboot, terminate, instance states
- Security Groups – basic SSH rule (allow SSH from **your IP** only)
- User data – bootstrap an instance: install Docker and run NGINX
- Advanced Security Group – allow HTTP from `0.0.0.0/0`
- AMIs – create an AMI from an instance, launch a new instance from the AMI
- EBS snapshots – manual snapshots, scheduled snapshots (Amazon Data Lifecycle Manager), cleanup

---

[⬅ Previous: 5.01 Install Terraform](../5-terraform/5.01-install-terraform/README.md) | [🏠 Home](../README.md) | [Next: 3.02 Storage: EBS & EFS ➡](../3.02-storage/README.md)

---
## Contact

For questions or feedback, feel free to reach out:

- **Email**: eyal@levys.co.il
- **GitHub**: [https://github.com/elevy99927](https://github.com/elevy99927)
