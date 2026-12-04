# The platform's contract (platform/terraform/contract.tf): plain String parameters only. Terraform never reads a
# SecureString here; the host reads its own client's tokens at boot. If the platform isn't applied yet, plan fails
# with "parameter not found": apply the platform first.
locals {
  platform_prefix = "/${var.platform_deployment}"
  contract_fields = ["contract-version", "vpc-id", "route-table-id", "client-sg-id", "private-ip", "hostname", "ports", "models", "clients"]
  known_contracts = ["1"]
}

data "aws_ssm_parameter" "platform" {
  for_each        = toset(local.contract_fields)
  name            = "${local.platform_prefix}/${each.key}"
  with_decryption = false
}

locals {
  platform         = { for k, p in data.aws_ssm_parameter.platform : k => p.insecure_value }
  platform_ports   = jsondecode(local.platform["ports"])
  platform_models  = jsondecode(local.platform["models"])
  platform_clients = jsondecode(local.platform["clients"])
  me_on_platform   = lookup(local.platform_clients, var.client_name, null)
}

# Plan stops here, with a clear message, if the two roots don't agree.
resource "terraform_data" "contract" {
  input = {
    version = local.platform["contract-version"]
    ip      = local.platform["private-ip"]
  }
  lifecycle {
    precondition {
      condition     = contains(local.known_contracts, local.platform["contract-version"])
      error_message = "The platform publishes contract version ${local.platform["contract-version"]}; this root knows ${join(", ", local.known_contracts)}."
    }
    precondition {
      condition     = alltrue([for p in data.aws_ssm_parameter.platform : p.type == "String"])
      error_message = "Every contract parameter must be a plain String."
    }
    precondition {
      condition     = local.me_on_platform != null
      error_message = "The platform has no client named ${var.client_name}. Add it to the platform's clients input and apply the platform."
    }
    precondition {
      condition     = alltrue([for m in [var.review_model, var.summary_model] : contains(local.platform_models, m)])
      error_message = "review_model and summary_model must be aliases the platform offers: ${join(", ", local.platform_models)}."
    }
    precondition {
      condition     = local.me_on_platform == null ? true : alltrue([for m in [var.review_model, var.summary_model] : contains(local.me_on_platform.models, m)])
      error_message = "The platform doesn't let client ${var.client_name} use both review_model and summary_model."
    }
    precondition {
      condition     = local.me_on_platform == null ? true : local.me_on_platform.chat
      error_message = "The platform has chat turned off for client ${var.client_name}; the sandbox needs a chat bot."
    }
  }
}
