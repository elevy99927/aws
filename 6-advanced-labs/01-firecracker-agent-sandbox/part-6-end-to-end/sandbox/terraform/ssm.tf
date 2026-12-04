# Two Command documents, one checked parameter each. Run Command runs as root: each document calls a root-owned
# wrapper in the bundle (host/bin) that checks SSM_runId and drops to the unprivileged sandbox user.
resource "aws_ssm_document" "wake" {
  name            = "${local.name}-wake"
  document_type   = "Command"
  document_format = "YAML"
  content         = file("${path.module}/ssm/wake.yaml")
}

resource "aws_ssm_document" "rerun" {
  name            = "${local.name}-rerun"
  document_type   = "Command"
  document_format = "YAML"
  content         = file("${path.module}/ssm/rerun.yaml")
}
