# App tier: vote, result and worker under systemd

Manual setup of the three app services, done by hand on Tuesday afternoon (planned for
Wednesday, moved one day earlier). Every command was run and verified; on Wednesday these
steps become the app part of `deploy.sh`. The data tier must be ready first: see
`docs/data-tier.md`.

| Service | Server | Port | Runtime | Unit file |
|---------|--------|------|---------|-----------|
| worker | worker-server | none | .NET 10 | `systemd/worker.service` |
| vote | web-server | 80 | Python venv + gunicorn | `systemd/vote.service` |
| result | web-server | 8080 | Node.js | `systemd/result.service` |

`<DATA_IP>` is the data-server private IP from `terraform output -raw data_private_ip`.

## Design: no addresses or passwords in the unit files

Each unit reads `/etc/votingapp/<service>.env` through `EnvironmentFile=`. The file is
owned by `root:<service>` with mode `640`, so only root and that service can read it.
The data-server IP changes on every `terraform apply`, so `deploy.sh` only has to rewrite
these files, never the units. The units in `systemd/` are copied as they are.

Every service runs as its own system user with no login shell, restarts on failure after
5 seconds, and has basic hardening (`NoNewPrivileges`, `ProtectSystem=full`, `PrivateTmp`).

## 1. Get the code (web-server and worker-server)

The repository is public, so the servers clone it through the NAT without credentials.

```bash
sudo git clone https://github.com/gabriel-zeta/ironhack-project-1-gabo.git /opt/votingapp
```

The folder for the environment files must exist on each server before writing to it.

```bash
sudo mkdir -p /etc/votingapp
```

## 2. worker (worker-server)

Install the .NET 10 SDK from Ubuntu's own repository, build the app and create its user.

```bash
sudo apt-get update
sudo apt-get install -y dotnet-sdk-10.0
sudo dotnet publish /opt/votingapp/worker/Worker.csproj -c Release -o /opt/worker
sudo useradd --system --no-create-home --shell /usr/sbin/nologin worker
```

Write the settings the worker reads (`DB_*` and `REDIS_HOST`) and protect them.

```bash
sudo tee /etc/votingapp/worker.env <<'EOF'
DB_HOST=<DATA_IP>
DB_USERNAME=postgres
DB_PASSWORD=postgres
DB_NAME=postgres
REDIS_HOST=<DATA_IP>
EOF
sudo chown root:worker /etc/votingapp/worker.env
sudo chmod 640 /etc/votingapp/worker.env
```

## 3. vote (web-server)

Install Python's virtual environment tool, create the venv outside the repository and
install the app's pinned requirements into it.

```bash
sudo apt-get update
sudo apt-get install -y python3-venv
sudo python3 -m venv /opt/vote-venv
sudo /opt/vote-venv/bin/pip install -r /opt/votingapp/vote/requirements.txt
```

gunicorn 26 needs a home directory for its control socket, so this user gets one.

```bash
sudo useradd --system --create-home --home-dir /var/lib/vote --shell /usr/sbin/nologin vote
```

```bash
sudo tee /etc/votingapp/vote.env <<'EOF'
REDIS_HOST=<DATA_IP>
REDIS_PORT=6379
EOF
sudo chown root:vote /etc/votingapp/vote.env
sudo chmod 640 /etc/votingapp/vote.env
```

Port 80 is below 1024, which normally needs root. The unit grants only
`CAP_NET_BIND_SERVICE` (`AmbientCapabilities` + `CapabilityBoundingSet`), so the vote user
can bind port 80 and gets no other root power.

## 4. result (web-server)

Install Node.js and the exact library versions from `package-lock.json`.

```bash
sudo apt-get install -y nodejs npm
sudo npm ci --omit=dev --prefix /opt/votingapp/result
sudo useradd --system --no-create-home --shell /usr/sbin/nologin result
```

`PORT=8080` is required: result listens on 4000 by default. Port 8080 is above 1024, so
no capability is needed.

```bash
sudo tee /etc/votingapp/result.env <<'EOF'
PORT=8080
PG_HOST=<DATA_IP>
PG_PORT=5432
PG_USER=postgres
PG_PASSWORD=postgres
PG_DATABASE=postgres
EOF
sudo chown root:result /etc/votingapp/result.env
sudo chmod 640 /etc/votingapp/result.env
```

## 5. Install and start the units

Copy each unit from the laptop through the jump host, then install it on its server.

```bash
scp -F ssh_config systemd/worker.service votingapp-worker:/tmp/
scp -F ssh_config systemd/vote.service systemd/result.service votingapp-web:/tmp/
```

On each server, for each of its services (`worker`, or `vote` and `result`):

```bash
sudo cp /tmp/<service>.service /etc/systemd/system/<service>.service
sudo systemctl daemon-reload
sudo systemctl enable --now <service>
systemctl status <service> --no-pager
```

## 6. Checks

| Check | Command | Result |
|-------|---------|--------|
| worker connected | `sudo journalctl -u worker -n 20 --no-pager` | `Connected to db`, `Connecting to redis` |
| worker not root | `ps -o user,pid,cmd -C dotnet` | user `worker` |
| table created | `psql -h <DATA_IP> -U postgres -d postgres -c "\dt"` | `votes` |
| vote serves the page | `curl -s localhost \| grep -i -E "cats\|dogs"` | Cats vs Dogs HTML |
| full journey | vote in the browser, then `SELECT vote, COUNT(*) FROM votes GROUP BY vote;` | vote counted |
| result live | `http://<WEB_PUBLIC_IP>:8080` | totals update without reload |

## 7. Failure tests (Friday demo)

| Test | Steps | Result |
|------|-------|--------|
| Worker on a break | `systemctl stop worker`, vote 4 times, `redis-cli -h <DATA_IP> llen votes`, `systemctl start worker` | 4 votes waited in Redis, all counted on restart, queue back to 0 |
| Crash | `systemctl kill -s KILL worker` | `Scheduled restart job`, new PID after 5 s |
| Reboot worker | `sudo reboot` | worker `active` again |
| Reboot web | `sudo reboot` | vote and result `active`, same public IP |
| Reboot data | `sudo reboot` | Redis and PostgreSQL `active` on `<DATA_IP>`; apps reconnect, next vote counted with no page reload |

## Notes

- Use Firefox (or type `http://`) for the demo: Chrome's "Always use secure connections"
  tries HTTPS first, which times out because port 443 is closed by design.
- The button of the option you just voted for is disabled by the page (intended, confirmed
  by the instructor): alternate options to vote several times.
