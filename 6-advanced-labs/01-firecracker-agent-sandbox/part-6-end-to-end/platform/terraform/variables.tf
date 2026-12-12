variable "region" {
  type    = string
  default = "us-east-1"
}

# Every name starts with it, and the parameters live under /<deployment>/. Clients find the platform by this name.
variable "deployment" {
  type    = string
  default = "llm-platform"
  validation {
    condition     = can(regex("^[a-z][a-z0-9-]{2,30}$", var.deployment))
    error_message = "deployment: 3 to 31 characters, lower-case letters, digits and -, starting with a letter."
  }
}

# 2 vCPUs and 8 GiB: LiteLLM, PostgreSQL, Synapse and the small services (memory budget in the README).
variable "instance_type" {
  type    = string
  default = "t3.large"
}

# A fixed AMI, so a plan never changes because Canonical published a new image. scripts/latest-ami.sh prints the
# current Ubuntu 24.04 one; changing this value replaces the host on purpose (the data volume stays).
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

variable "vpc_cidr" {
  type    = string
  default = "10.40.0.0/16"
  validation {
    condition     = can(cidrnetmask(var.vpc_cidr))
    error_message = "vpc_cidr: an IPv4 CIDR block."
  }
}

variable "subnet_cidr" {
  type    = string
  default = "10.40.0.0/24"
  validation {
    condition     = can(cidrnetmask(var.subnet_cidr)) && cidrsubnet(var.subnet_cidr, 0, 0) == var.subnet_cidr
    error_message = "subnet_cidr: an IPv4 CIDR block with no host bits set."
  }
}

# Fixed, so clients and the certificate don't change when the host is replaced.
variable "private_ip" {
  type    = string
  default = "10.40.0.10"
  validation {
    condition     = cidrsubnet("${var.private_ip}/32", 0, 0) == "${var.private_ip}/32"
    error_message = "private_ip: one IPv4 address."
  }
}

variable "root_volume_size" {
  type    = number
  default = 30
}

# PostgreSQL, Synapse, the issuer's records, the secrets and the CA. It survives a host replacement.
variable "data_volume_size" {
  type    = number
  default = 20
}

variable "bedrock_region" {
  type    = string
  default = "us-east-1"
}

# Model aliases, as clients see them, mapped to Bedrock inference profiles. The cheapest current Claude model
# for both (the Haiku 5.5 US profile). A stronger review model is a one-line change here.
variable "models" {
  type = map(string)
  default = {
    "review-model"  = "us.anthropic.claude-haiku-5-5"
    "summary-model" = "us.anthropic.claude-haiku-5-5"
  }
  validation {
    condition     = length(var.models) > 0 && alltrue([for alias in keys(var.models) : can(regex("^[a-z][a-z0-9-]{1,40}$", alias))])
    error_message = "models: at least one alias; aliases are lower-case letters, digits and -."
  }
}

# The labs that may use the platform. platform-reconcile on the host creates each client's issuer token and
# chat bot, and removes them when the client is removed here.
#   models:           the aliases the client's keys may use
#   key_budget_usd:   the budget of one 15-minute key
#   daily_budget_usd: all of the client's keys together, per day
#   keys_alive:       keys alive at once
#   keys_per_hour:    keys created per hour
#   chat:             whether the client gets a chat bot
variable "clients" {
  type = map(object({
    models           = list(string)
    key_budget_usd   = number
    daily_budget_usd = number
    keys_alive       = optional(number, 4)
    keys_per_hour    = optional(number, 20)
    chat             = optional(bool, true)
  }))
  default = {
    "agents-sandbox" = {
      models           = ["review-model", "summary-model"]
      key_budget_usd   = 0.5
      daily_budget_usd = 5
    }
  }
  validation {
    condition     = alltrue([for name in keys(var.clients) : can(regex("^[a-z][a-z0-9_-]{1,30}$", name)) && name != "platform-health"])
    error_message = "clients: names are lower-case letters, digits, - and _; platform-health is the host's own."
  }
  validation {
    condition     = alltrue(flatten([for c in values(var.clients) : [for m in c.models : contains(keys(var.models), m)]]))
    error_message = "clients: every model a client lists must be an alias in var.models."
  }
  validation {
    condition = alltrue([for c in values(var.clients) :
    c.key_budget_usd > 0 && c.daily_budget_usd >= c.key_budget_usd && c.keys_alive >= 1 && c.keys_per_hour >= c.keys_alive])
    error_message = "clients: budgets above 0, the daily budget at least one key's, keys_per_hour at least keys_alive."
  }
}

# The chat server (Synapse and Element Web). Off until it's built; the gateway's chat port answers 404 meanwhile.
variable "chat_enabled" {
  type    = bool
  default = false
}

variable "log_retention_days" {
  type    = number
  default = 7
}
