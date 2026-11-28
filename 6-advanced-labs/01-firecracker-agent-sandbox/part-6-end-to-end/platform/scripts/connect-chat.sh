#!/bin/bash
# Opens the chat rooms on your computer: one SSM port-forward to the gateway's loopback listener on the platform
# host, which serves Element Web and passes only the Matrix client routes to Synapse. Then open
# http://localhost:8080. Needs the AWS CLI and session-manager-plugin. Ctrl+C closes it.
#   ./connect-chat.sh <platform instance id>
set -euo pipefail
INSTANCE=${1:?usage: $0 <platform instance id>}
aws ssm start-session --target "$INSTANCE" \
  --document-name AWS-StartPortForwardingSession \
  --parameters '{"portNumber":["8080"],"localPortNumber":["8080"]}'
