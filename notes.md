# notes.md

## Tomorrow's first step
- labrec, `terraform -chdir=terraform apply`, `./make-ssh-config.sh`, then install Redis and PostgreSQL by hand on the data-server.

## Stand-up log
### Monday
- Done: read the app config, network plan, Terraform for network, security groups, key pair, 3 servers and outputs. Apply OK (33 resources). SSH into all three servers through the jump host.
- Today: same as above.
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

## What went wrong and how I fixed it
| Day | Problem (exact error) | Cause | Fix |
|-----|-----------------------|-------|-----|
| Mon | `no changes added to commit` | Ran `git commit` without `git add` | `git add <file>` first, then commit |

## Decisions and why
- Handle: gabriel. Key pair: votingapp-gabriel.
- VPC 10.0.0.0/16, public 10.0.1.0/24, private app 10.0.11.0/24, private data 10.0.12.0/24, one AZ.
- web-server t3.small: runs vote and result, and is the jump host.
- worker-server t3.medium + 20 GB: the .NET build needs about 4 GB of memory and extra disk.
- data-server t3.small: Redis is in-memory, PostgreSQL needs its share ("memory first, then disk").
- Security group rules reference other security groups, never CIDR blocks.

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
