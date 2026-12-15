# Network plan

Plan of the AWS network for the voting app: three servers in one VPC,
one public subnet and two private subnets.
The values match terraform/variables.tf and terraform/network.tf.

## Diagram

```
                  Internet  (users :80 :8080, my IP :22)
                                |
                         Internet Gateway
                                |
+------------------------- VPC 10.0.0.0/16 ---------------------------+
|                                                                     |
|  Public subnet 10.0.1.0/24                                          |
|  +-------------------------------+     +-------------------------+  |
|  | web-server (t3.small)         |     | NAT Gateway             |  |
|  | vote :80    result :8080      |     | outbound only, used by  |  |
|  | SSH jump host :22             |     | worker and data         |  |
|  +-------------------------------+     +-------------------------+  |
|    |                |                               ^               |
|    | web to data    | SSH :22                       | outbound      |
|    | :22 :6379      |                               | (apt, git)    |
|    | :5432          v                               |               |
|    |      +---------------------------+             |               |
|    |      | worker-server (t3.medium) |             |               |
|    |      | worker (.NET)             |-------------+               |
|    |      | private app 10.0.11.0/24  |             |               |
|    |      +---------------------------+             |               |
|    |                |                               |               |
|    |                | :6379  :5432                  |               |
|    v                v                               |               |
|  Private data subnet 10.0.12.0/24                   |               |
|  +-------------------------------+                  |               |
|  | data-server (t3.small)        |------------------+               |
|  | Redis :6379                   |                                  |
|  | PostgreSQL :5432              |                                  |
|  +-------------------------------+                                  |
|                                                                     |
+---------------------------------------------------------------------+
```

Each arrow is one security group rule set: the web-server reaches the worker
only on SSH, and reaches the data-server directly (it does not pass through
the worker). The web-server goes to the internet through the Internet Gateway
with its own public IP. Only the worker-server and the data-server use the
NAT Gateway (arrow pointing up): outbound only, for package installs and git
clone; nothing from the internet can come in through it.

## Address ranges

| Piece               | CIDR          | Source                         | Hosts                    |
|---------------------|---------------|--------------------------------|--------------------------|
| VPC                 | 10.0.0.0/16   | var.vpc_cidr                   | everything               |
| Public subnet       | 10.0.1.0/24   | cidrsubnet(var.vpc_cidr, 8, 1) | web-server, NAT Gateway  |
| Private app subnet  | 10.0.11.0/24  | cidrsubnet(var.vpc_cidr, 8, 11)| worker-server            |
| Private data subnet | 10.0.12.0/24  | cidrsubnet(var.vpc_cidr, 8, 12)| data-server              |

## Servers

| Server        | Subnet       | Public IP | Instance type | Variable             | Reason                                           |
|---------------|--------------|-----------|---------------|----------------------|--------------------------------------------------|
| web-server    | public       | yes       | t3.small      | web_instance_type    | Runs vote and result, and is the SSH jump host   |
| worker-server | private app  | no        | t3.medium     | worker_instance_type | The .NET build requires at least 4 GB of memory  |
| data-server   | private data | no        | t3.small      | data_instance_type   | Runs Redis (in-memory) and PostgreSQL            |

## Traffic flows (security group rules)

| From              | To            | Port | Purpose                          |
|-------------------|---------------|------|----------------------------------|
| Internet          | web-server    | 80   | vote page                        |
| Internet          | web-server    | 8080 | result page                      |
| var.my_ip_cidr    | web-server    | 22   | SSH, the only way in             |
| web-server        | worker-server | 22   | SSH through the jump host        |
| web-server        | data-server   | 22   | SSH through the jump host        |
| web-server        | data-server   | 6379 | vote writes votes to Redis       |
| web-server        | data-server   | 5432 | result reads totals from Postgres|
| worker-server     | data-server   | 6379 | worker reads votes from Redis    |
| worker-server     | data-server   | 5432 | worker writes votes to Postgres  |
| worker, data      | Internet (NAT)| all  | outbound only: package installs  |

Nothing connects to the worker-server except SSH from the jump host.
Rules between servers reference security groups, never CIDR blocks.
