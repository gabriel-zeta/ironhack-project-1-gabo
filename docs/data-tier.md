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
