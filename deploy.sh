#!/usr/bin/env bash
# deploy.sh: deploys the voting app on the three servers. Run it from the root of the repository after terraform apply.
#
# What a good deploy script does:
#   - strict mode (set -euo pipefail)
#   - the addresses come from `terraform output`, never typed by hand
#   - the order is: the data machine first, then the worker, then the web machine
#   - a health check after each tier, and a non-zero exit if anything fails
#   - idempotent: running it twice breaks nothing
#
# The application's code is in this repository (vote/, worker/, result/), and every server must run the same code.
#
# How it works: for each tier, deploy.sh sends remote/lib.sh + remote/<tier>.sh through the jump host
# to the server, where they run as root. Each tier script ends with its own health check.
# Usage: ./deploy.sh            (BRANCH=my-branch ./deploy.sh deploys another branch of the repository)
set -euo pipefail
cd "$(dirname "$0")"

# ---------- settings ----------

# The public repository the servers clone, and the branch they run. The servers download
# the code from GitHub, so push your commits before you deploy.
REPO_URL="${REPO_URL:-https://github.com/gabriel-zeta/ironhack-project-1-gabo.git}"
BRANCH="${BRANCH:-main}"

# SSH through the generated ssh_config (jump host, key, keepalive).
# BatchMode makes SSH fail instead of waiting for a password or a question.
SSH=(ssh -F ssh_config -o BatchMode=yes -o ConnectTimeout=15)

# ---------- helpers ----------

# Prints a step title, so the output shows where the deploy is.
step() {
  printf '\n==> %s\n' "$*"
}

# Runs one tier script on one server: remote <ssh host> <tier script> [NAME=value ...].
# The NAME=value pairs become exported variables on the server. Everything travels on stdin,
# so the database password never appears in a command line. The braces make bash read the
# whole script before it starts, so no command inside can swallow the rest of it.
remote() {
  local host="$1" script="$2" pair
  shift 2
  {
    for pair in "$@"; do
      printf 'export %q\n' "$pair"
    done
    echo "{"
    cat remote/lib.sh "$script"
    echo "}"
  } | "${SSH[@]}" "$host" "sudo bash -s"
}

# Retries a command from the laptop: retry <tries> <seconds between tries> <command...>.
retry() {
  local tries="$1" delay="$2" n
  shift 2
  for ((n = 1; n <= tries; n++)); do
    if "$@"; then
      return 0
    fi
    sleep "$delay"
  done
  echo "FAILED after ${tries} tries: $*" >&2
  return 1
}

# ---------- 0. checks before starting ----------

step "checking the tools on this laptop"
for tool in terraform ssh curl openssl; do
  if ! command -v "$tool" >/dev/null; then
    echo "Missing tool: $tool" >&2
    exit 1
  fi
done

# ---------- 1. addresses from terraform output ----------

step "reading addresses from terraform output"
tf_out() {
  terraform -chdir=terraform output -raw "$1"
}
WEB_PUBLIC_IP=$(tf_out web_public_ip)
DATA_IP=$(tf_out data_private_ip)
DATA_HOST=$(tf_out data_dns_name)
PUBLIC_CIDR=$(tf_out public_subnet_cidr)
APP_CIDR=$(tf_out private_app_subnet_cidr)
echo "web=${WEB_PUBLIC_IP} data=${DATA_IP} (${DATA_HOST}) pg_hba=${PUBLIC_CIDR},${APP_CIDR}"

# ssh_config with the current IPs (the script itself reads terraform output).
./make-ssh-config.sh

# ---------- 2. database password, kept out of git ----------

# Generated once into .secrets/ (git-ignored, mode 600) and reused on every later run.
# Hex characters only, because result puts the password inside a postgresql:// URL.
step "database password in .secrets/db_password"
mkdir -p -m 700 .secrets
if [ ! -s .secrets/db_password ]; then
  (umask 077 && openssl rand -hex 24 >.secrets/db_password)
  echo "new password generated"
else
  echo "existing password reused"
fi
DB_PASSWORD=$(cat .secrets/db_password)

# ---------- 3. data tier, then worker, then web ----------

step "1/3 data-server: Redis and PostgreSQL"
remote votingapp-data remote/data-tier.sh \
  "DATA_IP=${DATA_IP}" "PUBLIC_CIDR=${PUBLIC_CIDR}" "APP_CIDR=${APP_CIDR}" "DB_PASSWORD=${DB_PASSWORD}"

step "2/3 worker-server: worker"
remote votingapp-worker remote/worker-tier.sh \
  "DATA_HOST=${DATA_HOST}" "DB_PASSWORD=${DB_PASSWORD}" "REPO_URL=${REPO_URL}" "BRANCH=${BRANCH}"

step "3/3 web-server: vote and result"
remote votingapp-web remote/web-tier.sh \
  "DATA_HOST=${DATA_HOST}" "DB_PASSWORD=${DB_PASSWORD}" "REPO_URL=${REPO_URL}" "BRANCH=${BRANCH}"

# ---------- 4. final check from outside ----------

# The two pages answer on the public IP, as a voter's browser sees them.
step "health check from this laptop"
retry 10 3 curl -fsS -o /dev/null "http://${WEB_PUBLIC_IP}/"
retry 10 3 curl -fsS -o /dev/null "http://${WEB_PUBLIC_IP}:8080/"

step "DEPLOY OK"
echo "vote:   http://${WEB_PUBLIC_IP}"
echo "result: http://${WEB_PUBLIC_IP}:8080"
