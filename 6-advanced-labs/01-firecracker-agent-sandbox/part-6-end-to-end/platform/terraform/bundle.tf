# The host's runtime bundle: ../host packed into one zip, uploaded under its own hash. User data carries only the
# key and the hash (it's limited to 16 KB). A change to ../host changes the hash, so the host is replaced.
data "archive_file" "bundle" {
  type             = "zip"
  source_dir       = "${path.module}/../host"
  output_path      = "${path.module}/.build/platform-bundle.zip"
  output_file_mode = "0644" # the same bytes on every machine, whatever the files' modes are here
  excludes         = ["**/__pycache__/**", "**/*.pyc", "**/.DS_Store", "tests/**"]
}

resource "aws_s3_bucket" "bundle" {
  bucket_prefix = "${local.name}-bundle-"
  force_destroy = true # holds only copies of ../host
}

resource "aws_s3_bucket_public_access_block" "bundle" {
  bucket                  = aws_s3_bucket.bundle.id
  block_public_acls       = true
  block_public_policy     = true
  ignore_public_acls      = true
  restrict_public_buckets = true
}

resource "aws_s3_bucket_ownership_controls" "bundle" {
  bucket = aws_s3_bucket.bundle.id
  rule {
    object_ownership = "BucketOwnerEnforced"
  }
}

resource "aws_s3_bucket_server_side_encryption_configuration" "bundle" {
  bucket = aws_s3_bucket.bundle.id
  rule {
    apply_server_side_encryption_by_default {
      sse_algorithm = "AES256"
    }
  }
}

resource "aws_s3_bucket_policy" "bundle" {
  bucket = aws_s3_bucket.bundle.id
  policy = jsonencode({
    Version = "2012-10-17"
    Statement = [{
      Sid       = "TLSOnly"
      Effect    = "Deny"
      Principal = "*"
      Action    = "s3:*"
      Resource  = [aws_s3_bucket.bundle.arn, "${aws_s3_bucket.bundle.arn}/*"]
      Condition = { Bool = { "aws:SecureTransport" = "false" } }
    }]
  })
  depends_on = [aws_s3_bucket_public_access_block.bundle]
}

resource "aws_s3_object" "bundle" {
  bucket      = aws_s3_bucket.bundle.id
  key         = "bootstrap/platform-${data.archive_file.bundle.output_sha256}.zip"
  source      = data.archive_file.bundle.output_path
  source_hash = data.archive_file.bundle.output_base64sha256
}
