# The run ledger: one table, four kinds of item (keys pk / sk).
#   DELIVERY#<guid>       / META       one per GitHub delivery, so a redelivery reuses its run (TTL 30 days)
#   RUN#<run_id>          / META       the run: commits, state, lease, slot, statuses, publication records
#   RUN#<run_id>          / EVT#<nnnn> one chat event, with a delivered flag
#   SHA#<repo>#<sha>      / META       a counter and the newest run for this commit
#
# Two sparse indexes, only to find work; every claim and change is a conditional write on the table itself.
#   by-state     runs that aren't finished: the item carries active_state until it reaches a terminal state
#   publish-due  runs with a publication still to do: publish_due is set until GitHub and the chat are done
resource "aws_dynamodb_table" "ledger" {
  name         = "${local.name}-ledger"
  billing_mode = "PAY_PER_REQUEST"
  hash_key     = "pk"
  range_key    = "sk"

  attribute {
    name = "pk"
    type = "S"
  }
  attribute {
    name = "sk"
    type = "S"
  }
  attribute {
    name = "active_state"
    type = "S"
  }
  attribute {
    name = "created_at"
    type = "S"
  }
  attribute {
    name = "publish_shard"
    type = "S"
  }
  attribute {
    name = "publish_due"
    type = "S"
  }

  global_secondary_index {
    name = "by-state"
    key_schema {
      attribute_name = "active_state"
      key_type       = "HASH"
    }
    key_schema {
      attribute_name = "created_at"
      key_type       = "RANGE"
    }
    projection_type    = "INCLUDE"
    non_key_attributes = ["run_id", "lease_until", "slot"]
  }

  global_secondary_index {
    name = "publish-due"
    key_schema {
      attribute_name = "publish_shard"
      key_type       = "HASH"
    }
    key_schema {
      attribute_name = "publish_due"
      key_type       = "RANGE"
    }
    projection_type = "KEYS_ONLY"
  }

  ttl {
    attribute_name = "expires_at"
    enabled        = true
  }

  server_side_encryption {
    enabled = true # an AWS managed key
  }

  point_in_time_recovery {
    enabled = false # lab data; the artifacts in S3 are the record
  }

  deletion_protection_enabled = false
}
