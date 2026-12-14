#!/usr/bin/env bash
# make-ssh-config.sh
# Creates the file ssh_config with the current IPs of the three servers.
# Why: the IPs change every time the servers are rebuilt, so we read them
# from `terraform output` instead of typing them by hand.
# Usage: ./make-ssh-config.sh   (run it after every `terraform apply`)

# Strict mode, so the script stops at the first problem:
#   -e          stop if any command fails
#   -u          stop if a variable is used but was never set
#   -o pipefail stop if any command inside a pipe (cmd1 | cmd2) fails
set -euo pipefail

# Move to the folder where this script lives (the root of the repository),
# so it works no matter which folder you call it from.
cd "$(dirname "$0")"

# Save the full path of the repository. ssh_config needs full paths to find the key.
REPO="$(pwd)"

# Ask Terraform for the three addresses and store each one in a variable.
# -raw prints only the value, without quotes.
WEB_IP=$(terraform -chdir=terraform output -raw web_public_ip)
WORKER_IP=$(terraform -chdir=terraform output -raw worker_private_ip)
DATA_IP=$(terraform -chdir=terraform output -raw data_private_ip)

# Write the file ssh_config. Everything between "<<CFG" and "CFG" goes into the file,
# and ${...} is replaced by the value of each variable.
cat > ssh_config <<CFG
# Settings shared by every host whose name starts with votingapp-
Host votingapp-*
  # Ubuntu servers on AWS use the user "ubuntu"
  User ubuntu
  # The private key created by Terraform
  IdentityFile ${REPO}/votingapp.pem
  # Offer only this key, not every key on the laptop
  IdentitiesOnly yes
  # Keep the fingerprints of these servers in the repo folder, not in ~/.ssh
  UserKnownHostsFile ${REPO}/.known_hosts
  # Accept the fingerprint of a new server automatically the first time
  StrictHostKeyChecking accept-new
  # Check every 30 seconds that the connection is alive; give up after 3 misses
  ServerAliveInterval 30
  ServerAliveCountMax 3

# The jump host: the only server with a public IP
Host votingapp-web
  HostName ${WEB_IP}

# Private servers: SSH first connects to votingapp-web, then jumps from there
Host votingapp-worker
  HostName ${WORKER_IP}
  ProxyJump votingapp-web

Host votingapp-data
  HostName ${DATA_IP}
  ProxyJump votingapp-web
CFG

# New servers have new fingerprints. Delete the old ones so SSH does not
# show the warning "REMOTE HOST IDENTIFICATION HAS CHANGED".
rm -f .known_hosts

# Show the result
echo "ssh_config written: web=${WEB_IP} worker=${WORKER_IP} data=${DATA_IP}"
