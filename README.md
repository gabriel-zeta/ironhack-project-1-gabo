# Voting App on Three AWS Servers

> **Ironhack DevOps Bootcamp · Project 1**
> A real five-service voting app, running on three AWS servers with no containers.
> Built with **Terraform**, run by **systemd**, deployed by **one script**, and locked down so
> each server only talks to the servers it needs.

[![Architecture of the voting app on three AWS servers](docs/architecture.svg)](docs/architecture.png)

*Click the diagram for the full-size PNG. Editable version: [`docs/architecture.drawio`](docs/architecture.drawio) (open it in [app.diagrams.net](https://app.diagrams.net)).*

---

## Table of contents

1. [The project in one minute](#1-the-project-in-one-minute)
2. [Architecture](#2-architecture)
3. [How one vote travels](#3-how-one-vote-travels)
4. [Quick start](#4-quick-start)
5. [Step by step: provision, deploy, reach, tear down](#5-step-by-step)
6. [What deploy.sh does](#6-what-deploysh-does)
7. [The services under systemd](#7-the-services-under-systemd)
8. [Security: who may talk to whom](#8-security-who-may-talk-to-whom)
9. [Concepts in plain English](#9-concepts-in-plain-english)
10. [Repository layout](#10-repository-layout)
11. [Troubleshooting and FAQ](#11-troubleshooting-and-faq)
12. [Stretch goals](#12-stretch-goals)
13. [What I would do differently](#13-what-i-would-do-differently)

---

## 1. The project in one minute

The app lets people vote **Cats vs Dogs** and shows the live result. It is made of five pieces:

| Piece | Language | Job |
|-------|----------|-----|
| **vote** | Python (Flask + gunicorn) | The page where you vote |
| **Redis** | in-memory store | The queue where votes wait |
| **worker** | .NET 10 | Takes votes from Redis and saves them in PostgreSQL |
| **PostgreSQL** | database | Stores every vote for good |
| **result** | Node.js | The page that shows the totals, live |

**Think of it as a polling station.** The VPC is the building. The **web-server** is the voting hall,
open to the street: the ballot desk (vote) and the results board (result). The **worker-server** is the
counting room, and the **data-server** is the archive with the ballot box (Redis) and the official
record book (PostgreSQL). Guards at every door (security groups) only let in people on their list,
and staff come in through one single staff door (the SSH jump host).

| | |
|---|---|
| **Author** | Gabo ([`gabriel-zeta`](https://github.com/gabriel-zeta)) |
| **AWS handle** | `gabriel` (printed by `.lab/handle.sh`; used in names and tags) |
| **Region** | `us-east-1` |
| **Infrastructure** | 37 Terraform resources |
| **Terraform state** | S3 bucket with versioning and `use_lockfile` |

---

## 2. Architecture

Three servers in one VPC (`10.0.0.0/16`), in one Availability Zone:

| Server | Subnet | Size | Runs | Public IP |
|--------|--------|------|------|-----------|
| **web-server** | public `10.0.1.0/24` | t3.small, 10 GB | vote (:80), result (:8080), SSH jump host (:22) | ✅ yes |
| **worker-server** | private app `10.0.11.0/24` | t3.medium, 20 GB | worker | ❌ no |
| **data-server** | private data `10.0.12.0/24` | t3.small, 10 GB | Redis 7 (:6379), PostgreSQL 16 (:5432) | ❌ no |

- **Ubuntu 24.04 LTS** on every server (the newest official image from Canonical, looked up by Terraform).
- **Encrypted gp3 disks** and **IMDSv2 required** on every server.
- The worker-server is bigger because building a .NET app needs about 4 GB of memory and extra disk.
- The **public subnet** sends internet traffic to an **Internet Gateway** (in and out).
- The **private subnets** send internet traffic to a **NAT Gateway** (out only: `apt`, `git`, NuGet). Nothing on the internet can open a connection to them.
- A **Route 53 private zone** `votingapp.internal` gives each server a name that never changes:
  `web.votingapp.internal`, `worker.votingapp.internal`, `data.votingapp.internal`.

---

## 3. How one vote travels

| # | From | To | Protocol / port | Allowed by |
|---|------|----|-----------------|-----------|
| 1 | Your browser | **vote** on web-server | HTTP :80 | `web-sg`: port 80 from anywhere |
| 2 | **vote** | **Redis** on data-server (`data.votingapp.internal`) | TCP :6379 | `data-sg`: 6379 from `web-sg` |
| 3 | **worker** on worker-server | **Redis** (takes the vote out of the list `votes`) | TCP :6379 | `data-sg`: 6379 from `worker-sg` |
| 4 | **worker** | **PostgreSQL** on data-server (writes into the table `votes`) | TCP :5432 | `data-sg`: 5432 from `worker-sg` |
| 5 | **result** on web-server | **PostgreSQL** (reads the totals) | TCP :5432 | `data-sg`: 5432 from `web-sg` |
| 6 | Your browser | **result** on web-server | HTTP + Socket.IO :8080 | `web-sg`: port 8080 from anywhere |

> 💡 If the worker stops, nothing is lost: votes simply wait in the Redis list, and are counted as soon
> as the worker starts again.

### Watch it in 3D

**The vote journey** (3 min, narrated): a ballot travels from the browser through every security group,
into Redis, through the worker and into PostgreSQL, plus what happens when the worker stops.

https://github.com/user-attachments/assets/ad2e7fce-0649-4d2d-a53c-05b7ed109137

**The SSH journey** (2.5 min, narrated): the jump host, a blocked stranger, the private IP that times out,
ProxyJump, `journalctl`, `deploy.sh` along the same path, and the way out through the NAT Gateway.

https://github.com/user-attachments/assets/b73ff521-b557-4926-b658-1b51be5d6104

---

## 4. Quick start

For when you already know the project. Every command runs from the root of the repository.

```bash
# 1. The bucket for the Terraform state (writes terraform/backend.hcl)
terraform -chdir=terraform/state-bucket init
terraform -chdir=terraform/state-bucket apply

# 2. Only your IP may use SSH (this file is git-ignored)
echo "my_ip_cidr = \"$(curl -s https://checkip.amazonaws.com)/32\"" > terraform/terraform.tfvars

# 3. The infrastructure: 37 resources
terraform -chdir=terraform init -backend-config=backend.hcl
terraform -chdir=terraform apply

# 4. The app on the three servers
./deploy.sh

# 5. Open the two pages (use Firefox)
terraform -chdir=terraform output -raw vote_url
terraform -chdir=terraform output -raw result_url

# 6. At the end: destroy everything, in this order
terraform -chdir=terraform destroy
terraform -chdir=terraform/state-bucket destroy
rm -r .secrets
./verify-teardown.sh; date
```

---

## 5. Step by step

### 5.1 What you need on your laptop

| Tool | Check it with | Why |
|------|---------------|-----|
| AWS CLI with credentials | `aws sts get-caller-identity` | Terraform and the scripts talk to AWS |
| Terraform ≥ 1.10 (1.11+ recommended) | `terraform version` | `use_lockfile` for the S3 state |
| ssh, git, curl, openssl | `ssh -V`, `git --version` | Deploy and checks |

On Windows, work inside **WSL** and keep the repository in the Linux home (not under `/mnt/c`).

### 5.2 Provision from scratch

**1. Create the state bucket.** Terraform keeps an inventory of what it built, the *state*. It lives in
an S3 bucket, which has to exist before anything else, so it has its own small Terraform folder:

```bash
terraform -chdir=terraform/state-bucket init
terraform -chdir=terraform/state-bucket apply
```

It creates the bucket `votingapp-tfstate-<handle>-<account id>` with versioning, encryption and
public access blocked, and writes its name into `terraform/backend.hcl` (git-ignored).

**2. Allow SSH only from your current IP:**

```bash
echo "my_ip_cidr = \"$(curl -s https://checkip.amazonaws.com)/32\"" > terraform/terraform.tfvars
```

Terraform refuses anything that is not a single `/32` address, so `0.0.0.0/0` can never sneak in.

**3. Build the infrastructure:**

```bash
terraform -chdir=terraform init -backend-config=backend.hcl
terraform -chdir=terraform plan
terraform -chdir=terraform apply
```

Expected: `Apply complete! Resources: 37 added`. Terraform also writes the private SSH key
`votingapp.pem` (mode 600, git-ignored).

### 5.3 Deploy

```bash
./deploy.sh
```

Expected at the end: `==> DEPLOY OK` and the two URLs. The first run takes a few minutes (packages
and the .NET build). Run it again: it is **idempotent**, so the second run ends the same way and breaks
nothing.

> The servers download the application from the `main` branch on GitHub, so push before you deploy.
> To deploy another branch: `BRANCH=my-branch ./deploy.sh`.

### 5.4 Reach the private servers

Only the web-server has a public IP. To reach the others, SSH first connects to the web-server and
jumps from there (`ProxyJump`). `make-ssh-config.sh` writes that setup into `ssh_config` with the
current IPs (`deploy.sh` runs it for you):

```bash
./make-ssh-config.sh
ssh -F ssh_config votingapp-web
ssh -F ssh_config votingapp-worker
ssh -F ssh_config votingapp-data
```

Handy checks, without opening a shell on the server:

```bash
# What is the worker doing?
ssh -F ssh_config votingapp-worker "sudo journalctl -u worker -n 20 --no-pager"

# How many votes are waiting in Redis?
ssh -F ssh_config votingapp-data "redis-cli llen votes"

# Are vote and result running?
ssh -F ssh_config votingapp-web "systemctl status vote result --no-pager"
```

### 5.5 Tear down

**The order matters:** the state of the project lives in the bucket, so the bucket goes last.

```bash
terraform -chdir=terraform destroy
terraform -chdir=terraform/state-bucket destroy
rm -r .secrets
./verify-teardown.sh; date
```

- `terraform destroy` also deletes `votingapp.pem`.
- The bucket has `force_destroy`: its destroy first removes **every version** of the state file
  (a bucket with versioning cannot be deleted while old versions remain).
- The last line must say **`TEARDOWN VERIFIED`**.

---

## 6. What deploy.sh does

`deploy.sh` runs on your laptop. For each server it sends two files through the jump host,
[`remote/lib.sh`](remote/lib.sh) (shared helpers) and the tier script, which run there as root.

| Step | Where | What happens | Health check |
|------|-------|--------------|--------------|
| 0 | laptop | Reads every address and name from `terraform output`, writes `ssh_config` | Tools present |
| 1 | laptop | Creates the database password once in `.secrets/db_password` (git-ignored, mode 600) | |
| 2 | **data-server** ([`data-tier.sh`](remote/data-tier.sh)) | Installs Redis and PostgreSQL, makes them listen on the private IP, allows only the web and worker subnets in `pg_hba.conf`, sets the password | Redis answers `PONG`, PostgreSQL accepts connections, the password works |
| 3 | **worker-server** ([`worker-tier.sh`](remote/worker-tier.sh)) | Installs the .NET 10 SDK, clones the repository, builds the worker, writes its settings, starts it | Service active, `data.votingapp.internal` resolves, the worker created the table `votes` |
| 4 | **web-server** ([`web-tier.sh`](remote/web-tier.sh)) | Python venv for vote, `npm ci` for result, settings files, starts both | Both services active, both pages answer, Redis reachable |
| 5 | laptop | | Both public URLs answer, then prints them |

**Rules it follows** (from the brief):

- **Strict mode** (`set -euo pipefail`) on the laptop and on every server: the first error stops everything with a non-zero exit code.
- **Addresses from `terraform output`**, never typed by hand. The apps use DNS names, not IPs.
- **Idempotent**: lines are added only if missing, users created only if missing, settings files rewritten whole, code reset to GitHub. A second run changes nothing that works.
- **The password never appears in a command line**: it travels inside the SSH input (stdin).
- **Waits for the first boot**: `cloud-init status --wait` and an apt lock timeout, so a fresh server never fails because it is still updating itself.

---

## 7. The services under systemd

| Service | Unit file | Runs as | Port | Settings file |
|---------|-----------|---------|------|---------------|
| vote | [`systemd/vote.service`](systemd/vote.service) | user `vote` | 80 | `/etc/votingapp/vote.env` |
| result | [`systemd/result.service`](systemd/result.service) | user `result` | 8080 | `/etc/votingapp/result.env` |
| worker | [`systemd/worker.service`](systemd/worker.service) | user `worker` | none | `/etc/votingapp/worker.env` |

- **Own non-root user** for each service, with no login shell.
- **`Restart=on-failure`** after 5 seconds, and **enabled at boot**: a crash or a reboot brings the service back by itself.
- **Hardening**: `NoNewPrivileges`, `ProtectSystem=full`, `PrivateTmp`.
- **Port 80 without root**: ports below 1024 normally need root. The vote unit gives its user only the
  capability `CAP_NET_BIND_SERVICE` (bind a low port), nothing else. result uses 8080, above 1024, so it
  needs nothing.
- **Secrets out of git and out of the unit files**: each service reads its addresses and password from
  `/etc/votingapp/<service>.env`, owned by `root:<service>` with mode `640` (only root and that service
  can read it).

---

## 8. Security: who may talk to whom

Every rule points to another **security group**, never to an IP range, except the two doors to the outside.

| Security group | Allows in | From |
|----------------|-----------|------|
| `web-sg` | TCP 80 (vote) | anywhere |
| `web-sg` | TCP 8080 (result) | anywhere |
| `web-sg` | TCP 22 (SSH) | **my IP only** (`/32`) |
| `worker-sg` | TCP 22 (SSH) | `web-sg` (the jump host) |
| `data-sg` | TCP 6379 (Redis) | `web-sg`, `worker-sg` |
| `data-sg` | TCP 5432 (PostgreSQL) | `web-sg`, `worker-sg` |
| `data-sg` | TCP 22 (SSH) | `web-sg` (the jump host) |

All three groups allow all outbound traffic (packages and updates).

**Two layers must both say yes.** A security group is only the guard at the door. The service itself must
also listen on the private address:

| Layer | Redis | PostgreSQL |
|-------|-------|------------|
| Firewall | `data-sg` allows 6379 | `data-sg` allows 5432 |
| Service | `bind` includes the private IP | `listen_addresses` includes the private IP, and `pg_hba.conf` allows only the web and worker subnets, only database and user `postgres`, only with a password (`scram-sha-256`) |

After `apt install`, both listen only on `127.0.0.1`. That is the classic trap: the security group is open,
and the connection is still refused.

> Redis runs with `protected-mode no` and no password, because the vote app can only send a host and a
> port. It stays private: it listens only on a private IP, and only `web-sg` and `worker-sg` may reach 6379.

---

## 9. Concepts in plain English

<details>
<summary><b>VPC</b>: your own private network in AWS</summary>

A fenced-off network that only your resources live in. Here it is `10.0.0.0/16`: 65,536 private
addresses from `10.0.0.0` to `10.0.255.255`. In the polling-station picture, it is the building.
</details>

<details>
<summary><b>Subnet, public and private</b>: rooms inside the network</summary>

A slice of the VPC. Each `/24` here has 256 addresses (AWS keeps 5, so 251 are usable).
What makes a subnet **public** or **private** is not its name but its **route table**: the public one sends
internet traffic to the Internet Gateway, the private ones to the NAT Gateway.
</details>

<details>
<summary><b>Internet Gateway and NAT Gateway</b>: the front door and the staff exit</summary>

The **Internet Gateway** connects the VPC to the internet in both directions. It is how voters reach the
web-server. The **NAT Gateway** lets private servers go *out* (install packages, clone code) while nobody
outside can come *in*.
</details>

<details>
<summary><b>Security group</b>: a guard with a guest list</summary>

A firewall attached to each server. It only lets in traffic that matches a rule (protocol, port, source).
Rules here name other security groups ("anyone in `web-sg`"), so they keep working when IPs change.
</details>

<details>
<summary><b>Jump host (bastion)</b>: the only staff door</summary>

The private servers have no public IP. To manage them, you SSH into the web-server first and jump from
there. Port 22 on the web-server is open only to my own IP.
</details>

<details>
<summary><b>systemd unit</b>: a work contract for a program</summary>

A small file that tells Linux how to run a program: as which user, with which settings, and what to do if
it crashes (restart it) or when the machine boots (start it).
</details>

<details>
<summary><b>Idempotent</b>: safe to run twice</summary>

A script is idempotent if running it a second time changes nothing that already works and duplicates
nothing. `deploy.sh` is: you can run it as often as you like.
</details>

<details>
<summary><b>Terraform state, remote state and locking</b>: the inventory</summary>

Terraform remembers what it built in a *state* file. Kept on a laptop, it can get lost and nobody else can
use it. Here it lives in S3 with **versioning** (every old version is kept, so a broken state can be
restored) and **`use_lockfile`** (a lock file while an `apply` runs, so two applies can never run at the
same time).
</details>

<details>
<summary><b>Route 53 private zone</b>: a directory at the building entrance</summary>

A list of names that only exists inside the VPC. `data.votingapp.internal` always points to the
data-server, even after a rebuild gives it a new IP, because Terraform updates the record.
</details>

---

## 10. Repository layout

| Path | What it is |
|------|------------|
| [`terraform/`](terraform/) | Network, security groups, key pair, the three servers (`for_each`), Route 53 private zone, outputs |
| [`terraform/state-bucket/`](terraform/state-bucket/) | The S3 bucket for the Terraform state, created first and destroyed last |
| [`deploy.sh`](deploy.sh) | One command to deploy: data → worker → web, through the jump host |
| [`remote/`](remote/) | The scripts `deploy.sh` runs on each server |
| [`systemd/`](systemd/) | One unit file per service |
| [`make-ssh-config.sh`](make-ssh-config.sh) | Writes `ssh_config` with the current IPs |
| [`docs/`](docs/) | Architecture diagram, network plan, the manual steps behind `deploy.sh` ([data tier](docs/data-tier.md), [app tier](docs/app-tier.md)) |
| [`notes.md`](notes.md) | Daily log: what went wrong and how I fixed it, decisions, plan changes |
| [`verify-teardown.sh`](verify-teardown.sh) | Proves that nothing that costs money is left in AWS |
| `vote/`, `worker/`, `result/` | The application. **Not modified**: configured only from the outside |

Never in git (see [`.gitignore`](.gitignore)): `*.pem`, `*.tfstate`, `*.tfvars`, `backend.hcl`,
`.secrets/`, `ssh_config`, `.env` files.

---

## 11. Troubleshooting and FAQ

<details>
<summary><b>The page does not load in Chrome</b></summary>

Chrome's "Always use secure connections" tries `https://` first, and port 443 is closed by design.
Use Firefox, or type `http://` in front of the address.
</details>

<details>
<summary><b>SSH times out</b></summary>

Your public IP has probably changed. Write the new one into `terraform/terraform.tfvars` (step 2 of
5.2) and run `terraform -chdir=terraform apply`. Never open port 22 to the world.
</details>

<details>
<summary><b>"REMOTE HOST IDENTIFICATION HAS CHANGED"</b></summary>

New servers have new fingerprints. Run `./make-ssh-config.sh`: it resets the project's own `.known_hosts`.
</details>

<details>
<summary><b>I stopped the worker. Are votes lost?</b></summary>

No. They wait in Redis (`redis-cli llen votes` shows how many) and are counted as soon as the worker
starts again. That is the queue doing its job.
</details>

<details>
<summary><b>Every click adds a vote. Is that a bug?</b></summary>

No. The app has a setting `VOTING_MODE`, read by vote and worker. The default, `every-click` (used here),
stores one vote per click. With `one-per-voter` on both, each browser has one vote that it can change.
</details>

<details>
<summary><b>deploy.sh stopped with an error</b></summary>

Read the whole message: the line in brackets says which server it came from. Fix the cause and run
`./deploy.sh` again. It is safe to rerun.
</details>

<details>
<summary><b>verify-teardown.sh says NOT CLEAN</b></summary>

Something tagged with the project is still there. The usual one is the state bucket: run
`terraform -chdir=terraform/state-bucket destroy`, and `rm -r .secrets` if that check fails.
Right after deleting the bucket, AWS can need a minute before it stops listing it: wait and run the
check again.
</details>

---

## 12. Stretch goals

| Goal | Status | Where |
|------|--------|-------|
| Strong database password kept out of git | ✅ Done | Random password in `.secrets/`, settings files `640` |
| `for_each` over a map of servers | ✅ Done | [`terraform/servers.tf`](terraform/servers.tf) |
| Private DNS zone (Route 53) compared with `/etc/hosts` | ✅ Done | [`terraform/dns.tf`](terraform/dns.tf), table below |
| Two vote servers behind a load balancer | 📝 Answered | Below |
| Split the web machine into vote-server and result-server | 📝 Answered | Below |

### Route 53 private zone vs /etc/hosts

| | `/etc/hosts` | Route 53 private zone |
|---|---|---|
| Where it lives | A file on every server | Once, in AWS, attached to the VPC |
| Who updates it | Me, on every server | Terraform, on every apply |
| After a rebuild | Every file must be rewritten with the new IPs | The record follows the server |
| Visible from the internet | No | No (private zone) |
| Cost | Free | About $0.50 per month per zone |
| With 50 servers | Painful | Same effort as with 3 |

### Two vote servers behind a load balancer

- **Votes still count.** Both vote servers push into the same Redis list, and the worker does not care
  which server a vote came from.
- **Duplicate votes.** The author's answer is the `voter_id` cookie plus `VOTING_MODE`, read by both vote
  and worker. The default, `every-click` (what I run), stores one row per click, so duplicates are allowed by
  design. With `VOTING_MODE=one-per-voter` the worker replaces the previous vote of the same `voter_id`
  (delete and insert in one transaction): one browser, one vote it can change, whichever vote server
  answers, because the cookie travels with the browser. A new browser or cleared cookies is still a new
  voter: it is not fraud protection.
- **What changes in the infrastructure.** An Application Load Balancer needs two subnets in two
  Availability Zones (today everything is in one), its own security group, and port 80 on the vote servers
  opened only to that security group. Its health checks replace my manual check. The vote page shows
  "Processed by container ID", so you can see which server answered.
- **Cost.** A second server plus the load balancer, about $16 per month before traffic.

### Split the web machine into vote-server and result-server

- **What it protects you from.** A crash or overload of one page no longer takes the other one down. And
  least privilege gets tighter: the vote-server needs only Redis (6379) and never sees the database password;
  the result-server needs only PostgreSQL (5432).
- **What it costs.** One more server, its security group and rules, one more deploy step, and the jump-host
  role has to stay on one of them (or move to a separate bastion or to SSM Session Manager).

---

## 13. What I would do differently

- **HTTPS** with a certificate, so browsers that insist on HTTPS work too.
- **SSM Session Manager** instead of an SSH jump host: no port 22 open at all.
- A **dedicated database user** with only the rights the app needs, instead of `postgres`.
- A **pre-built image** (Packer) with .NET, Node.js and Python already installed, to make the first deploy faster.
- Upgrade **Node.js 18** (end of life) and the dependencies flagged by `npm audit`.
- **For 50 servers**: Ansible instead of SSH scripts, an Auto Scaling group behind a load balancer, and
  managed Redis and PostgreSQL (ElastiCache, RDS).
