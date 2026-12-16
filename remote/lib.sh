# lib.sh: helpers shared by the three tier scripts.
# deploy.sh sends this file to each server just before the tier script, in the same SSH session.

# Strict mode on the server too: stop at the first failing command or unset variable.
set -euo pipefail

# Work from / : the postgres and service users cannot enter /home/ubuntu, where SSH starts.
cd /

# apt and needrestart must never stop to ask a question: there is nobody to answer it.
export DEBIAN_FRONTEND=noninteractive NEEDRESTART_MODE=a

# Prints a step title with the server name, so the deploy output shows where each step runs.
log() {
  printf '[%s] %s\n' "$(hostname)" "$*"
}

# Retries a command: retry <tries> <seconds between tries> <command...>.
# Health checks use it because a service needs a few seconds to start.
retry() {
  local tries="$1" delay="$2" n
  shift 2
  for ((n = 1; n <= tries; n++)); do
    if "$@"; then
      return 0
    fi
    sleep "$delay"
  done
  log "FAILED after ${tries} tries: $*"
  return 1
}

# Installs packages. Refreshes the package list first ("Unable to locate package" otherwise),
# and waits up to 5 minutes if another apt (for example unattended-upgrades) holds the lock.
apt_install() {
  apt-get -o DPkg::Lock::Timeout=300 update -q
  apt-get -o DPkg::Lock::Timeout=300 install -y -q "$@"
}

# Creates a system user with no login shell, only if it does not exist yet.
ensure_user() {
  local name="$1"
  shift
  if ! id -u "$name" >/dev/null 2>&1; then
    useradd --system --shell /usr/sbin/nologin "$@" "$name"
  fi
}

# Appends a line to a file only if the exact line is not there yet (safe to run twice).
add_line_once() {
  local line="$1" file="$2"
  if ! grep -qxF "$line" "$file"; then
    echo "$line" >>"$file"
  fi
}

# Writes an environment file from stdin: owner root, group = the service, mode 640,
# so only root and that service can read the addresses and the password.
write_env() {
  local file="$1" group="$2"
  install -d -m 755 /etc/votingapp
  install -m 640 -o root -g "$group" /dev/stdin "$file"
}

# Clones the repository into /opt/votingapp, or updates it to the latest commit of $BRANCH.
# reset --hard makes the server copy identical to GitHub, whatever was there before.
sync_code() {
  if [ -d /opt/votingapp/.git ]; then
    git -C /opt/votingapp fetch --quiet origin "$BRANCH"
    git -C /opt/votingapp reset --quiet --hard FETCH_HEAD
  else
    git clone --quiet --branch "$BRANCH" "$REPO_URL" /opt/votingapp
  fi
  log "code at commit $(git -C /opt/votingapp log -1 --format='%h %s')"
}

# Installs a unit file from systemd/ in the repository, enables it at boot and (re)starts it,
# so the service always runs with the latest code and environment file.
install_unit() {
  local svc="$1"
  install -m 644 "/opt/votingapp/systemd/${svc}.service" "/etc/systemd/system/${svc}.service"
  systemctl daemon-reload
  systemctl enable --quiet "$svc"
  systemctl restart "$svc"
}

# True when Redis at the given host answers PONG.
redis_ok() {
  [ "$(redis-cli -h "$1" ping 2>/dev/null)" = "PONG" ]
}

# Wait until cloud-init has finished the first boot: it runs apt too.
# "status --wait" exits non-zero on harmless warnings, so a warning does not stop the deploy.
if ! cloud-init status --wait >/dev/null; then
  log "cloud-init finished with warnings, continuing"
fi
