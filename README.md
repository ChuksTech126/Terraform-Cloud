# Multi-Environment AWS Web Platform Built with Terraform

I designed and built a modular AWS platform that deploys a WordPress website and a separate internal tooling application. Terraform root and child modules provision the network, traffic flow, compute, storage, database, and security layers. The platform is deployed in three environments: `dev`, `prod`, and `preprod`. Each active environment must use its own HCP Terraform workspace and state.

## What I built

- **Network foundation:** a VPC with public and private subnets across two Availability Zones, internet and NAT gateways, route tables, and an Elastic IP.
- **Web traffic path:** Route 53 and ACM connect public hostnames to an internet-facing ALB. Nginx reverse-proxy instances forward requests to private WordPress and tooling ALBs.
- **Application tiers:** launch templates and Auto Scaling Groups run WordPress, tooling, and Nginx on Amazon Linux in the appropriate subnets.
- **Persistent data:** encrypted EFS filesystems and separate access points provide shared application files; private RDS MySQL instances store application data.
- **Security controls:** tier-specific security groups, IMDSv2, Secrets Manager credentials, scoped EC2 roles, KMS encryption, and an optional bastion restricted to administrator CIDRs.
- **Operations:** reusable Terraform modules, environment-specific variables, health checks, bounded bootstrap retries, and HCP Terraform Cloud remote state.

## Environments and deployment progression

The project began with a base deployment and has since been extended to three active environments:

| Environment | Git branch | HCP Terraform workspace shown in the console | Purpose |
|---|---|---|---|
| Development | `dev` | `dev-Terraform-cloud` | Test infrastructure and application changes |
| Production | `prod` | `prod-Terraform-Cloud` | Production deployment |
| Preproduction | `preprod` | `preprod-Terraform-cloud` | Validate changes before production |

The base/default deployment was the initial implementation and is not one of the three active environments. The repository also contains `main`, `Test`, and `UAT` branch configurations. They are additional configurations, not part of the three-environment deployment described above. In the current branch configurations, both `main` and `Test` select the HCP Terraform workspace named `cloud-migration`; do not treat them as isolated states until they are assigned distinct workspaces.

Each environment must keep its Terraform state separate. In HCP Terraform, set the VCS branch and working directory (repository root; leave the directory blank) on each workspace. The `.tf` configuration files are stored at the repository root.

The checked-in `dev` branch's `terraform.tfvars` currently sets `environment = "default"`. Set the effective value to `dev` in that branch or its HCP Terraform workspace before applying, so AWS resource names and tags identify the development environment.

The checked-in environment configuration supplies the environment label and infrastructure values. HCP Terraform workspace variables may override Terraform variables, so review the workspace variables as well as that branch's `terraform.tfvars` before planning.

The configuration supports public WordPress and Tooling hostnames through `application_hostnames`. Use distinct Route 53 record names for simultaneously deployed environments. The common `terraform.tfvars` examples use `wordpress.chuksapp.online` and `tooling.chuksapp.online`; reusing those names in multiple workspaces would cause DNS record conflicts. A development naming example is `dev-wordpress.chuksapp.online` and `dev-tooling.chuksapp.online`; choose and configure a separate pair for preproduction.


The WordPress screenshot records the `CHUKS_LEARNING_PLATFORM` site at the time it was captured. The tooling application is deployed as a separate private application tier behind its own internal load balancer.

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
|-- backends.tf             # HCP Terraform Cloud and provider configuration
|-- data.tf                 # Amazon Linux AMI and public hosted-zone lookups
|-- terraform.tfvars        # Environment values for the checked-out branch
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
`-- images/                 # AWS console screenshots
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

![Vpc for the environments](images/vpc.png)

The Elastic IP console captures the public addresses used by the environments. The NAT Gateway provides private-subnet instances with outbound internet access without assigning public addresses to application instances.

The Terraform CLI screenshots record an earlier development-workspace workflow. The current branch-specific HCP Terraform backend configuration selects or identifies the workspace; use the branch-to-workspace mapping above for current deployments.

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

![](images/db.png)

Each environment is intended to receive a private MySQL database. Give each independently managed database a unique RDS identifier and KMS alias; the root variable defaults are shared names and can collide across environments. The RDS module uses encrypted storage and a customer-managed KMS key; application credentials are stored separately in Secrets Manager.

### EFS

EFS provides shared application storage across instances and availability zones. Separate access points are created for:

- `/wordpress` - owned by UID/GID `1000`
- `/tooling` - owned by UID/GID `1001`

![](images/efs.png)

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

The screenshot captures public entry points and private application load balancers from an earlier deployment stage; it is not a complete inventory of the current dev, prod, and preprod environments.

![HTTP target groups connected to the load balancers](images/target-group.png)

The target groups connect the external ALBs to Nginx and the internal ALBs to the WordPress and tooling instances. Health checks let the load balancers route traffic only to healthy instances.

### Auto Scaling

Every application tier uses a launch template and an Auto Scaling Group:

- Amazon Linux 2023 AMI discovered automatically
- IMDSv2 required
- A target tracking CPU policy set to 60 percent
- ELB health checks when attached to a target group
- 300-second health-check grace period

Capacity is configured per tier with `asg_capacities` in the checked-out branch's `terraform.tfvars` or the matching HCP Terraform workspace variables. The current baseline allows up to three WordPress instances and two Tooling and Nginx instances; each tier starts with a minimum and desired capacity of one. Terraform validates that capacities are whole numbers and satisfy `min_size <= desired_capacity <= max_size`.

The configured maximum is only a ceiling; it does not launch or charge for extra instances by itself. Target tracking can scale out when average CPU exceeds 60 percent, up to that ceiling. Raising the minimum or desired capacity increases ongoing EC2 cost; a minimum of one is a cost-conscious baseline, not a high-availability setting. Check the regional EC2 vCPU quota before deploying multiple environments; each default `t3.micro` instance consumes quota.

#### Controlled scaling example

The development WordPress ASG can be scaled up temporarily without changing infrastructure code, provided its configured `max_size` is at least two. Check the actual ASG name in the console or derive it from the environment and `wordpress_asg_name`, then run:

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

The EC2 screenshot documents application and bastion instances from an earlier deployment stage, including their instance types and Availability Zones.

![AWS console showing running EC2 instances in eu-north-1](images/ec22.png)

![The Auto Scaling Groups maintaining desired capacity](images/asg.png)

The Auto Scaling Groups screenshot documents the per-tier groups. They maintain desired capacity, replace unhealthy instances, and scale up to the per-environment limits configured in Terraform.

## Prerequisites

You need the following before deploying:

1. **Terraform 1.14.x**
2. **AWS CLI**, configured with credentials that can create the resources in this project
3. **AWS account permissions** for EC2, VPC, ELB, ASG, RDS, EFS, KMS, ACM, Route 53, IAM, and Secrets Manager
4. An EC2 key pair in the selected AWS region
5. A public Route 53 hosted zone for `chuksapp.online`
6. Access to the HCP Terraform organization and workspaces configured in `backends.tf`
7. AWS credentials configured for the HCP Terraform workspace(s)
8. Network access to the AWS region and GitHub scripts needed during bootstrapping



### Required AWS setup

#### EC2 key pair

Create or select an EC2 key pair. The default configuration references `pro18`
On Linux/macOS, restrict the private key permissions:

```bash
chmod 400 pro18.pem
```
On Windows, keep the downloaded key file in a secure location.

#### Route 53 hosted zone

The project looks up `chuksapp.online` as a public hosted zone. It must already exist in Route 53 and its nameservers must be configured with the domain registrar.

#### HCP Terraform Cloud

The primary deployment workflow is HCP Terraform's VCS-driven workflow. Connect each HCP workspace to this GitHub repository and the matching branch. The Terraform Cloud organization configured in the branches is `Chuks_Tech`; the workspace list screenshot shows the three workspace names above.

![HCP Terraform workspace list showing dev, preprod, and prod workspaces](images/cloud-workspaces.png)

![Development workspace overview showing its connected repository and latest applied run](images/cloud-overview-dev.png)

![HCP Terraform VCS settings connected to the dev branch](images/dev-vcs-setup.png)

![Development workspace run details showing a completed apply](images/dev-run.png)

The screenshots show HCP workspaces named `dev-Terraform-cloud`, `preprod-Terraform-cloud`, and `prod-Terraform-Cloud`; the development VCS settings show the `dev` branch. HCP Terraform is the remote backend for these environments. The former local and S3-backed state workflows are retired; VCS runs use each HCP workspace's connected repository and branch.

The `dev`, `prod`, and `preprod` branch backend selectors target these exact HCP workspace names. Push the corresponding branch updates so HCP VCS runs use the aligned configuration.

The additional `UAT` branch selects `UAT-cloud-migration`. Both `Test` and `main` currently select `cloud-migration`, so those two branches do not have separate state with their present backend configuration. Do not apply both branches as independent environments until their workspaces are separated.

Configure AWS credentials and Terraform variables in each workspace. Set the workspace Terraform working directory to the repository root (leave the field blank); the Terraform files are not in a `preprod/` subdirectory.

For normal changes, push to the environment's connected branch. HCP Terraform checks out the branch, initializes Terraform, creates a plan, and waits for an authorized apply according to workspace settings. Review the selected workspace and plan before applying.

The CLI commands below are optional. `terraform login` and `terraform init` authenticate to and initialize the HCP Terraform backend; they do not configure a local or S3 backend. With HCP remote execution enabled, CLI-triggered plans and applies execute in HCP Terraform. Use the VCS workflow for normal deployments. Run optional CLI commands from the repository root on the intended branch:

```bash
terraform login
terraform init
terraform plan
terraform apply
terraform state list
```

Do not use `terraform workspace select` to switch environments: each branch's `backends.tf` selects or identifies its HCP Terraform workspace. If `terraform init` reports a backend change, confirm the destination workspace before accepting any reconfiguration or state migration.

## Configuration

Each environment branch has its own `terraform.tfvars`; the HCP Terraform workspace may also provide or override variable values. There is no checked-in `dev.tfvars`.

Review at least the environment label, VPC CIDR, RDS identifier, KMS alias, final snapshot identifier, ASG capacities, and public hostnames for the target branch. Names for account-global or hosted-zone resources (including KMS aliases, Secrets Manager secrets, and Route 53 records) must not collide between environments. Use environment-specific values where each environment is intended to own a separate resource.

The root variable defaults for the RDS identifier (`chuks-db-identifier`), KMS alias (`alias/terraform_key`), and final snapshot (`chuks-db-final-snapshot`) are shared names. Set appropriate per-environment values in each workspace or branch configuration before creating separate databases and keys. For an existing database or key, keep its current identity when importing it; changing identifiers can cause replacement or destroy/recreate plans.

RDS manages its master password in AWS Secrets Manager. Terraform generates separate application passwords and stores them in dedicated WordPress and Tooling Secrets Manager secrets. Keep Terraform state encrypted and restrict access because generated secret values are recorded in state.

Before applying, also ensure the bastion administrator CIDR is yours:

```hcl
enable_bastion      = true
bastion_admin_cidrs = ["MY_PUBLIC_IP/32"]
keypair             = "YOUR_EC2_KEY_PAIR"
```

`enable_bastion` defaults to `false`; the shared `terraform.tfvars` example enables one bastion per environment. Set it to `false` to create no bastion and no bastion SSH ingress. When enabled, set `keypair` to an existing EC2 key pair and narrow `bastion_admin_cidrs` to your current public IP.

## Deployment

For routine updates, commit and push changes to the branch connected to the intended HCP Terraform workspace. HCP Terraform initializes the configuration and queues a plan automatically. Review the workspace, variable values, and plan; apply only after confirming the proposed changes are correct.

For a first deployment, provision the application database accounts before allowing the Auto Scaling Groups to launch instances:

1. In the environment branch, temporarily set each tier's `min_size` and `desired_capacity` to `0` in `asg_capacities` (leave `max_size` at or above the intended later capacity). Push the change and apply the HCP Terraform plan. This creates the network, RDS, EFS, load balancers, and secrets without launching the application instances.
2. From a host with private RDS network access, copy the three secret ARNs from the selected HCP workspace's **Outputs** page and provision both restricted MySQL accounts:

```bash
RDS_MASTER_SECRET_ARN="paste-rds-master-secret-arn"
WORDPRESS_SECRET_ARN="paste-wordpress-secret-arn"
TOOLING_SECRET_ARN="paste-tooling-secret-arn"

bash scripts/provision-db-users.sh \
  "$RDS_MASTER_SECRET_ARN" \
  "$WORDPRESS_SECRET_ARN" \
  "$TOOLING_SECRET_ARN"
```

3. Restore the intended nonzero `min_size` and `desired_capacity` in that environment's configuration, push the change, then review and apply the next HCP Terraform plan. Repeat the staged process independently for each environment workspace.

Validate formatting locally before pushing:

```bash
terraform fmt -check -recursive
terraform init -backend=false
terraform validate
```

![Terraform formatting](images/fmt.png)

![Terraform formatting and validation output](images/validate.png)

HCP Terraform runs the actual plan and apply for VCS-driven deployments. Review plans in the selected HCP Terraform workspace before approving an apply.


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

![WordPress application deployment](images/wordpress.png)

WordPress instances use the EFS `/wordpress` access point for persistent files and connect to the private RDS database for application data.

### Tooling

The tooling bootstrap script:

- Mounts the EFS `/tooling` access point
- Installs the Tooling source from a pinned, immutable Git commit archive
- Retrieves the Tooling-only database secret using its instance role
- Checks database authentication, shared-storage write access, and local HTTP readiness before completing
- Configures Apache to read database environment variables and creates the `users` table idempotently

![](images/tooling.png)

`wordpress_version`, `wordpress_sha256`, and `tooling_git_ref` pin the application releases. The shared EFS bootstrap lock serializes initialization across instances using the same access point. Replacements reuse the existing versioned files; they do not pull newer code. If an EFS installation does not match its configured pin, bootstrap fails clearly rather than overwriting shared application files.

The tooling instances mount the separate `/tooling` EFS access point. Their instance role can read only the Tooling secret, and the database account is limited to the `tooling` database.

### Bootstrap retries and replacement verification

Bootstrap operations retry transient package-repository, EFS mount, Secrets Manager, database, and local HTTP failures with bounded exponential backoff. Each application validates its actual database credentials with `SELECT 1`, tests EFS write access, and checks its local HTTP endpoint before cloud-init completes. Failed prerequisites remain visible in `/var/log/cloud-init-output.log`; a failed bootstrap does not silently report success.

The configured WordPress release is `7.2`, verified against its pinned SHA-256 checksum. Tooling is pinned to commit `c201c3afc987ffbcdf42b0bc2f214ae2e5d932f6`. Keep these values aligned with the contents already on EFS. A version change requires a planned application rollout and an EFS backup; changing the pin alone intentionally stops a replacement from serving mismatched shared files.

To verify a replacement in the development environment without intentionally taking the application offline:

1. Temporarily set the development workspace's `asg_capacities` values as shown, then plan and apply. This temporarily adds one EC2 instance to each application tier and increases cost; restore the original values after the test.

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

   Restore the original development workspace capacities and apply. Since the ASGs ignore Terraform drift in `desired_capacity`, explicitly return them to the baseline size from the AWS CLI host:

   ```bash
   aws autoscaling set-desired-capacity --auto-scaling-group-name dev-chuks-wordpress --desired-capacity 1
   aws autoscaling set-desired-capacity --auto-scaling-group-name dev-chuks-tooling --desired-capacity 1
   ```

This procedure is documented but has not been run against AWS in this session. It requires a deployed development environment, resolvable DNS, and the temporary extra EC2 capacity.

### Provisioning application database accounts

Before deploying the application instances, run the database provisioning script from a host that can reach the private RDS endpoint and has AWS CLI, `jq`, and the MySQL client installed. The operator's AWS identity needs `secretsmanager:GetSecretValue` access to the RDS master secret and both application secrets. The EC2 application roles do not have access to the master secret or to each other's secret.

Copy the output ARNs from the HCP Terraform workspace, then pass them as quoted shell variables:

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
BASTION_IP="$(terraform output -raw root_bastion_public_ip)"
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

The hostname values are environment configuration, not Nginx literals. Use a distinct pair for each environment so each Route 53 alias points to only that environment's external ALB. A suggested mapping is:

| Environment | WordPress hostname | Tooling hostname |
|---|---|---|
| `dev` | `dev-wordpress.chuksapp.online` | `dev-tooling.chuksapp.online` |
| `prod` | `wordpress.chuksapp.online` | `tooling.chuksapp.online` |
| `preprod` | `preprod-wordpress.chuksapp.online` | `preprod-tooling.chuksapp.online` |

The committed `prod` and `preprod` variable files currently contain the same default hostnames. If those values are not already overridden in HCP Terraform, assign unique `application_hostnames` to preproduction before applying; otherwise the environments will contend for the same Route 53 records. The wildcard ACM certificate covers these subdomains.

The Nginx bootstrap receives those same hostname values. Its WordPress virtual host proxies to the WordPress internal ALB, and its Tooling virtual host proxies to the Tooling internal ALB. The internal ALBs remain private and are addressed by their DNS names from Nginx; they do not get the public application records.

The external ALB terminates TLS and sets `X-Forwarded-Proto` from the client connection ([AWS documentation](https://docs.aws.amazon.com/elasticloadbalancing/latest/application/x-forwarded-headers.html)). Nginx forwards that value in `X-Forwarded-External-Proto` as well as `X-Forwarded-Proto`. The internal ALB receives HTTP from Nginx, so its standard `X-Forwarded-Proto` describes that internal hop and may be `http`; the applications use the preserved external-protocol header instead. Apache maps it to HTTPS-aware PHP request variables. WordPress also pins `WP_HOME` and `WP_SITEURL` to its configured HTTPS hostname, while Tooling sets its session cookie secure before starting the session.

TLS terminates at the internet-facing ALB. The ALB-to-Nginx and Nginx-to-internal-ALB-to-application connections remain HTTP inside the VPC; preserving the external scheme does not encrypt those internal hops.

After configuring and applying all three environments, verify each application independently over HTTPS. Adjust the hostnames first if the HCP Terraform workspace values differ from the suggested mapping:

```bash
set -e
for url in \
  https://dev-wordpress.chuksapp.online/ \
  https://dev-tooling.chuksapp.online/login.php \
  https://wordpress.chuksapp.online/ \
  https://tooling.chuksapp.online/login.php \
  https://preprod-wordpress.chuksapp.online/ \
  https://preprod-tooling.chuksapp.online/login.php
do
  curl --fail --silent --show-error --location --max-time 30 \
    --output /dev/null --write-out '%{http_code} %{url_effective}\n' "$url"
done
```

Each request should finish with an HTTP 200 response at the matching hostname. This confirms DNS, TLS, Nginx host routing, and the correct internal ALB are aligned for both applications in all three environments.

Verify that clear-text requests are redirected to HTTPS and that the Tooling session cookie is secure:

```bash
for host in \
  dev-wordpress.chuksapp.online \
  dev-tooling.chuksapp.online \
  wordpress.chuksapp.online \
  tooling.chuksapp.online \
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

The former application-bucket resources are no longer declared as normal managed resources. Their `removed` blocks are branch-specific: production retains them with `destroy = false`, while the current preproduction branch uses `destroy = true`, which permits Terraform to delete them. Review the selected branch's plan and `removed` blocks before applying. The retired state-bucket configuration has also been removed from the repository; its AWS bucket is left untouched.

When importing existing AWS resources, put the import blocks in the environment branch and workspace that own those resources. Review the import plan for configuration drift before applying. Do not import the same KMS alias, Secrets Manager secrets, or Route 53 records into multiple environment states unless they are intentionally shared. HCP VCS runs only see files committed and pushed to the connected branch.

Useful state commands:

```bash
terraform state list
terraform state show module.rds.aws_db_instance.chuks_db
terraform output
```

## Outputs

The root module outputs IDs and references for resources such as:

- VPC ID
- Security-group IDs
- RDS database ID
- Bastion details
- Latest AMI ID
- Route 53 hosted-zone ID

Display outputs after deployment:

```bash
terraform output
```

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

Destroy the development environment when it is no longer needed:

```bash
terraform destroy
```

Run this only after confirming the selected HCP Terraform workspace is the development workspace. Never destroy `prod` or `preprod` as part of routine cleanup. Before destroying, review the plan and consider that RDS:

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

Confirm that the workspace exists in the `Chuks_Tech` organization and matches the selector in the checked-out branch's `backends.tf`. Also confirm that Terraform CLI is authenticated with `terraform login`.

If a run reports `No Terraform configuration files found` and mentions a missing `config/preprod` directory, set the HCP Terraform workspace's Terraform working directory to the repository root (blank). The `.tf` files are at the root, not in a `preprod/` directory.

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

### Auto Scaling Groups cannot launch instances

If AWS reports that the requested vCPU count exceeds the regional limit, inspect the account's EC2 On-Demand Standard vCPU quota in the selected region and the vCPU usage of existing environments. Each default `t3.micro` consumes two vCPUs. Request a quota increase through **Service Quotas → Amazon EC2** or reduce the nonproduction ASG capacities; do not terminate production instances just to free quota.

### Existing AWS resources conflict with Terraform

Use an import block with the correct AWS identifier in the environment branch and workspace that owns the resource. Review the import plan and check for configuration drift before applying. Restore a Secrets Manager secret that is scheduled for deletion before managing it. Review planned secret-version changes carefully because writing a new version can rotate application credentials.

## Learning outcomes

This project demonstrates how to:

- Split Terraform infrastructure into reusable modules
- Use variables and environment-specific `.tfvars` files
- Create public and private AWS networks
- Control traffic with security groups
- Use NAT and Internet Gateways correctly
- Deploy applications with launch templates and Auto Scaling
- Place load balancers and targets across availability zones
- Mount shared storage with EFS access points
- Encrypt databases and filesystems with KMS
- Manage DNS and certificates with Route 53 and ACM
- Store Terraform state remotely and lock deployments
- Bootstrap EC2 servers with shell scripts
