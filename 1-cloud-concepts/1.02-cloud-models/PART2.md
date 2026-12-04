# Part 2: Deployment Models

*1.02 Cloud Models*, Part 2 of 4. [⬅ Part 1](PART1.md) | [Chapter overview](README.md) | [Part 3 ➡](PART3.md)

The service model says how much the provider does for you. The **deployment model** says where the cloud runs, and who it's for. NIST defines four: public, private, hybrid and community.

![Public, private, hybrid and multicloud](images/deployment-models.jpg)

## Public and private

| | Public cloud | Private cloud |
|---|---|---|
| **NIST definition** | Provisioned for open use by the general public; it exists on the premises of the cloud provider | Provisioned for exclusive use by a single organization; it may exist on or off premises |
| **Who owns and runs it** | The provider | The organization itself, or a third party that hosts it |
| **Who else uses it** | Many customers share it, kept separate from each other | Nobody: it is dedicated to one organization |
| **Why choose it** | The advantages from [1.01, Part 2](../1.01-what-is-cloud-computing/PART2.md), without owning any hardware | Dedicated resources, used by you alone, or specific regulatory requirements |
| **Examples** | AWS, Microsoft Azure, Google Cloud | A cloud platform in the company's own data center, or one hosted for it |

AWS lists its own three options as cloud, hybrid, and private cloud (on-premises). NIST is wider: a private cloud may also run off premises, at a third party.

> **A private cloud is still a cloud.** The five characteristics from [1.01, Part 1](../1.01-what-is-cloud-computing/PART1.md) apply to it too. A few virtual machines in a server room aren't a private cloud.

### A name people mix up: Amazon VPC

An **Amazon VPC** (virtual private cloud) is your own isolated network inside AWS. It's private, but it runs in the public cloud, so it is not a private cloud in the NIST sense.

## Hybrid, multicloud and community

- **Hybrid cloud (AWS):** connects resources in the cloud with resources that aren't in the cloud. AWS says the most common case is the cloud plus your existing on-premises infrastructure.
- **Hybrid cloud (NIST):** stricter. Two or more separate clouds (private, community or public) that stay separate but are bound together, so data and applications can move between them.
- **Multicloud:** you use services from more than one cloud provider, for example AWS and Azure. It's a strategy, not a NIST model.
- **Community cloud:** shared by several organizations with the same needs, such as the same compliance rules. It is the fourth NIST model; AWS's own list doesn't include it.

The two can go together. A company that connects its own data center with workloads on AWS and Azure is hybrid and multicloud at the same time.

| | What it describes | Example |
|---|---|---|
| **Service model** | How much the provider runs for you | IaaS, PaaS, SaaS, serverless |
| **Deployment model** | Where the cloud runs, and who it's for | Public, private, hybrid, community |

The two are separate choices: an IaaS service can run in a public or a private cloud.

## Check yourself

1. A hospital keeps patient records in its own data center and runs its public website on AWS, with a network link between the two. Which deployment model is this? Is it multicloud?
2. Is an Amazon VPC a private cloud in the NIST sense?
3. A company puts a few virtual machines in its server room, and the IT team creates each one by hand when someone sends a request. Is that a private cloud?

<details>
<summary>Answers</summary>

1. **Hybrid cloud:** its own infrastructure connected to a public cloud. **It is not multicloud**, because multicloud means using more than one cloud provider.
2. **No.** A VPC is an isolated network, but it runs in the public cloud.
3. **No.** A private cloud still needs the five characteristics, for example on-demand self-service. Here a person has to create every machine.

</details>

[⬅ Part 1](PART1.md) | [Chapter overview](README.md) | [Part 3: Hybrid Cloud on AWS ➡](PART3.md)
