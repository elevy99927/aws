# The Firecracker host: KVM inside the instance, no inbound rule, no Docker. It wears the platform's client label,
# so the platform accepts its three ports from it.
locals {
  # Everything the host needs to know, in one file (/etc/sandbox/config.json). It's in user data, so a change
  # here, a new platform address for example, shows in plan as a replacement of the host.
  host_config = {
    deployment          = var.deployment
    region              = var.region
    client_name         = var.client_name
    table               = aws_dynamodb_table.ledger.name
    bucket              = aws_s3_bucket.artifacts.bucket
    wake_document       = aws_ssm_document.wake.name
    rerun_document      = aws_ssm_document.rerun.name
    tap_slots           = var.tap_slots
    max_concurrent_jobs = var.max_concurrent_jobs
    repos               = var.repos
    review_model        = var.review_model
    summary_model       = var.summary_model
    status_context      = var.status_context
    matrix_invites      = var.matrix_invites
    github_token_param  = local.github_token_param
    log_group_prefix    = "/${var.deployment}/"
    platform = {
      deployment       = var.platform_deployment
      contract_version = local.platform["contract-version"]
      private_ip       = local.platform["private-ip"]
      hostname         = local.platform["hostname"]
      ports            = local.platform_ports
      parameter_prefix = "${local.platform_prefix}/"
    }
  }
}

resource "aws_instance" "host" {
  ami                    = var.ami_id
  instance_type          = var.instance_type
  subnet_id              = aws_subnet.sandbox.id
  vpc_security_group_ids = [aws_security_group.host.id, local.platform["client-sg-id"]]
  iam_instance_profile   = aws_iam_instance_profile.host.name

  cpu_options {
    nested_virtualization = "enabled"
  }

  # IMDSv2, one hop, no IPv6 endpoint. On the host, a firewall rule by user lets only root, the supervisor, the
  # publisher and the chat bot reach it; guests have no route to it at all.
  metadata_options {
    http_endpoint               = "enabled"
    http_tokens                 = "required"
    http_put_response_hop_limit = 1
    http_protocol_ipv6          = "disabled"
    instance_metadata_tags      = "disabled"
  }

  # The Ubuntu archive, two base images, a sparse disk copy per guest, and the guests' Docker images.
  root_block_device {
    volume_size           = var.root_volume_size
    volume_type           = "gp3"
    iops                  = 6000 # every run copies a guest disk of a few GB: faster than the default 3000 / 125 MB/s
    throughput            = 500
    encrypted             = true
    delete_on_termination = true
  }

  user_data_base64 = base64gzip(templatefile("${path.module}/user-data.sh.tftpl", {
    region = var.region
    bucket = aws_s3_bucket.artifacts.bucket
    key    = aws_s3_object.bundle.key
    sha256 = data.archive_file.bundle.output_sha256
    config = jsonencode(local.host_config)
  }))
  user_data_replace_on_change = true

  tags = { Name = "${local.name}-host" }

  depends_on = [
    terraform_data.contract,
    aws_iam_role_policy.host,
    aws_iam_role_policy.ssm_agent,
    aws_route_table_association.sandbox,
  ]
}
