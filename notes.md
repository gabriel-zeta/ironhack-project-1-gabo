# notes.md

## Tomorrow's first step
- Thursday: labrec, rebuild from the README alone (state bucket, apply, deploy.sh), fix anything the README misses, then the presentation deck and one rehearsal with a timer.

## Stand-up log
### Monday
- Done: read the app config, network plan, Terraform for network, security groups, key pair, 3 servers and outputs. Apply OK (33 resources). SSH into all three servers through the jump host.
- Today: same as above.
- Blockers: none.

### Tuesday
- Done: Redis and PostgreSQL by hand on the data-server, private IP only (docs/data-tier.md). Afternoon: vote, result and worker as systemd services with their own users (docs/app-tier.md). Full vote journey works; stop/kill/reboot tests pass.
- Today: data tier in the morning, systemd services (planned for Wednesday) in the afternoon.
- Blockers: none. Redis protected mode refused remote clients (see below).

### Wednesday
- Done: S3 remote state (bootstrap bucket + backend with use_lockfile), servers with for_each, Route 53 private zone, deploy.sh (data, worker, web) with a strong database password, run twice; README and architecture diagram.
- Today: finish the whole project and try every stretch goal.
- Blockers: none.

## App configuration
| Service | Variable | Default | My value |
|---------|----------|---------|----------|
| vote | REDIS_HOST | redis | data-server private IP |
| vote | REDIS_PORT | 6379 | 6379 |
| worker | REDIS_HOST | redis | data-server private IP |
| worker | DB_HOST | db | data-server private IP |
| worker | DB_USERNAME / DB_PASSWORD / DB_NAME | postgres | postgres |
| result | PG_HOST | db | data-server private IP |
| result | PG_PORT | 5432 | 5432 |
| result | PG_USER / PG_PASSWORD / PG_DATABASE | postgres | postgres |
| result | PORT | 4000 | 8080 |

## Monday checks
- `terraform plan`: 33 to add. `apply`: 33 added.
- web-server: public IP, IMDSv2 returns 401 without token and t3.small with token.
- worker-server and data-server: no public IP, reach the internet through the NAT IP.
- From my laptop: port 22 open, port 6379 timed out.

## Tuesday checks
- After `apt install`: Redis on 127.0.0.1:6379 and [::1]:6379, PostgreSQL 16 on 127.0.0.1:5432 only.
- After config: `ss -tlnp` shows <DATA_IP>:6379 and <DATA_IP>:5432.
- `redis-cli -h <DATA_IP> ping`: PONG from data, web and worker.
- `psql -h <DATA_IP> -U postgres -d postgres`: PostgreSQL 16.16 from web and worker.
- Same psql from the data-server itself through <DATA_IP>: `no pg_hba.conf entry` (expected, not in the list).
- From my laptop: web public IP :6379 and :5432, data private IP :5432, all timed out.
- worker: `Connected to db`, runs as user worker, created table `votes`.
- vote: gunicorn on port 80 as user vote; result: node on 8080 as user result; browser vote counted in PostgreSQL, result updates live.
- Worker stopped: 4 votes waited in Redis (`llen votes` = 4), all counted on restart, queue back to 0.
- `systemctl kill -s KILL worker`: restarted by systemd after 5 s (restart counter 1, new PID).
- Reboot of worker, web and data: every service back by itself, data config kept, next vote counted with no page reload (12 votes).

## Wednesday checks
- State bucket: versioning Enabled, tags Project and student; terraform.tfstate and its versions in S3 after apply.
- Plan with for_each: 33 to add (same servers as Monday); with Route 53: 37.
- `getent hosts data.votingapp.internal`: data-server private IP from the web-server, nothing from my laptop.
- `./deploy.sh` built tier by tier, then `time ./deploy.sh` again: DEPLOY OK in 49 seconds, password reused, pg_hba.conf still 2 lines.
- `PGPASSWORD=postgres` refused: password authentication failed.
- Worker stopped: votes waited in Redis (`llen votes`), processed on start.

## What went wrong and how I fixed it
| Day | Problem (exact error) | Cause | Fix |
|-----|-----------------------|-------|-----|
| Mon | `no changes added to commit` | Ran `git commit` without `git add` | `git add <file>` first, then commit |
| Tue | `grep: /etc/redis/redis.conf: Permission denied` | redis.conf is readable only by root and redis | `sudo grep` |
| Tue | `DENIED Redis is running in protected mode` | No password set, so Redis only accepts loopback clients | `protected-mode no` (vote cannot send a password; private IP + SG protect it) |
| Tue | psql output stuck on `(END)` | Long line opened in a pager | `q` to quit, or `-P pager=off` |
| Tue | `tee: /etc/votingapp/vote.env: No such file or directory` | The folder was created on the worker, not on the web-server | `sudo mkdir -p /etc/votingapp` on every server first |
| Tue | Chrome timed out, then warned before loading the app | "Always use secure connections" tries HTTPS first; 443 is closed | Firefox for the demo (instructor: any browser is fine) |
| Tue | Clicking the same option twice adds no vote | The page disables the button you just voted for (intended, confirmed by the instructor) | Alternate options |

## Decisions and why
- Handle: gabriel. Key pair: votingapp-gabriel.
- VPC 10.0.0.0/16, public 10.0.1.0/24, private app 10.0.11.0/24, private data 10.0.12.0/24, one AZ.
- web-server t3.small: runs vote and result, and is the jump host.
- worker-server t3.medium + 20 GB: the .NET build needs about 4 GB of memory and extra disk.
- data-server t3.small: Redis is in-memory, PostgreSQL needs its share ("memory first, then disk").
- Security group rules reference other security groups, never CIDR blocks.
- Redis and PostgreSQL from Ubuntu 24.04 apt (Redis 7, PostgreSQL 16): the brief asks no version, apt is easy to repeat in deploy.sh.
- Redis protected mode off instead of a password: the vote app only reads REDIS_HOST and REDIS_PORT.
- Database password stays `postgres` (app default) for now; a strong one kept out of git is a stretch goal for the deploy day.
- Unit files hold no IPs or passwords: each reads /etc/votingapp/<service>.env (root:<service>, 640). deploy.sh only rewrites these files when the IPs change.
- Port 80 for vote with `CAP_NET_BIND_SERVICE` only, not root. result on 8080 needs nothing.
- vote venv in /opt/vote-venv (outside the repo); worker built with `dotnet publish` into /opt/worker; result with `npm ci --omit=dev` (exact lockfile versions).
- Code reaches the servers with `git clone` of the public repo through the NAT.
- Known and left as is (app must not change): Node 18 from apt is the minimum Express 5 accepts; `npm audit` reports 4 high vulnerabilities; build warning CS8602 in Program.cs. Candidates for an upstream PR.

- State bucket in its own Terraform folder (terraform/state-bucket) with force_destroy: it must exist before init, must survive the project's destroy, and is emptied of every version when destroyed at the end of the day.
- Backend region typed in providers.tf and bucket passed with -backend-config=backend.hcl: a backend cannot read variables.
- No moved blocks for the for_each refactor: the state was empty after Tuesday's destroy.
- Services use data.votingapp.internal; only Redis bind and PostgreSQL listen_addresses use the private IP (you listen on an address, not on a name).
- deploy.sh sends remote/lib.sh + one tier script per server on stdin, wrapped in braces so no command swallows the rest of the script; the password travels on stdin, never in a command line.
- Database password: openssl rand -hex 24 (hex, because result puts it in a postgresql:// URL).
- VOTING_MODE left at the default every-click: one-per-voter only needs one line in vote.env and worker.env (no app code change), but every-click keeps the demo simple; the README explains both.
## Plan changes
| Date | Change | Why |
|------|--------|-----|
| Tue 15 Dec | Wednesday's systemd services moved to Tuesday afternoon; deploy.sh starts Wednesday; Thursday for running deploy.sh twice, README, diagram and S3 remote state | Data tier finished by 10:40, servers already up; one extra day of margin before Friday |
| Wed 16 Dec | Finish the whole project on Wednesday: S3 remote state, for_each, Route 53 private zone, deploy.sh with a strong database password, README and diagram. Route 53 moved to the morning so there is one apply and deploy.sh uses names from the start. Thursday becomes buffer, presentation deck and rehearsal | Tuesday finished a day early; every stretch goal gets a try with a buffer day before Friday |

## Beyond the brief
| Add-on | Why |
|--------|-----|
| `validation` on my_ip_cidr | Terraform refuses 0.0.0.0/0 |
| docs/network-plan.md | Network plan written before the code, base for the diagram |
| AMI lookup by Canonical owner | Always the latest official Ubuntu 24.04, no hard-coded AMI ID |
| Encrypted disks, 20 GB on worker | Secure by default, room for the .NET SDK |
| One SG rule per resource with description | Each rule documents itself |
| Extra outputs: app URLs and NAT IP | Open the apps quickly, check the NAT exit |
| make-ssh-config.sh | ssh_config always has the current IPs |
| Reset .known_hosts, ServerAliveInterval | No fingerprint warning after a rebuild, dead SSH fails instead of hanging |
| docs/data-tier.md | Every tested data tier command, the recipe for deploy.sh |
| pg_hba limited to database postgres, user postgres, one subnet per line | Least privilege inside PostgreSQL too, not only in the security group |
| listen_addresses in a conf.d drop-in file | Idempotent, no edit of the big postgresql.conf |
| Idempotent sed edits for redis.conf | Running them twice changes nothing, ready for deploy.sh |
| Negative tests (pg_hba from data-server, nc from laptop) | Prove what must fail, not only what must work |
| docs/app-tier.md | Every tested app tier command, the second half of the deploy.sh recipe |
| EnvironmentFile per service, mode 640 | Secrets out of git and out of the unit files; answers the password stretch goal halfway |
| Hardening in every unit (NoNewPrivileges, ProtectSystem=full, PrivateTmp) | Limits what a compromised service can touch |
| Failure tests: stop, kill and reboot of every server | Proves Restart=on-failure and boot start, rehearses the Friday demo |
| State bucket encrypted, public access blocked, tagged, created by Terraform | Same rules as the rest; verify-teardown finds it if left behind |
| backend.hcl generated by Terraform | Nobody types the account ID |
| Route 53 records for all three servers | Names for every host, not only the data-server |
| Health checks that prove real work (worker created table votes) | Proves the password and the DNS name work, not only that the process runs |
| cloud-init wait + apt lock timeout | deploy.sh never fails because the first boot is still using apt |
| deploy.sh timed on its second run (49 seconds) | Evidence of idempotency for the presentation |
| Architecture diagram in PNG and editable draw.io | The editable source stays in the repo next to the image |
