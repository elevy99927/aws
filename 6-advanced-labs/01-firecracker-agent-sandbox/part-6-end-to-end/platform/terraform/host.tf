# The platform host. No inbound rule from the internet; clients reach three ports through the client label
# (security.tf), and people reach it with SSM Session Manager only.
resource "aws_instance" "platform" {
  ami                    = var.ami_id
  instance_type          = var.instance_type
  subnet_id              = aws_subnet.platform.id
  private_ip             = var.private_ip
  vpc_security_group_ids = [aws_security_group.platform.id]
  iam_instance_profile   = aws_iam_instance_profile.platform.name

  # IMDSv2 only, one hop: a container on a Docker bridge can't reach it. The IPv6 endpoint stays off. On the host,
  # a firewall rule by user lets only root and LiteLLM's user reach it.
  metadata_options {
    http_endpoint               = "enabled"
    http_tokens                 = "required"
    http_put_response_hop_limit = 1
    http_protocol_ipv6          = "disabled"
    instance_metadata_tags      = "disabled"
  }

  root_block_device {
    volume_size           = var.root_volume_size
    volume_type           = "gp3"
    encrypted             = true
    delete_on_termination = true
  }

  # Stage 0 only: fetch the bundle by its hash and hand over to platform-bootstrap.service. A changed bundle,
  # address or data volume changes user data, and user_data_replace_on_change makes that a replacement; without
  # it, Terraform would stop and start the instance and the new user data would never run.
  user_data_base64 = base64gzip(templatefile("${path.module}/user-data.sh.tftpl", {
    region         = var.region
    bucket         = aws_s3_bucket.bundle.bucket
    key            = aws_s3_object.bundle.key
    sha256         = data.archive_file.bundle.output_sha256
    deployment     = var.deployment
    private_ip     = var.private_ip
    hostname       = local.hostname
    data_volume_id = aws_ebs_volume.data.id
    bedrock_region = var.bedrock_region
    models         = jsonencode(var.models)
    chat_enabled   = var.chat_enabled
  }))
  user_data_replace_on_change = true

  tags = { Name = "${local.name}-host" }

  # The default for a replacement is destroy first, then create, which the fixed private address needs.
  # Don't add create_before_destroy here.
  lifecycle {
    precondition {
      condition     = cidrsubnet("${var.private_ip}/${split("/", var.subnet_cidr)[1]}", 0, 0) == var.subnet_cidr
      error_message = "private_ip ${var.private_ip} is not inside subnet_cidr ${var.subnet_cidr}."
    }
    precondition {
      condition = !contains([
        cidrhost(var.subnet_cidr, 0), cidrhost(var.subnet_cidr, 1), cidrhost(var.subnet_cidr, 2), cidrhost(var.subnet_cidr, 3), cidrhost(var.subnet_cidr, -1)
      ], var.private_ip)
      error_message = "private_ip: AWS reserves the first four addresses and the last one of a subnet."
    }
  }

  depends_on = [
    aws_iam_role_policy.platform,
    aws_iam_role_policy.ssm_agent,
    aws_route.internet,
  ]
}

# The data volume is its own resource, so replacing the host keeps it. Bootstrap waits for it by its id, formats
# it only when it's blank, and the stack's systemd unit requires the mount.
resource "aws_ebs_volume" "data" {
  availability_zone = aws_subnet.platform.availability_zone
  size              = var.data_volume_size
  type              = "gp3"
  encrypted         = true
  tags              = { Name = "${local.name}-data" }
}

resource "aws_volume_attachment" "data" {
  device_name = "/dev/sdf"
  volume_id   = aws_ebs_volume.data.id
  instance_id = aws_instance.platform.id
  # On a replacement or a destroy, stop the host before the volume is detached, so PostgreSQL and Synapse
  # shut down cleanly instead of losing the disk under them.
  stop_instance_before_detaching = true
}
