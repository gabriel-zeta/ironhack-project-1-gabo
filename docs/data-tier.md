# Data tier: Redis and PostgreSQL on the data-server

Manual setup of the data tier, done by hand on Tuesday. Every command here was run
and verified on the servers; on Thursday these steps become the data part of `deploy.sh`.

- Server: `data-server`, private subnet `10.0.12.0/24`, no public IP.
- Reached only through the jump host: `ssh -F ssh_config votingapp-data`.
- `<DATA_IP>` below is the data-server private IP from `terraform output -raw data_private_ip`
  (it changes on every `terraform apply`).

## Two layers must allow the traffic

| Layer | Redis (6379) | PostgreSQL (5432) |
|-------|--------------|-------------------|
| Firewall (security group `votingapp-data-sg`) | from web SG and worker SG | from web SG and worker SG |
| Service (what it listens on) | `bind` in `/etc/redis/redis.conf` | `listen_addresses` + `pg_hba.conf` |

After `apt install`, both services listen only on `127.0.0.1`, so other servers are refused
whatever the security group says.

## 1. Install the packages

Refresh the package list first, so apt never fails with "Unable to locate package".

```bash
sudo apt-get update
sudo apt-get install -y redis-server postgresql
```

Check that both services run and that they only listen on loopback by default.

```bash
systemctl status redis-server --no-pager
systemctl status postgresql@16-main --no-pager
sudo ss -tlnp
```

## 2. Redis: listen on the private IP

`redis.conf` is readable only by root and the redis user, so every command needs `sudo`.
Keep a copy of the original before changing it.

```bash
sudo cp /etc/redis/redis.conf /etc/redis/redis.conf.bak
```

Add the private IP to `bind`. The pattern matches only the original line, so a second run
changes nothing (idempotent).

```bash
sudo sed -i 's/^bind 127.0.0.1 -::1$/bind 127.0.0.1 -::1 <DATA_IP>/' /etc/redis/redis.conf
```

Turn off protected mode. With no password set, protected mode refuses every client that is
not on loopback (`DENIED Redis is running in protected mode`). A password is not an option:
the vote app only reads `REDIS_HOST` and `REDIS_PORT` and cannot send one. Redis stays
private because it listens only on a private IP and the security group allows 6379 only
from the web and worker security groups.

```bash
sudo sed -i 's/^protected-mode yes$/protected-mode no/' /etc/redis/redis.conf
```

Restart Redis so it reads the new configuration, then confirm the new listener.

```bash
sudo systemctl restart redis-server
sudo ss -tlnp
```

Expected: a line `<DATA_IP>:6379 ... redis-server` next to the `127.0.0.1` one.

## 3. Redis checks

Install only the client tools on the web-server and the worker-server (no server there).

```bash
sudo apt-get update
sudo apt-get install -y redis-tools postgresql-client
```

Ping Redis by its private IP from the data-server, the web-server and the worker-server.

```bash
redis-cli -h <DATA_IP> ping
```

| From | Result |
|------|--------|
| data-server | `PONG` |
| web-server (vote) | `PONG` |
| worker-server | `PONG` |


## 4. PostgreSQL: password, private IP and allowed clients

Keep a copy of the original client list before changing it.

```bash
sudo cp /etc/postgresql/16/main/pg_hba.conf /etc/postgresql/16/main/pg_hba.conf.bak
```

Give the `postgres` user the password the apps expect by default (`postgres`, read in
`worker/Program.cs` and `result/server.js`). After install the user has no password and can
only log in through the local socket as the Linux user `postgres`.

```bash
sudo -u postgres psql -c "ALTER USER postgres PASSWORD 'postgres';"
```

Listen on the private IP too. A small file in `conf.d/` is read automatically by Ubuntu's
`postgresql.conf`; rewriting it on a second run gives the same result (idempotent).

```bash
echo "listen_addresses = 'localhost,<DATA_IP>'" | sudo tee /etc/postgresql/16/main/conf.d/listen.conf
```

Allow only the web subnet (result) and the worker subnet, only to database `postgres`, only
as user `postgres`, with an encrypted password. `tee -a` appends, so a second run would add
duplicate lines: `deploy.sh` must check before appending.

```bash
echo "host postgres postgres 10.0.1.0/24 scram-sha-256" | sudo tee -a /etc/postgresql/16/main/pg_hba.conf
echo "host postgres postgres 10.0.11.0/24 scram-sha-256" | sudo tee -a /etc/postgresql/16/main/pg_hba.conf
```

`listen_addresses` is read only at start, so restart (a reload is not enough), then confirm.

```bash
sudo systemctl restart postgresql@16-main
sudo -u postgres psql -c "SHOW listen_addresses;"
sudo ss -tlnp
```

Expected: `localhost,<DATA_IP>` and a line `<DATA_IP>:5432 ... postgres`.

## 5. PostgreSQL and outside checks

Connect with the same values the apps use (`PG_HOST` / `DB_HOST`, user, database, password).
`-P pager=off` prints the long version line without opening a pager.

```bash
psql -h <DATA_IP> -U postgres -d postgres -P pager=off -c "SELECT version();"
```

| From | Result |
|------|--------|
| web-server (result) | `PostgreSQL 16.16 ...` |
| worker-server | `PostgreSQL 16.16 ...` |
| data-server through `<DATA_IP>` | `FATAL: no pg_hba.conf entry for host` (not in the list, as intended) |

From the laptop nothing reaches the data tier. `nc -z` only tries to open the connection,
`-w 5` gives up after 5 seconds.

```bash
nc -zv -w 5 <WEB_PUBLIC_IP> 6379
nc -zv -w 5 <WEB_PUBLIC_IP> 5432
nc -zv -w 5 <DATA_IP> 5432
```

| Target | Result | Why |
|--------|--------|-----|
| web public IP :6379 | timed out | web security group does not open 6379 |
| web public IP :5432 | timed out | web security group does not open 5432 |
| data private IP :5432 | timed out | private IP, not routable from the internet |
