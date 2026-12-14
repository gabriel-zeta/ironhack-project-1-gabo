# Network plan

Plan of the AWS network for the voting app: three servers in one VPC,
one public subnet and two private subnets.
The values match terraform/variables.tf and terraform/network.tf.

## Diagram

```
                         Internet
                            |
                    Internet Gateway
                            |
+---------------------- VPC 10.0.0.0/16 ------------------------+
|                                                               |
|  Public subnet 10.0.1.0/24                                    |
|  +-----------------------------+      +-------------+         |
|  | web-server (t3.small)       |      | NAT Gateway |         |
|  | vote :80, result :8080      |      +-------------+         |
|  | SSH jump host :22           |             ^                |
|  +-----------------------------+             | outbound only  |
|        |  22, 6379, 5432                    |                |
|        v                                    |                |
|  Private app subnet 10.0.11.0/24            |                |
|  +-----------------------------+            |                |
|  | worker-server (t3.medium)   |------------+                |
|  | worker (.NET)               |            |                |
|  +-----------------------------+            |                |
|        |  6379, 5432                        |                |
|        v                                    |                |
|  Private data subnet 10.0.12.0/24           |                |
|  +-----------------------------+            |                |
|  | data-server (t3.small)      |------------+                |
|  | Redis :6379, PostgreSQL     |                             |
|  | :5432                       |                             |
|  +-----------------------------+                             |
+---------------------------------------------------------------+
```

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
