# Part 4: Four Ways to Access AWS

*1.02 Cloud Models*, Part 4 of 4. [⬅ Part 3](PART3.md) | [Chapter overview](README.md)

There are four ways to work with AWS. They all reach the same services through their APIs. Which one you use depends on who is asking: a person, a script, a program, or a repository.

![Four ways to access AWS](images/four-ways.jpg)

| Way | What it is | Who uses it |
|---|---|---|
| **AWS Management Console** | The web interface | A person, clicking in a browser |
| **AWS CLI** | The command line interface: a single tool to manage AWS services from a terminal, and to automate them in scripts | A person in a terminal, or a script |
| **AWS SDKs** | Libraries for your programming language, such as Python (Boto3), Java or JavaScript, so your code can talk to AWS directly | An application |
| **Infrastructure as code** | You describe the end state in text files, keep them in Git, and a tool builds it: for example **AWS CloudFormation** or **Terraform**. The AWS CDK lets you write the same thing in a programming language, and deploys through CloudFormation. | A repository, through a pipeline or a person |

With infrastructure as code you don't create resources one by one, so you can build the same environment the same way every time, with the change history in Git.

They work together. You can run CloudFormation from the CLI, for example. The hands-on chapters of this course use all four. [Getting Started](../../00-getting-started/README.md) sets up the Console and the CLI.

## Check yourself

1. Which way fits code inside your Python application that uploads files to Amazon S3?
2. You want the same environment created the same way every time, with the change history in Git. Which way fits?
3. Do the Console and the CLI reach different AWS services?

<details>
<summary>Answers</summary>

1. **An AWS SDK**, here the SDK for Python (Boto3).
2. **Infrastructure as code**, for example AWS CloudFormation or Terraform.
3. **No.** All four ways reach the same services through their APIs.

</details>

[⬅ Part 3](PART3.md) | [Chapter overview](README.md) | [Next chapter: 1.03 Shared Responsibility Model ➡](../1.03-shared-responsibility-model/README.md)
