# web-tier.sh: vote (Python + gunicorn, port 80) and result (Node.js, port 8080) on the web-server.
# Runs on the web-server as root, sent by deploy.sh after lib.sh. Recipe: docs/app-tier.md.

# Values from deploy.sh. ":?" stops the script if one is missing.
: "${DATA_HOST:?}" "${DB_PASSWORD:?}" "${REPO_URL:?}" "${BRANCH:?}"

# ---------- packages and code ----------

# git, Python venv for vote, Node.js for result, curl and the Redis client for the health check.
log "installing git, python3-venv, nodejs, npm and the Redis client"
apt_install git python3-venv nodejs npm curl redis-tools
sync_code

# ---------- vote ----------

# The virtual environment lives outside the repository. Created only once; pip install
# with the pinned requirements is safe to repeat.
log "installing vote into /opt/vote-venv"
if [ ! -x /opt/vote-venv/bin/python ]; then
  python3 -m venv /opt/vote-venv
fi
/opt/vote-venv/bin/pip install --quiet --disable-pip-version-check -r /opt/votingapp/vote/requirements.txt

# gunicorn needs a home directory for its control socket, so this user gets one.
ensure_user vote --create-home --home-dir /var/lib/vote

# vote only needs where Redis is.
write_env /etc/votingapp/vote.env vote <<ENV
REDIS_HOST=${DATA_HOST}
REDIS_PORT=6379
ENV

# ---------- result ----------

# Exact library versions from package-lock.json, without development tools.
log "installing result dependencies"
npm ci --omit=dev --no-audit --no-fund --loglevel=error --prefix /opt/votingapp/result

ensure_user result --no-create-home

# result listens on 8080 (its default is 4000) and reads the totals from PostgreSQL.
write_env /etc/votingapp/result.env result <<ENV
PORT=8080
PG_HOST=${DATA_HOST}
PG_PORT=5432
PG_USER=postgres
PG_PASSWORD=${DB_PASSWORD}
PG_DATABASE=postgres
ENV

# ---------- services ----------

install_unit vote
install_unit result

# ---------- health check ----------

# Both services run, both pages answer on this server, and Redis answers by its private name.
log "health check: web tier"
retry 15 2 systemctl is-active --quiet vote
retry 15 2 systemctl is-active --quiet result
retry 15 2 curl -fsS -o /dev/null http://localhost:80/
retry 15 2 curl -fsS -o /dev/null http://localhost:8080/
retry 15 2 redis_ok "$DATA_HOST"
log "web tier OK"
