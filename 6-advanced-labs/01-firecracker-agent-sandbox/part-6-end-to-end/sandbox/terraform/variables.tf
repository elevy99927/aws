variable "region" {
  type    = string
  default = "us-east-1"
}

# Every name starts with it, and its parameters live under /<deployment>/.
variable "deployment" {
  type    = string
  default = "agents-sandbox"
  validation {
    condition     = can(regex("^[a-z][a-z0-9-]{2,30}$", var.deployment))
    error_message = "deployment: 3 to 31 characters, lower-case letters, digits and -, starting with a letter."
  }
}

# The platform this sandbox uses: its deployment name, and this sandbox's client name in it.
variable "platform_deployment" {
  type    = string
  default = "llm-platform"
}

variable "client_name" {
  type    = string
  default = "agents-sandbox"
}

# Nested virtualization (KVM inside the instance) needs an Intel family that supports it. 4 vCPUs and 16 GiB:
# two review microVMs of 2 vCPUs and 4 GiB each, and room for the host's own services.
variable "instance_type" {
  type    = string
  default = "m7i-flex.xlarge"
}

# A fixed AMI (Ubuntu 24.04), as in the platform root. Changing it replaces the host on purpose.
variable "ami_id" {
  type = string
  validation {
    condition     = can(regex("^ami-[0-9a-z][0-9a-z-]*$", var.ami_id))
    error_message = "ami_id: an AMI id such as ami-0123456789abcdef0."
  }
}

# Empty: the first Availability Zone that offers instance_type.
variable "availability_zone" {
  type    = string
  default = null
}

# This host's subnet, inside the platform's VPC.
variable "subnet_cidr" {
  type    = string
  default = "10.40.1.0/24"
  validation {
    condition     = can(cidrnetmask(var.subnet_cidr)) && cidrsubnet(var.subnet_cidr, 0, 0) == var.subnet_cidr
    error_message = "subnet_cidr: an IPv4 CIDR block with no host bits set."
  }
}

variable "root_volume_size" {
  type    = number
  default = 60
}

# TAPs made in advance on the host (tap0 ... tapN-1), one microVM each.
variable "tap_slots" {
  type    = number
  default = 4
  validation {
    condition     = var.tap_slots >= 1 && var.tap_slots <= 10 && floor(var.tap_slots) == var.tap_slots
    error_message = "tap_slots: a whole number from 1 to 10."
  }
}

# Jobs at once. A job that finds them all busy ends with "no free slot"; nothing waits in a queue.
variable "max_concurrent_jobs" {
  type    = number
  default = 2
  validation {
    condition     = var.max_concurrent_jobs >= 1 && var.max_concurrent_jobs <= var.tap_slots && floor(var.max_concurrent_jobs) == var.max_concurrent_jobs
    error_message = "max_concurrent_jobs: a whole number from 1 to tap_slots."
  }
}

# The repositories the webhook accepts (owner/name). A delivery from any other repository is rejected.
variable "repos" {
  type    = list(string)
  default = ["elevy99927/fc-agents-sample"]
  validation {
    condition     = length(var.repos) > 0 && alltrue([for r in var.repos : can(regex("^[A-Za-z0-9_.-]+/[A-Za-z0-9_.-]+$", r))])
    error_message = "repos: at least one, each owner/name."
  }
}

# Model aliases on the platform. Checked against the platform's list at plan time (platform.tf).
variable "review_model" {
  type    = string
  default = "review-model"
}

variable "summary_model" {
  type    = string
  default = "summary-model"
}

# Who is invited to each run's chat room, per repository: Matrix user ids such as @eyal:platform.internal.
variable "matrix_invites" {
  type    = map(list(string))
  default = {}
  validation {
    condition     = alltrue(flatten([for users in values(var.matrix_invites) : [for u in users : can(regex("^@[a-z0-9._=/-]+:[A-Za-z0-9.-]+$", u))]]))
    error_message = "matrix_invites: Matrix user ids, such as @eyal:platform.internal."
  }
}

# The commit status context the host sets on GitHub (the same as Parts 4 and 5).
variable "status_context" {
  type    = string
  default = "fc-agents/scan"
}

variable "artifact_retention_days" {
  type    = number
  default = 14
}

variable "log_retention_days" {
  type    = number
  default = 7
}
