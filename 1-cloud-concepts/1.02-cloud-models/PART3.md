# Part 3: Hybrid Cloud on AWS

*1.02 Cloud Models*, Part 3 of 4. [⬅ Part 2](PART2.md) | [Chapter overview](README.md) | [Part 4 ➡](PART4.md)

Hybrid on AWS comes in two steps: **connect** your network to AWS, or **extend** AWS into your building, or closer to your users.

## Connect: Site-to-Site VPN and Direct Connect

![Site-to-Site VPN and Direct Connect](images/hybrid-connect.jpg)

A **VPN** (virtual private network) is an encrypted tunnel through another network.

| | AWS Site-to-Site VPN | AWS Direct Connect |
|---|---|---|
| **The path** | Your network to your VPC, usually over the internet | A private network path to AWS that doesn't go over the public internet |
| **How it's built** | An IPsec VPN connection. Each connection comes with two tunnels, for redundancy. | Your network meets AWS at a **Direct Connect location** over a standard Ethernet fiber-optic cable, often through a partner |
| **Encrypted** | Yes, IPsec | **Not by default** |

> **Private doesn't mean encrypted.** Direct Connect doesn't encrypt your traffic by default. If you need both, run a Site-to-Site VPN over Direct Connect. AWS says that gives a more consistent network experience than a VPN over the internet.

## Extend: AWS in your building, or near it

![AWS Outposts and AWS Local Zones](images/hybrid-extend.jpg)

VPN and Direct Connect connect you to AWS. They don't bring AWS into your building.

- **AWS Outposts:** AWS hardware in your data center, as racks or as single servers. AWS owns and manages it, and operates it as part of an AWS Region. You provide the space, the power, and a network connection back to the Region (the *service link*). Companies use it when they need to process data locally, or need very low **latency**: the delay between a request and its answer.
- **AWS Local Zones:** sometimes you don't need AWS in your building, just closer to your users. A Local Zone extends a Region, with selected services, into a city near them. It is AWS's site, not yours: it's still the public cloud, just closer. AWS names low latency, data residency (rules about where data must be stored) and hybrid migrations as its uses.

**More hybrid options, for later chapters:**

- **Amazon EKS Hybrid Nodes:** your own on-premises machines join a Kubernetes cluster whose control plane AWS manages in the Region.
- **Amazon ECS Anywhere:** registers an on-premises server or virtual machine to an Amazon ECS cluster.
- **Amazon EKS Anywhere:** Kubernetes software that you run and manage yourself, and that can run with no connection to AWS.

## Check yourself

1. What is the main difference between AWS Site-to-Site VPN and AWS Direct Connect? Which one encrypts traffic by default?
2. Who owns and operates the hardware of an AWS Outpost that stands in your data center?
3. A company opens an EC2 instance in a Local Zone near its users. Is that a hybrid cloud?

<details>
<summary>Answers</summary>

1. **Site-to-Site VPN** is an IPsec-encrypted connection, usually over the internet. **Direct Connect** is a private path that bypasses the internet, and it **doesn't encrypt traffic by default**. You can run a VPN over it.
2. **AWS.** It owns, operates, monitors and manages it as part of a Region. You provide the site, the power and the network.
3. **Not by itself.** A Local Zone is an AWS site, an extension of a Region. It is the public cloud, closer to the users.

</details>

[⬅ Part 2](PART2.md) | [Chapter overview](README.md) | [Part 4: Four Ways to Access AWS ➡](PART4.md)
