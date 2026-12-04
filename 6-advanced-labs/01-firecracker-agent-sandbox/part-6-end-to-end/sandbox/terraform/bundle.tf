# The host's runtime bundle: ../host packed into one zip, uploaded to the artifacts bucket under its own hash.
# User data carries only the key and the hash. A change to ../host changes the hash, so the host is replaced.
data "archive_file" "bundle" {
  type             = "zip"
  source_dir       = "${path.module}/../host"
  output_path      = "${path.module}/.build/sandbox-bundle.zip"
  output_file_mode = "0644" # the same bytes on every machine, whatever the files' modes are here
  excludes         = ["**/__pycache__/**", "**/*.pyc", "**/.DS_Store", "tests/**"]
}

resource "aws_s3_object" "bundle" {
  bucket      = aws_s3_bucket.artifacts.id
  key         = "bootstrap/sandbox-${data.archive_file.bundle.output_sha256}.zip"
  source      = data.archive_file.bundle.output_path
  source_hash = data.archive_file.bundle.output_base64sha256

  depends_on = [aws_s3_bucket_policy.artifacts, aws_s3_bucket_server_side_encryption_configuration.artifacts]
}
