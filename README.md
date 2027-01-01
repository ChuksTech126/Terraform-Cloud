# Multi-Environment AWS Web Platform Built with Terraform

This repository contains a modular AWS platform for WordPress and an internal tooling application. Terraform provisions the network, traffic flow, compute, storage, database, and security layers. The active environments are `dev`, `prod`, and `preprod`, each managed by its own HCP Terraform workspace and remote state.

## What I built

- **Network foundation:** a VPC with public and private subnets across two Availability Zones, internet and NAT gateways, route tables, and an Elastic IP.
- **Web traffic path:** Route 53 and ACM connect public hostnames to an internet-facing ALB. Nginx reverse-proxy instances forward requests to private WordPress and tooling ALBs.
- **Application tiers:** launch templates and Auto Scaling Groups run WordPress, tooling, and Nginx on Amazon Linux in the appropriate subnets.
- **Persistent data:** encrypted EFS filesystems and separate access points provide shared application files; private RDS MySQL instances store application data.
- **Security controls:** tier-specific security groups, IMDSv2, Secrets Manager credentials, scoped EC2 roles, KMS encryption, and an optional bastion restricted to administrator CIDRs.
- **Operations:** reusable Terraform modules, environment-specific variables, health checks, bounded bootstrap retries, and HCP Terraform Cloud remote state.

## Environments

| Environment | Git branch | HCP Terraform workspace |
|---|---|---|
| Development | `dev` | `dev-Terraform-cloud` |
| Production | `prod` | `prod-Terraform-Cloud` |
| Preproduction | `preprod` | `preprod-Terraform-cloud` |

Each active branch has an HCP Terraform `cloud` backend that targets its matching workspace. HCP Terraform owns remote state and runs plans and applies remotely; the retired local and S3 state workflows are not used for these environments. The original `default` deployment is historical and is not a fourth active environment.

The normal workflow is VCS-driven: connect each HCP workspace to this GitHub repository and its matching branch, keep the Terraform working directory at the repository root, then push changes to queue a remote plan. Review the selected workspace and plan before approving an apply. The HCP screenshots later in this README document the workspace inventory and the development VCS setup.

Set public hostnames through each environment branch's `application_hostnames` values or HCP Terraform variables. Hostnames must be unique across simultaneously deployed environments because Route 53 record names are shared in the hosted zone.

The WordPress screenshot records the site at the time it was captured. The tooling application is deployed as a separate private application tier behind its own internal load balancer.

![WordPress website deployed on the AWS platform](images/wordpress.png)

## Architecture

```text
                             Internet
                                |
                         Route 53 / ACM
                                |
                    Internet-facing External ALB
                         (HTTP -> HTTPS)
                                |
                         Nginx instances
                         Public subnets
                         Auto Scaling Group
                                |
                     Internal Application ALB
                         /                \
                        /                  \
           WordPress ASG              Tooling ASG
              Private                     Private
               subnets                    subnets
                  |                          |
                  +----------+---------------+
                             |
                    Shared Amazon EFS
                             |
                      Amazon RDS MySQL
                     (private subnets)

                         Bastion host
                         Public subnet
                     Restricted SSH access
```

### Request flow

1. DNS resolves the application's domain to the external Application Load Balancer.
2. HTTP requests are redirected to HTTPS by the external ALB.
3. ACM provides the TLS certificate.
4. The ALB sends traffic to Nginx instances in the public subnets.
5. Nginx routes `/wordpress/` to the WordPress internal load balancer and `/tooling/` to the tooling internal load balancer.
6. WordPress and tooling instances run in private subnets behind internal ALBs.
7. The applications share persistent files through EFS access points.
8. Both applications connect to a private RDS MySQL database.
9. When enabled, the bastion provides restricted SSH administration of Nginx and private web servers.

## AWS Resources

| Service | Purpose |
|---|---|
| VPC | Isolated network for the complete application stack |
| Public subnets | Internet-facing Nginx instances and optional bastion host |
| Private subnets | WordPress, tooling, RDS, and internal load balancers |
| Internet Gateway | Provides internet access to public subnets |
| NAT Gateway | Provides outbound internet access for private instances |
| Elastic IP | Public address for the NAT Gateway |
| External ALB | Public entry point with HTTP-to-HTTPS redirection |
| Internal ALBs | Private routing for WordPress and tooling |
| Auto Scaling Groups | Maintains and scales application instances |
| EC2 launch templates | Defines AMI, instance type, security groups, and bootstrap scripts |
| Amazon EFS | Shared persistent application storage |
| EFS access points | Separates WordPress and tooling paths and POSIX permissions |
| Amazon RDS MySQL | Application database |
| KMS | Encrypts RDS and EFS resources |
| ACM | Provides the public TLS certificate |
| Route 53 | Hosts DNS records and ACM validation records |
| Security groups | Enforce least-privilege network traffic |

## Repository layout

```text
.
|-- Main.tf                 # Root module composition
|-- acm.tf                  # ACM certificate and DNS validation
|-- backends.tf             # HCP Terraform workspace and provider configuration
|-- data.tf                 # Amazon Linux AMI and public hosted-zone lookups
|-- terraform.tfvars        # Environment values on the checked-out branch
|-- variables.tf            # Root input variables
|-- outputs.tf              # Exported Terraform values
|-- providers.tf            # AWS provider and default tags
|-- modules/
|   |-- Networking/         # VPC, subnets, routing, NAT, and EIP
|   |-- Security_group/     # Tier-specific security groups
|   |-- Rds/                # KMS key and private MySQL database
|   |-- Efs/                # Encrypted file system and access points
|   |-- Alb/                # Public/internal ALBs, listeners, targets, DNS
|   |-- Asg/                # Launch templates, ASGs, and CPU scaling
|   `-- Compute/            # Bastion EC2 instance
|-- scripts/
|   |-- nginx.sh            # Nginx reverse-proxy bootstrap
|   |-- wordpress.sh        # WordPress and EFS bootstrap
|   |-- tooling.sh          # Tooling application bootstrap
|   `-- bastion.sh          # Bastion software bootstrap
`-- images/                 # AWS resource and HCP Terraform screenshots
```

## Module breakdown

### Networking

The networking module creates:

- A VPC with DNS support and hostnames
- One public and one private subnet for each availability zone
- An Internet Gateway for public traffic
- A NAT Gateway for private outbound traffic
- Separate public and private route tables

The default VPC CIDR is `172.16.10.0/24`. Terraform divides it into public subnets first, then private subnets.

![VPC topology for the environments](images/vpc.png)

The Elastic IP console captures the public addresses used by the environments. The NAT Gateway provides private-subnet instances with outbound internet access without assigning public addresses to application instances.

### Security groups

The security-group module creates network boundaries for:

| Security group | Allowed access |
|---|---|
| External ALB | HTTP and HTTPS from the internet |
| Nginx | HTTP from the external ALB; SSH from the bastion security group when enabled |
| Internal ALBs | Application HTTP traffic from Nginx |
| Web servers | HTTP from internal ALBs; SSH from the bastion security group when enabled |
| RDS | MySQL traffic only from web servers |
| EFS | NFS traffic only from web servers |
| Bastion | SSH only from configured administrator CIDRs |

The bastion security group admits SSH only from `bastion_admin_cidrs`. When enabled, Nginx and private web servers admit SSH only from the bastion security group; they do not accept direct internet SSH.

![Security groups created for the application tiers](images/security-group.png)

The security-group screenshot documents the tier boundaries. Traffic is restricted between the external ALB, Nginx, internal ALBs, web servers, RDS, EFS, and optional bastion host.

### RDS

The RDS module provisions:

- MySQL 8.4
- `db.t3.micro`
- 20 GB GP3 storage
- Storage encryption
- A customer-managed KMS key
- Private placement in database subnets
- A database subnet group
- Database access restricted to the web-server security group

![Encrypted RDS database configuration](images/db.png)

Each environment receives a private MySQL database. The RDS module uses encrypted storage and a customer-managed KMS key; application credentials are stored separately in Secrets Manager.

### EFS

EFS provides shared application storage across instances and availability zones. Separate access points are created for:

- `/wordpress` - owned by UID/GID `1000`
- `/tooling` - owned by UID/GID `1001`

![EFS file system and mount targets](images/efs.png)

Both mount targets and access points support secure, persistent deployment across replacement EC2 instances.

Each environment has encrypted shared storage for persistent application files. The separate access points keep WordPress and tooling files isolated.

### Load balancers

For each environment, the project creates:

- One internet-facing external ALB
- One internal ALB for WordPress
- One internal ALB for tooling
- One target group and listener for each application tier

The external ALB redirects port 80 traffic to HTTPS. The HTTPS listener uses an ACM certificate. Internal ALBs route traffic only from Nginx.

![The external and internal Application Load Balancers](images/load-balancers.png)

The screenshot captures public entry points and private application load balancers from an earlier deployment.

![HTTP target groups connected to the load balancers](images/target-group.png)

The target groups connect the external ALBs to Nginx and the internal ALBs to the WordPress and tooling instances. Health checks let the load balancers route traffic only to healthy instances.

### Auto Scaling

Every application tier uses a launch template and an Auto Scaling Group:

- Amazon Linux 2023 AMI discovered automatically
- IMDSv2 required
- A target tracking CPU policy set to 60 percent
- ELB health checks when attached to a target group
- 300-second health-check grace period

Capacity is configured per tier with `asg_capacities` in the checked-out branch's `terraform.tfvars` and may be overridden by HCP Terraform workspace variables. The configuration allows up to three WordPress instances and two Tooling and Nginx instances; each tier starts with `min_size` and `desired_capacity` set to one. Terraform validates that capacities are whole numbers and satisfy `min_size <= desired_capacity <= max_size`.

The configured maximum is only a ceiling; it does not launch or charge for extra instances by itself. Target tracking can scale out when average CPU exceeds 60 percent, up to that ceiling. Raising the minimum or desired capacity increases ongoing EC2 cost; a minimum of one is a cost-conscious baseline, not a high-availability setting.

#### Controlled scaling example

The checked-in configuration allows up to three WordPress instances. Check the actual ASG name in the console or derive it from the environment and `wordpress_asg_name`, then run:

```bash
ASG_NAME="dev-chuks-wordpress"
aws autoscaling set-desired-capacity \
  --auto-scaling-group-name "$ASG_NAME" \
  --desired-capacity 2 \
  --honor-cooldown
aws autoscaling wait group-in-service --auto-scaling-group-names "$ASG_NAME"
aws autoscaling describe-auto-scaling-groups \
  --auto-scaling-group-names "$ASG_NAME" \
  --query 'AutoScalingGroups[0].[MinSize,DesiredCapacity,MaxSize,Instances[*].[InstanceId,LifecycleState,HealthStatus]]' \
  --output table
```

Confirm both instances become `InService` and healthy in the WordPress target group. Scale back to the cost baseline when finished:

```bash
aws autoscaling set-desired-capacity \
  --auto-scaling-group-name "$ASG_NAME" \
  --desired-capacity 1 \
  --honor-cooldown
aws autoscaling wait group-in-service --auto-scaling-group-names "$ASG_NAME"
```

This is an intentional, billable operation; verify EC2 quotas, subnet IP capacity, and application health first. The ASG ignores Terraform drift in `desired_capacity` so CPU policies and manual scaling are not immediately undone by a later apply. The configured desired capacity is used when the ASG is first created; use the AWS API or scaling policies for subsequent runtime capacity changes.

#### Replacement, scalability, and availability

- **Instance replacement** restores the configured desired count after an instance fails. With a desired count of one, the replacement restores service only after launch and health checks; it does not provide a second instance during that recovery.
- **Horizontal scalability** adds or removes instances to change serving capacity. A maximum above one permits scale-out, and the CPU target-tracking policy can initiate it; this is distinct from increasing an instance's size.
- **High availability** requires multiple healthy instances across separate Availability Zones at the same time (typically `min_size >= 2` and `desired_capacity >= 2`), plus resilient dependencies. The current cost-conscious configuration uses one minimum instance per tier, and RDS is not configured for Multi-AZ, so this stack is not fully highly available.

![EC2 launch templates used by the application tiers](images/lt.png)

Launch templates define the AMI, instance type, security groups, metadata settings, and bootstrap user data used when Auto Scaling launches or replaces instances.

![EC2 instances provisioned across the application tiers](images/ec2.png)

The EC2 screenshot documents application and bastion instances from an earlier deployment, including their instance types and Availability Zones.

![The Auto Scaling Groups maintaining desired capacity](images/asg.png)

The Auto Scaling Groups screenshot documents the per-tier groups. They maintain desired capacity, replace unhealthy instances, and scale up to the per-environment limits configured in Terraform.

## Prerequisites

You need the following before deploying:

1. Access to the `Chuks_Tech` HCP Terraform organization and the VCS-connected workspace for the target environment.
2. The HCP workspace configured for Terraform `1.14.x`, remote execution, and AWS credentials with permissions for EC2, VPC, ELB, ASG, RDS, EFS, KMS, ACM, Route 53, IAM, and Secrets Manager.
3. An EC2 key pair in the selected AWS region, if the bastion is enabled.
4. A public Route 53 hosted zone for `chuksapp.online`.
5. AWS CLI, `jq`, and a MySQL client on the operator host used to provision application DB accounts and run operational checks.
6. Network access from the operator host to the private RDS endpoint for the DB-account provisioning step, and outbound access from instances to required package repositories and pinned GitHub sources.
7. Optionally, Terraform CLI `1.14.x` for local formatting checks; it is not required for HCP VCS deployments.

The Terraform deployment itself runs in HCP Terraform; local AWS credentials are not used by VCS-driven runs. For operator-side AWS CLI tasks, confirm the active AWS identity and region:

```bash
aws sts get-caller-identity
aws configure get region
```

### Required AWS setup

#### EC2 key pair

Create or select an EC2 key pair. The checked-in configuration references `pro18`.
On Linux/macOS, restrict the private key permissions:

```bash
chmod 400 pro18.pem
```
On Windows, keep the downloaded key file in a secure location.

#### Route 53 hosted zone

The project looks up `chuksapp.online` as a public hosted zone. It must already exist in Route 53 and its nameservers must be configured with the domain registrar.

#### HCP Terraform Cloud

The HCP Terraform organization is `Chuks_Tech`. The active environment branches target these workspaces:

| Branch | HCP Terraform workspace |
|---|---|
| `dev` | `dev-Terraform-cloud` |
| `prod` | `prod-Terraform-Cloud` |
| `preprod` | `preprod-Terraform-cloud` |

![HCP Terraform workspace list showing dev, preprod, and prod workspaces](images/cloud-workspaces.png)

Connect each workspace to this GitHub repository and its matching branch. Set the Terraform working directory to the repository root (leave the field blank). Configure AWS credentials and required Terraform variables in each workspace. The `dev` VCS settings screenshot shows branch-based runs and Auto Apply disabled; review and approve plans according to the policy configured for each workspace.

![HCP Terraform VCS settings connected to the dev branch](images/dev-vcs-setup.png)

![Development workspace overview showing its connected repository and remote execution](images/cloud-overview-dev.png)

![Development workspace run details showing a completed apply](images/dev-run.png)

HCP Terraform performs initialization, planning, and applying remotely for VCS-driven runs. The environment backend selectors in `backends.tf` must match the workspace names above. Do not use the historical local workspace-selection or S3 state-migration procedures.

## Configuration

Each environment branch has its own `terraform.tfvars`; there is no checked-in `dev.tfvars`. HCP Terraform workspace variables can override Terraform variables, so review both the checked-out branch values and the selected workspace variables before planning.

The checked-in `dev` branch currently sets `environment = "default"`. Set the effective HCP Terraform value to `dev` (or update that branch's `terraform.tfvars`) before applying, so resource names and tags identify the development environment. The `prod` and `preprod` branches set their respective environment labels.

The `prod` and `preprod` variable files currently use the same public hostnames. Assign unique `application_hostnames` to each simultaneously deployed environment in its branch or HCP workspace variables; otherwise their Route 53 records will conflict. Also use environment-specific RDS identifiers, KMS aliases, final snapshot identifiers, and secret names where those resources are intended to be separate. Shared root defaults such as `chuks-db-identifier`, `alias/terraform_key`, and `chuks-db-final-snapshot` must not be reused across independent environments.

RDS manages its master password in AWS Secrets Manager. Terraform generates separate application passwords and stores them in dedicated WordPress and Tooling secrets. HCP Terraform state contains sensitive values; restrict workspace access.

Before deploying, set the bastion administrator CIDR to your current trusted IP and use an existing key pair:

```hcl
enable_bastion      = true
bastion_admin_cidrs = ["YOUR_PUBLIC_IP/32"]
keypair             = "YOUR_EC2_KEY_PAIR"
```

`enable_bastion` defaults to `false`. When enabled, the bastion security group admits SSH only from `bastion_admin_cidrs`.

## Deployment

For normal deployments, commit and push changes to the branch connected to the intended HCP Terraform workspace. HCP checks out the branch, initializes the configuration, creates a remote plan, and queues it for review. Confirm the workspace, variable values, and plan before approving an apply. Do not run local `terraform apply`, select local CLI workspaces, or migrate state from S3 for these environments.

For a first deployment, create the database and application secrets before allowing application instances to launch:

1. In the target environment branch, temporarily set each tier's `min_size` and `desired_capacity` to `0` in `asg_capacities` (keep `max_size` at or above the intended later capacity). Push the change and approve the HCP plan. This provisions networking, RDS, EFS, load balancers, and secrets without launching application instances.
2. From a host with private RDS network access, use the three secret ARNs shown in that workspace's HCP **Outputs** page to provision the restricted MySQL accounts:

   ```bash
   RDS_MASTER_SECRET_ARN="paste-rds-master-secret-arn"
   WORDPRESS_SECRET_ARN="paste-wordpress-secret-arn"
   TOOLING_SECRET_ARN="paste-tooling-secret-arn"

   bash scripts/provision-db-users.sh \
     "$RDS_MASTER_SECRET_ARN" \
     "$WORDPRESS_SECRET_ARN" \
     "$TOOLING_SECRET_ARN"
   ```

3. Restore the intended nonzero `min_size` and `desired_capacity` in that branch or its HCP workspace variables, push the change, then review and approve the next HCP plan. Repeat independently for each environment.

For local formatting checks before pushing, run:

```bash
terraform fmt -check -recursive
```

HCP Terraform performs the deployment plan and apply; the VCS-driven workflow does not require local `terraform init`, `plan`, or `apply`.


### Deployment order

Terraform uses module dependencies and resource references to create the environment in this order:

1. VPC and networking
2. Security groups
3. RDS, KMS, and database subnet group
4. EFS and access points
5. ACM certificate and Route 53 validation
6. Internal and external load balancers
7. Launch templates and Auto Scaling Groups
8. Bastion instance

Instance bootstrap scripts configure packages and application state after EC2 starts.

## Bootstrap behavior

### Nginx

The Nginx bootstrap script:

- Updates Amazon Linux
- Installs Nginx
- Creates an internal reverse proxy
- Adds a `/healthz` endpoint
- Routes `/wordpress/` and `/tooling/`
- Enables and starts Nginx

The external load balancer health check uses `/healthz`.

The Nginx instances run in the public subnets and act as the controlled entry point between the internet-facing ALB and the private application ALBs.

### WordPress

The WordPress bootstrap script:

- Installs Apache, PHP, MariaDB clients, AWS CLI, and EFS utilities
- Mounts the EFS `/wordpress` access point
- Retrieves the WordPress-only database secret using its instance role
- Verifies the configured WordPress release archive SHA-256 before installation
- Configures `wp-config.php` to use the WordPress database account
- Checks database authentication, shared-storage write access, and local HTTP readiness before completing

The secret value is not passed through EC2 user data. The WordPress instance role can read only the WordPress secret; its database account has privileges only on the `wordpress` database.

WordPress instances use the EFS `/wordpress` access point for persistent files and connect to the private RDS database for application data.

### Tooling

The tooling bootstrap script:

- Mounts the EFS `/tooling` access point
- Installs the Tooling source from a pinned, immutable Git commit archive
- Retrieves the Tooling-only database secret using its instance role
- Checks database authentication, shared-storage write access, and local HTTP readiness before completing
- Configures Apache to read database environment variables and creates the `users` table idempotently

![Tooling application deployed on the AWS platform](images/tooling.png)

`wordpress_version`, `wordpress_sha256`, and `tooling_git_ref` pin the application releases. The shared EFS bootstrap lock serializes initialization across instances using the same access point. Replacements reuse the existing versioned files; they do not pull newer code. If an EFS installation does not match its configured pin, bootstrap fails clearly rather than overwriting shared application files.

The tooling instances mount the separate `/tooling` EFS access point. Their instance role can read only the Tooling secret, and the database account is limited to the `tooling` database.

### Bootstrap retries and replacement verification

Bootstrap operations retry transient package-repository, EFS mount, Secrets Manager, database, and local HTTP failures with bounded exponential backoff. Each application validates its actual database credentials with `SELECT 1`, tests EFS write access, and checks its local HTTP endpoint before cloud-init completes. Failed prerequisites remain visible in `/var/log/cloud-init-output.log`; a failed bootstrap does not silently report success.

The configured WordPress release is `7.2`, verified against its pinned SHA-256 checksum. Tooling is pinned to commit `c201c3afc987ffbcdf42b0bc2f214ae2e5d932f6`. Keep these values aligned with the contents already on EFS. A version change requires a planned application rollout and an EFS backup; changing the pin alone intentionally stops a replacement from serving mismatched shared files.

To verify a replacement in the development environment without intentionally taking the application offline:

1. Temporarily set the `wordpress` and `tooling` capacities in the `dev` branch's `terraform.tfvars` (or its HCP workspace variables) as shown. Push the change and approve the HCP plan. This temporarily adds one EC2 instance to each of those tiers and increases cost; restore the original capacities after the test.

   ```hcl
   asg_capacities = {
     wordpress = { min_size = 2, max_size = 2, desired_capacity = 2 }
     tooling   = { min_size = 2, max_size = 2, desired_capacity = 2 }
     nginx     = { min_size = 1, max_size = 2, desired_capacity = 1 }
   }
   ```
2. Wait until both targets in each internal ALB target group are healthy. Through the bastion, run the WordPress command on one healthy WordPress instance and the Tooling command on one healthy Tooling instance:

   ```bash
   sudo install -d /var/www/html/wordpress/wp-content/uploads
   printf 'efs-replacement-check\n' | sudo tee /var/www/html/wordpress/wp-content/uploads/replacement-check.txt >/dev/null
   ```

   ```bash
   printf 'efs-replacement-check\n' | sudo tee /var/www/html/tooling/html/replacement-check.txt >/dev/null
   ```

3. Use `aws autoscaling describe-auto-scaling-groups` to select one instance from `dev-chuks-wordpress`, then terminate it without reducing desired capacity. Repeat for `dev-chuks-tooling` only after the WordPress replacement is healthy:

   ```bash
   aws autoscaling terminate-instance-in-auto-scaling-group \
     --instance-id i-REPLACE_WITH_INSTANCE_ID \
     --no-should-decrement-desired-capacity
   ```

4. Wait for the replacement to become `InService` and healthy in its internal target group. Connect to it through the bastion and confirm its cloud-init log contains the EFS write check, database `SELECT` check, and bootstrap-completed message:

   ```bash
   sudo grep -E 'EFS mount and write|database authentication and SELECT|bootstrap completed' /var/log/cloud-init-output.log
   ```

   These checks prove the replacement mounted shared storage and authenticated to RDS before starting traffic.
5. Confirm the shared files and application traffic survive the replacement:

   ```bash
   set -e
   for request in $(seq 1 30); do
     curl --fail --show-error --connect-timeout 5 --max-time 15 https://dev-wordpress.chuksapp.online/wp-content/uploads/replacement-check.txt
     curl --fail --show-error --connect-timeout 5 --max-time 15 https://dev-tooling.chuksapp.online/replacement-check.txt
     sleep 2
   done
   ```

   Repeat each request while the replacement is initializing; the other healthy target should continue serving traffic, and the marker should remain available from the shared EFS access point.
6. Remove the test files by running these commands on their respective app instances through the bastion:

   ```bash
   # On a WordPress instance
   sudo rm -f /var/www/html/wordpress/wp-content/uploads/replacement-check.txt
   # On a Tooling instance
   sudo rm -f /var/www/html/tooling/html/replacement-check.txt
   ```

   Restore the original capacities in the `dev` branch or its HCP workspace variables, push the change, and approve the HCP plan. Since the ASGs ignore Terraform drift in `desired_capacity`, explicitly return them to the baseline size from the AWS CLI host if needed:

   ```bash
   aws autoscaling set-desired-capacity --auto-scaling-group-name dev-chuks-wordpress --desired-capacity 1
   aws autoscaling set-desired-capacity --auto-scaling-group-name dev-chuks-tooling --desired-capacity 1
   ```

This procedure is documented but has not been run against AWS in this session. It requires a deployed development environment, resolvable DNS, and the temporary extra EC2 capacity.

### Provisioning application database accounts

Before deploying the application instances, run the database provisioning script from a host that can reach the private RDS endpoint and has AWS CLI, `jq`, and the MySQL client installed. The operator's AWS identity needs `secretsmanager:GetSecretValue` access to the RDS master secret and both application secrets. The EC2 application roles do not have access to the master secret or to each other's secret. Copy the three secret ARNs from the selected HCP workspace's **Outputs** page:

```bash
RDS_MASTER_SECRET_ARN="paste-rds-master-secret-arn"
WORDPRESS_SECRET_ARN="paste-wordpress-secret-arn"
TOOLING_SECRET_ARN="paste-tooling-secret-arn"

bash scripts/provision-db-users.sh \
  "$RDS_MASTER_SECRET_ARN" \
  "$WORDPRESS_SECRET_ARN" \
  "$TOOLING_SECRET_ARN"
```

The script creates the `wordpress` and `tooling` databases, creates distinct `wordpress_app` and `tooling_app` accounts, and grants each account privileges only on its respective database. Run it again after rotating either application secret so the corresponding MySQL password is updated.

### Bastion

When `enable_bastion` is true, the Compute module creates one bastion and runs `scripts/bastion.sh`, which updates Amazon Linux 2023 and installs Git and Ansible. IMDSv2 is required. The bastion security group admits SSH only from `bastion_admin_cidrs`; the Nginx and web-server security groups admit SSH only from the bastion security group.

Use the local private key with OpenSSH `ProxyJump`; do not copy it to the bastion or enable agent forwarding:

```bash
BASTION_IP="paste-bastion-public-ip-from-HCP-Outputs"
PRIVATE_INSTANCE_IP="10.0.2.123"
EC2_KEY_FILE="path/to/your-key.pem"
ssh -i "$EC2_KEY_FILE" -J "ec2-user@${BASTION_IP}" "ec2-user@${PRIVATE_INSTANCE_IP}"
```

Set `enable_bastion = false` to create no bastion and open no SSH ingress. In that case, the `root_bastion_public_ip` output is null.

## DNS and TLS

The ACM module:

- Requests a certificate for `chuksapp.online`
- Requests a wildcard certificate for `*.chuksapp.online`
- Creates DNS validation records in Route 53
- Waits for certificate validation

The hostname values come from `application_hostnames` in the checked-out environment branch or its HCP workspace variables. Example distinct names are `dev-wordpress.chuksapp.online` / `dev-tooling.chuksapp.online`, `wordpress.chuksapp.online` / `tooling.chuksapp.online` for production, and `preprod-wordpress.chuksapp.online` / `preprod-tooling.chuksapp.online` for preproduction. The checked-in `prod` and `preprod` variable files currently use the same hostnames, so set unique HCP workspace overrides before deploying them simultaneously. The wildcard ACM certificate covers these subdomains.

The Nginx bootstrap receives those same hostname values. Its WordPress virtual host proxies to the WordPress internal ALB, and its Tooling virtual host proxies to the Tooling internal ALB. The internal ALBs remain private and are addressed by their DNS names from Nginx; they do not get the public application records.

The external ALB terminates TLS and sets `X-Forwarded-Proto` from the client connection ([AWS documentation](https://docs.aws.amazon.com/elasticloadbalancing/latest/application/x-forwarded-headers.html)). Nginx forwards that value in `X-Forwarded-External-Proto` as well as `X-Forwarded-Proto`. The internal ALB receives HTTP from Nginx, so its standard `X-Forwarded-Proto` describes that internal hop and may be `http`; the applications use the preserved external-protocol header instead. Apache maps it to HTTPS-aware PHP request variables. WordPress also pins `WP_HOME` and `WP_SITEURL` to its configured HTTPS hostname, while Tooling sets its session cookie secure before starting the session.

TLS terminates at the internet-facing ALB. The ALB-to-Nginx and Nginx-to-internal-ALB-to-application connections remain HTTP inside the VPC; preserving the external scheme does not encrypt those internal hops.

After applying all three environments, verify each configured hostname independently over HTTPS. Update the example hostnames below if the HCP workspace variables use different values:

```bash
set -e
for url in \
  https://wordpress.chuksapp.online/ \
  https://tooling.chuksapp.online/login.php \
  https://dev-wordpress.chuksapp.online/ \
  https://dev-tooling.chuksapp.online/login.php \
  https://preprod-wordpress.chuksapp.online/ \
  https://preprod-tooling.chuksapp.online/login.php
do
  curl --fail --silent --show-error --location --max-time 30 \
    --output /dev/null --write-out '%{http_code} %{url_effective}\n' "$url"
done
```

Each request should finish with an HTTP 200 response at the matching hostname. This confirms DNS, TLS, Nginx host routing, and the correct internal ALB are aligned for both applications in each environment.

Verify that clear-text requests are redirected to HTTPS and that the Tooling session cookie is secure:

```bash
for host in \
  wordpress.chuksapp.online \
  tooling.chuksapp.online \
  dev-wordpress.chuksapp.online \
  dev-tooling.chuksapp.online \
  preprod-wordpress.chuksapp.online \
  preprod-tooling.chuksapp.online
do
  curl --silent --show-error --output /dev/null \
    --write-out "$host %{http_code} %{redirect_url}\n" "http://$host/"
done

curl --silent --show-error --dump-header - --output /dev/null \
  https://tooling.chuksapp.online/login.php | grep -i '^set-cookie:.*secure'
curl --silent --show-error --dump-header - --output /dev/null \
  https://dev-tooling.chuksapp.online/login.php | grep -i '^set-cookie:.*secure'
curl --silent --show-error --dump-header - --output /dev/null \
  https://preprod-tooling.chuksapp.online/login.php | grep -i '^set-cookie:.*secure'
```

The HTTP checks should report a 301 redirect whose destination uses `https://`. The cookie checks should show the `Secure` attribute. The HTTPS request loop above follows redirects and fails on HTTP errors or redirect loops.

## State management

Terraform state is stored remotely in HCP Terraform Cloud. Workspace access controls and HCP Terraform's state management replace the S3 state bucket and S3 locking configuration. State can contain sensitive values, so restrict HCP organization and workspace access.

The application-bucket `removed` blocks are branch-specific. The `dev` and `prod` branches retain those buckets with `destroy = false`; the `preprod` branch currently uses `destroy = true`, which allows Terraform to delete them. Review the selected branch's plan before applying. The retired Terraform state-bucket configuration is no longer managed; its AWS bucket is left untouched.

Inspect state and outputs in the selected HCP Terraform workspace's **State** and **Outputs** pages. HCP Terraform is the source of truth; do not create or use local state or an S3 backend.

## Outputs

The root module outputs IDs and references for resources such as:

- VPC ID
- Security-group IDs
- RDS database ID
- Bastion details
- Latest AMI ID
- Route 53 hosted-zone ID

Display outputs in the selected HCP Terraform workspace's **Outputs** page.

## Verification

The included screenshots document resources created during deployment, including the WordPress site, VPC security boundaries, load balancers, target groups, launch templates, and EC2 instances. Screenshots are point-in-time evidence; check live AWS health before relying on an endpoint.

Use these additional AWS and browser checks after deployment:

1. Open the external ALB DNS name or configured domain in a browser.
2. Confirm HTTP redirects to HTTPS.
3. Confirm the ACM certificate is valid.
4. Visit `/wordpress/`.
5. Visit `/tooling/`.
6. Check `/healthz` for a plain-text `ok` response.
7. Confirm WordPress and tooling instances appear in their target groups as healthy.
8. Confirm RDS is private and not publicly accessible.
9. Confirm EFS mount targets exist in private subnets.

## Cleanup

To destroy the development environment when it is no longer needed, queue a destroy plan from the `dev-Terraform-cloud` HCP workspace, then review and approve it there. Do not destroy production or preproduction as routine cleanup.

Before destroying, review the plan and consider that RDS:

- Has `deletion_protection = false`
- Creates a final snapshot when deleted
- Uses `skip_final_snapshot = false`

Terraform state remains in HCP Terraform Cloud when an application environment is destroyed. Existing S3 buckets are no longer managed by this configuration and are not destroyed by it. The Route 53 hosted zone is also managed separately.

## Security considerations

- Restrict bastion SSH access to a known public IP or corporate network.
- Keep the RDS master credential and application credentials in Secrets Manager; restrict application roles to their own application secret.
- Protect Terraform state because it contains generated application secret values, and rotate credentials according to organizational policy.
- Use private subnets for application and database instances.
- Keep EFS and RDS security groups limited to application traffic.
- Enable CloudTrail and infrastructure logging.
- Keep bootstrap user data limited to secret references and use IAM roles for EC2 access.
- Use remote CI/CD service credentials instead of local AWS access keys.
- Restrict access to HCP Terraform workspaces because state contains sensitive values.

## Troubleshooting

### HCP Terraform workspace cannot be selected

Confirm that the selected branch's `backends.tf` workspace name exactly matches the workspace in the `Chuks_Tech` organization. Confirm the HCP workspace is connected to the expected repository branch and that its working directory is blank (the configuration is at the repository root).

### HCP run cannot find Terraform files

Set the HCP workspace working directory to the repository root. Do not set it to `dev/`, `prod/`, or `preprod/`; those directories do not contain the Terraform configuration.

### Route 53 hosted zone not found

Verify that `chuksapp.online` is a public hosted zone in the active AWS account.

### ACM certificate is not issued

Confirm the hosted zone nameservers point to the correct Route 53 delegation and wait for DNS validation.

### Instances fail EFS mounts

Verify the security groups allow TCP 2049 from web servers and that private subnets have route access to the mount targets.

### WordPress or tooling is unhealthy

Inspect Apache/PHP logs by connecting through the bastion:

```bash
sudo journalctl -u httpd
sudo systemctl status httpd
sudo systemctl status php-fpm
sudo tail -n 100 /var/log/httpd/error_log
```

### RDS connection fails

Confirm:

- The database security group allows TCP 3306 from the web-server security group
- The RDS endpoint and port are passed by Terraform
- The RDS username and password are correct
- Private DNS and routing are available

## Learning outcomes

This project demonstrates how to:

- Split Terraform infrastructure into reusable modules
- Use branch-specific `terraform.tfvars` values and HCP workspace variables
- Create public and private AWS networks
- Control traffic with security groups
- Use NAT and Internet Gateways correctly
- Deploy applications with launch templates and Auto Scaling
- Place load balancers and targets across availability zones
- Mount shared storage with EFS access points
- Encrypt databases and filesystems with KMS
- Manage DNS and certificates with Route 53 and ACM
- Run VCS-driven plans and applies with HCP Terraform remote state
- Bootstrap EC2 servers with shell scripts
