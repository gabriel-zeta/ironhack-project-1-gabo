# data-tier.sh: Redis and PostgreSQL on the data-server, listening on its private IP.
# Runs on the data-server as root, sent by deploy.sh after lib.sh. Recipe: docs/data-tier.md.

# Values from deploy.sh (terraform output and .secrets/). ":?" stops the script if one is missing.
: "${DATA_IP:?}" "${PUBLIC_CIDR:?}" "${APP_CIDR:?}" "${DB_PASSWORD:?}"

# PostgreSQL 16 is the version of Ubuntu 24.04; its configuration lives here.
PG_DIR=/etc/postgresql/16/main

# ---------- packages ----------

log "installing redis-server and postgresql"
apt_install redis-server postgresql

# ---------- Redis ----------

# Listen on loopback and on the private IP. The pattern replaces the whole bind line,
# so a second run (or a new IP after a rebuild) always ends with the right line.
log "configuring Redis on ${DATA_IP}:6379"
sed -i "s/^bind .*/bind 127.0.0.1 -::1 ${DATA_IP}/" /etc/redis/redis.conf

# Protected mode refuses remote clients when Redis has no password, and vote cannot send one.
# Redis stays private: private IP only, and the security group allows 6379 only from web and worker.
sed -i 's/^protected-mode yes$/protected-mode no/' /etc/redis/redis.conf

# Start at boot and restart now to read the new configuration.
systemctl enable --quiet redis-server
systemctl restart redis-server

# ---------- PostgreSQL ----------

# Listen on the private IP too. Rewriting this small file gives the same result every time.
log "configuring PostgreSQL on ${DATA_IP}:5432"
echo "listen_addresses = 'localhost,${DATA_IP}'" >"${PG_DIR}/conf.d/listen.conf"

# Allow only the web subnet (result) and the worker subnet, only database and user postgres,
# only with an encrypted password. add_line_once never adds a duplicate line.
add_line_once "host postgres postgres ${PUBLIC_CIDR} scram-sha-256" "${PG_DIR}/pg_hba.conf"
add_line_once "host postgres postgres ${APP_CIDR} scram-sha-256" "${PG_DIR}/pg_hba.conf"

# listen_addresses is read only at start, so restart (a reload is not enough).
systemctl enable --quiet postgresql@16-main
systemctl restart postgresql@16-main
retry 15 2 pg_isready -q -h localhost

# Set the strong password from .secrets/. It travels on stdin (here-document),
# so it never appears in the process list or in the shell history.
log "setting the database password"
sudo -u postgres psql -q -v ON_ERROR_STOP=1 <<SQL
ALTER USER postgres PASSWORD '${DB_PASSWORD}';
SQL

# ---------- health check ----------

# Redis answers on the private IP, PostgreSQL accepts connections on the private IP,
# and the new password works (through localhost, the address pg_hba allows on this server).
log "health check: data tier"
retry 15 2 redis_ok "$DATA_IP"
retry 15 2 pg_isready -q -h "$DATA_IP"
[ "$(PGPASSWORD="$DB_PASSWORD" psql -h localhost -U postgres -d postgres -tAc "SELECT 1")" = "1" ]
log "data tier OK"
