# worker-tier.sh: builds the .NET worker and runs it under systemd on the worker-server.
# Runs on the worker-server as root, sent by deploy.sh after lib.sh. Recipe: docs/app-tier.md.

# Values from deploy.sh. ":?" stops the script if one is missing.
: "${DATA_HOST:?}" "${DB_PASSWORD:?}" "${REPO_URL:?}" "${BRANCH:?}"

# The .NET CLI must not send telemetry or print its first-run banner.
export DOTNET_CLI_TELEMETRY_OPTOUT=1 DOTNET_NOLOGO=1

# ---------- packages and code ----------

# git for the code, the .NET 10 SDK to build, and the Redis/PostgreSQL clients for the health check.
log "installing git, dotnet-sdk-10.0 and the database clients"
apt_install git dotnet-sdk-10.0 redis-tools postgresql-client
sync_code

# Compile the worker into /opt/worker (outside the repository clone).
log "building the worker"
dotnet publish /opt/votingapp/worker/Worker.csproj -c Release -o /opt/worker --nologo -v quiet

# ---------- service ----------

# Dedicated non-root user for the service.
ensure_user worker --no-create-home

# Settings the worker reads. Names, not IPs: Route 53 resolves data.votingapp.internal.
log "writing /etc/votingapp/worker.env"
write_env /etc/votingapp/worker.env worker <<ENV
DB_HOST=${DATA_HOST}
DB_USERNAME=postgres
DB_PASSWORD=${DB_PASSWORD}
DB_NAME=postgres
REDIS_HOST=${DATA_HOST}
ENV

install_unit worker

# ---------- health check ----------

# The service runs, the private name resolves, Redis answers, and the worker created
# its table in PostgreSQL (which proves it logged in with the new password).
log "health check: worker tier"
retry 15 2 systemctl is-active --quiet worker
retry 15 2 getent hosts "$DATA_HOST"
retry 15 2 redis_ok "$DATA_HOST"
votes_table() {
  [ "$(PGPASSWORD="$DB_PASSWORD" psql -h "$DATA_HOST" -U postgres -d postgres -tAc "SELECT to_regclass('public.votes')")" = "votes" ]
}
retry 30 2 votes_table
log "worker tier OK"
