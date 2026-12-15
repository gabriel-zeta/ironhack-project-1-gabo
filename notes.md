# notes.md

## Tomorrow's first step
- Today (Tuesday afternoon): merge PR #2, then branch `systemd` from main and run vote, result and worker by hand as systemd services on the servers that are still up.

## Stand-up log
### Monday
- Done: read the app config, network plan, Terraform for network, security groups, key pair, 3 servers and outputs. Apply OK (33 resources). SSH into all three servers through the jump host.
- Today: same as above.
- Blockers: none.

### Tuesday
- Done: Redis and PostgreSQL installed by hand on the data-server, listening on the private IP, reachable from web and worker only. Steps in docs/data-tier.md.
- Today: data tier in the morning, systemd services (planned for Wednesday) in the afternoon.
- Blockers: none. Redis protected mode refused remote clients (see below).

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

## What went wrong and how I fixed it
| Day | Problem (exact error) | Cause | Fix |
|-----|-----------------------|-------|-----|
| Mon | `no changes added to commit` | Ran `git commit` without `git add` | `git add <file>` first, then commit |
| Tue | `grep: /etc/redis/redis.conf: Permission denied` | redis.conf is readable only by root and redis | `sudo grep` |
| Tue | `DENIED Redis is running in protected mode` | No password set, so Redis only accepts loopback clients | `protected-mode no` (vote cannot send a password; private IP + SG protect it) |
| Tue | psql output stuck on `(END)` | Long line opened in a pager | `q` to quit, or `-P pager=off` |

## Decisions and why
- Handle: gabriel. Key pair: votingapp-gabriel.
- VPC 10.0.0.0/16, public 10.0.1.0/24, private app 10.0.11.0/24, private data 10.0.12.0/24, one AZ.
- web-server t3.small: runs vote and result, and is the jump host.
- worker-server t3.medium + 20 GB: the .NET build needs about 4 GB of memory and extra disk.
- data-server t3.small: Redis is in-memory, PostgreSQL needs its share ("memory first, then disk").
- Security group rules reference other security groups, never CIDR blocks.
- Redis and PostgreSQL from Ubuntu 24.04 apt (Redis 7, PostgreSQL 16): the brief asks no version, apt is easy to repeat in deploy.sh.
- Redis protected mode off instead of a password: the vote app only reads REDIS_HOST and REDIS_PORT.
- Database password stays `postgres` (app default) for now; a strong one kept out of git is a stretch goal for the systemd/deploy days.

## Plan changes
| Date | Change | Why |
|------|--------|-----|
| Tue 15 Dec | Wednesday's systemd services moved to Tuesday afternoon; deploy.sh starts Wednesday; Thursday for running deploy.sh twice, README, diagram and S3 remote state | Data tier finished by 10:40, servers already up; one extra day of margin before Friday |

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
