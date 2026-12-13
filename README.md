# Multi-Environment AWS Web Platform Built with Terraform

I designed and built a modular AWS platform that deploys a WordPress website and a separate internal tooling application. Terraform root and child modules provision the network, traffic flow, compute, storage, database, and security layers. Separate `default` and `dev` workspaces keep the deployments isolated.

## What I built

- **Network foundation:** a VPC with public and private subnets across two Availability Zones, internet and NAT gateways, route tables, and an Elastic IP.
- **Web traffic path:** Route 53 and ACM connect public hostnames to an internet-facing ALB. Nginx reverse-proxy instances forward requests to private WordPress and tooling ALBs.
- **Application tiers:** launch templates and Auto Scaling Groups run WordPress, tooling, and Nginx on Amazon Linux in the appropriate subnets.
- **Persistent data:** encrypted EFS filesystems and separate access points provide shared application files; private RDS MySQL instances store application data.
- **Security controls:** tier-specific security groups, IMDSv2, Secrets Manager credentials, scoped EC2 roles, KMS encryption, and an optional bastion restricted to administrator CIDRs.
- **Operations:** reusable Terraform modules, environment-specific variables, health checks, bounded bootstrap retries, and an encrypted S3 backend with state locking.

## Deployment progression: from default to development

The project was implemented in stages:

1. **Initial deployment in the Terraform `default` workspace**

   The base configuration was applied first using `terraform.tfvars`. This created the default environment's network, RDS and EFS storage, public and private load balancers, launch templates, and application Auto Scaling Groups.

2. **Moving to the `dev` workspace**

   After completing the initial deployment, work moved to an isolated `dev` workspace:

   ```hcl
   terraform workspace new dev
   terraform workspace select dev
   terraform workspace list
   ```
   ![Terraform workspaces created for environment isolation](images/workspaces.png)

   The development configuration was then applied with both shared and environment-specific values:

   ```hcl
   terraform plan -var-file="terraform.tfvars" -var-file="dev.tfvars"
   terraform apply -var-file="terraform.tfvars" -var-file="dev.tfvars"
   ```

  ![](images/terraform-tf1.png)
  ![](images/terraform-tf2.png)

  ![](images/terraform-tf-apply.png)


  ![](images/select-dev.png)
  ![](images/dev-tfvars-plan.png)
  ![](images/dev-tf-vars-apply.png)

   This created the additional `dev-*` resources shown in the AWS console. The `dev.tfvars` file supplies the development environment name, VPC CIDR override, application bucket name, RDS identifier, KMS alias, and final snapshot identifier.


Terraform configures these public hostnames:

| Application | Default environment | Development environment |
|---|---|---|
| WordPress | `wordpress.chuksapp.online` | `dev-wordpress.chuksapp.online` |
| Tooling | `tooling.chuksapp.online` | `dev-tooling.chuksapp.online` |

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
| S3 | Separate application artifact and Terraform state buckets |

## Repository layout

```text
.
|-- Main.tf                 # Root module composition and S3 bucket
|-- acm.tf                  # ACM certificate and DNS validation
|-- backends.tf             # Terraform and S3 backend configuration
|-- backend-infrastructure/ # Independently managed, protected state bucket
|-- data.tf                 # Amazon Linux AMI and public hosted-zone lookups
|-- dev.tfvars              # Development environment overrides
|-- terraform.tfvars        # Common infrastructure values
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

The Terraform CLI shows the `dev` workspace being selected with `terraform workspace list` and `terraform workspace select dev`. This is the environment used for the development configuration and its `dev-` named AWS resources.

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

Each environment receives a private MySQL database. The RDS module uses encrypted storage and a customer-managed KMS key; application credentials are stored separately in Secrets Manager.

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

The screenshot captures the public entry points and private application load balancers for the default and development deployments.

![HTTP target groups connected to the load balancers](images/target-group.png)

The target groups connect the external ALBs to Nginx and the internal ALBs to the WordPress and tooling instances. Health checks let the load balancers route traffic only to healthy instances.

### Auto Scaling

Every application tier uses a launch template and an Auto Scaling Group:

- Amazon Linux 2023 AMI discovered automatically
- IMDSv2 required
- A target tracking CPU policy set to 60 percent
- ELB health checks when attached to a target group
- 300-second health-check grace period

Capacity is configured per tier with `asg_capacities` in `terraform.tfvars` and can be overridden in an environment file such as `dev.tfvars`. The base example allows up to three WordPress instances and two Tooling and Nginx instances; the development example caps all three tiers at two. Both keep `min_size` and initial `desired_capacity` at one to limit idle cost. Terraform validates that capacities are whole numbers and satisfy `min_size <= desired_capacity <= max_size`.

The configured maximum is only a ceiling; it does not launch or charge for extra instances by itself. Target tracking can scale out when average CPU exceeds 60 percent, up to that ceiling. The development ceiling is deliberately lower to control cost. Raising the minimum or desired capacity increases ongoing EC2 cost; a minimum of one is a cost-conscious baseline, not a high-availability setting.

#### Controlled scaling example

The development WordPress ASG has a maximum of two, so it can be scaled up temporarily without changing infrastructure code. Check the actual ASG name in the console or derive it from the environment and `wordpress_asg_name`, then run:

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

The EC2 screenshot documents the application and bastion instances provisioned across the two environments, including their instance types and Availability Zones.

![The Auto Scaling Groups maintaining desired capacity](images/asg.png)

The Auto Scaling Groups screenshot documents the per-tier groups. They maintain desired capacity, replace unhealthy instances, and scale up to the per-environment limits configured in Terraform.

## Prerequisites

You need the following before deploying:

1. **Terraform 1.14.x**
2. **AWS CLI**, configured with credentials that can create the resources in this project
3. **AWS account permissions** for EC2, VPC, ELB, ASG, RDS, EFS, KMS, ACM, Route 53, IAM, Secrets Manager, and S3
4. An EC2 key pair in the selected AWS region
5. A public Route 53 hosted zone for `chuksapp.online`
6. AWS permissions to create the dedicated Terraform state bucket
7. Network access to the AWS region and GitHub scripts needed during bootstrapping

Confirm your AWS identity and region:

```bash
aws sts get-caller-identity
aws configure get region
```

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

#### Terraform state bucket

The state bucket is owned by the independent `backend-infrastructure/` Terraform configuration, not by the application root module. It is named `chukstech126-terraform-state-eu-north-1`, has versioning, server-side encryption, public access blocking, a TLS-only bucket policy, and `prevent_destroy`. The root application configuration refers to it in `backends.tf`; `Main.tf` separately manages the application artifact bucket named by `bucket_name`.

Bootstrap the bucket before initializing the application root. The bootstrap configuration intentionally uses local state because it is responsible for creating the remote state bucket. Keep that local bootstrap state backed up securely; do not destroy this configuration or its state:

```bash
cd backend-infrastructure
terraform init
terraform plan
terraform apply
cd ..
```

S3 bucket names are globally unique. If the configured name is unavailable, choose an available name and update it consistently in `backend-infrastructure/main.tf` and `backends.tf` before applying either configuration.

#### Migrating the existing backend

The previous backend and the default application bucket both used `chuks-bucket-new`. First apply the independent bootstrap configuration above, then migrate the existing root state to the new bucket:

```bash
terraform init -migrate-state
terraform workspace list
terraform workspace select default
terraform state list
terraform workspace select dev
terraform state list
```

Confirm Terraform copied the existing workspace states and that both workspaces can read their state before planning or applying any application changes. Do not delete the old bucket during migration: it remains the default environment's application bucket, while future state lives in the separate backend bucket. Terraform's migration copies state; it does not destroy application resources.

## Configuration

The configuration is split across `terraform.tfvars` and `dev.tfvars`.

`terraform.tfvars` contains shared values such as the region, CIDR, subnets, ports, key pair, and load-balancer settings.

`dev.tfvars` contains environment-specific values:

- Development environment name
- Development VPC override
- Development application bucket name
- Development RDS identifier
- Development KMS alias
- Development final snapshot identifier

RDS manages its master password in AWS Secrets Manager. Terraform generates separate application passwords and stores them in dedicated WordPress and Tooling Secrets Manager secrets. Keep Terraform state encrypted and restrict access because generated secret values are recorded in state.

Before applying, also ensure the bastion administrator CIDR is yours:

```hcl
enable_bastion      = true
bastion_admin_cidrs = ["MY_PUBLIC_IP/32"]
keypair             = "YOUR_EC2_KEY_PAIR"
```

`enable_bastion` defaults to `false`; the shared `terraform.tfvars` example enables one bastion per environment. Set it to `false` to create no bastion and no bastion SSH ingress. When enabled, set `keypair` to an existing EC2 key pair and narrow `bastion_admin_cidrs` to your current public IP.

## Deployment

Initialize Terraform and download the AWS provider and module dependencies:

```bash
terraform init
```

![Terraform initialization](images/init.png)

Provision the database and application secrets before creating the application Auto Scaling Groups. From the selected environment workspace, first create the networking, security groups, RDS instance, and application secrets:

```bash
terraform apply -var-file="terraform.tfvars" -var-file="dev.tfvars" \
  -target=module.Networking \
  -target=module.Security_group \
  -target=module.rds \
  -target=aws_secretsmanager_secret_version.wordpress_db \
  -target=aws_secretsmanager_secret_version.tooling_db
```

From a host with private RDS network access, provision both restricted MySQL accounts:

```bash
bash scripts/provision-db-users.sh \
  "$(terraform output -raw rds_master_user_secret_arn)" \
  "$(terraform output -raw wordpress_db_secret_arn)" \
  "$(terraform output -raw tooling_db_secret_arn)"
```

Then continue with the normal full plan and apply below. Repeat these steps independently for each environment workspace.

Validate formatting and configuration:

```bash
terraform fmt -recursive
terraform validate
```

![Terraform formatting](images/fmt.png)

![Terraform formatting and validation output](images/validate.png)

Preview the development infrastructure:

```bash
terraform plan -var-file="terraform.tfvars" -var-file="dev.tfvars"
```
![Terraform development infrastructure plan](images/dev-tfvars-plan.png)

Deploy it:

```bash
terraform apply -var-file="terraform.tfvars" -var-file="dev.tfvars"
```

`terraform.tfvars` and `dev.tfvars` set application artifact bucket names. Neither bucket is used for Terraform state; the backend uses the separate bucket configured in `backends.tf`.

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
9. S3 artifact bucket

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

1. Temporarily set the capacities in `dev.tfvars` as shown, then plan and apply. This temporarily adds one EC2 instance to each application tier and increases cost; restore the original capacities after the test.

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

   Restore the original `dev.tfvars` capacities and apply. Since the ASGs ignore Terraform drift in `desired_capacity`, explicitly return them to the baseline size from the AWS CLI host:

   ```bash
   aws autoscaling set-desired-capacity --auto-scaling-group-name dev-chuks-wordpress --desired-capacity 1
   aws autoscaling set-desired-capacity --auto-scaling-group-name dev-chuks-tooling --desired-capacity 1
   ```

This procedure is documented but has not been run against AWS in this session. It requires a deployed development environment, resolvable DNS, and the temporary extra EC2 capacity.

### Provisioning application database accounts

Before deploying the application instances, run the database provisioning script from a host that can reach the private RDS endpoint and has AWS CLI, `jq`, and the MySQL client installed. The operator's AWS identity needs `secretsmanager:GetSecretValue` access to the RDS master secret and both application secrets. The EC2 application roles do not have access to the master secret or to each other's secret.

```bash
terraform output -raw rds_master_user_secret_arn
terraform output -raw wordpress_db_secret_arn
terraform output -raw tooling_db_secret_arn
bash scripts/provision-db-users.sh <rds-master-secret-arn> <wordpress-secret-arn> <tooling-secret-arn>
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

The hostname values are environment configuration, not Nginx literals. `terraform.tfvars` defines the default names:

- `wordpress.chuksapp.online`
- `tooling.chuksapp.online`

`dev.tfvars` overrides them with `dev-wordpress.chuksapp.online` and `dev-tooling.chuksapp.online`. For each environment, Route 53 creates both aliases to that environment's external ALB, and the wildcard ACM certificate covers both names.

The Nginx bootstrap receives those same hostname values. Its WordPress virtual host proxies to the WordPress internal ALB, and its Tooling virtual host proxies to the Tooling internal ALB. The internal ALBs remain private and are addressed by their DNS names from Nginx; they do not get the public application records.

The external ALB terminates TLS and sets `X-Forwarded-Proto` from the client connection ([AWS documentation](https://docs.aws.amazon.com/elasticloadbalancing/latest/application/x-forwarded-headers.html)). Nginx forwards that value in `X-Forwarded-External-Proto` as well as `X-Forwarded-Proto`. The internal ALB receives HTTP from Nginx, so its standard `X-Forwarded-Proto` describes that internal hop and may be `http`; the applications use the preserved external-protocol header instead. Apache maps it to HTTPS-aware PHP request variables. WordPress also pins `WP_HOME` and `WP_SITEURL` to its configured HTTPS hostname, while Tooling sets its session cookie secure before starting the session.

TLS terminates at the internet-facing ALB. The ALB-to-Nginx and Nginx-to-internal-ALB-to-application connections remain HTTP inside the VPC; preserving the external scheme does not encrypt those internal hops.

After applying both environments, verify each application independently over HTTPS:

```bash
set -e
for url in \
  https://wordpress.chuksapp.online/ \
  https://tooling.chuksapp.online/login.php \
  https://dev-wordpress.chuksapp.online/ \
  https://dev-tooling.chuksapp.online/login.php
do
  curl --fail --silent --show-error --location --max-time 30 \
    --output /dev/null --write-out '%{http_code} %{url_effective}\n' "$url"
done
```

Each request should finish with an HTTP 200 response at the matching hostname. This confirms DNS, TLS, Nginx host routing, and the correct internal ALB are aligned for both applications in both environments.

Verify that clear-text requests are redirected to HTTPS and that the Tooling session cookie is secure:

```bash
for host in \
  wordpress.chuksapp.online \
  tooling.chuksapp.online \
  dev-wordpress.chuksapp.online \
  dev-tooling.chuksapp.online
do
  curl --silent --show-error --output /dev/null \
    --write-out "$host %{http_code} %{redirect_url}\n" "http://$host/"
done

curl --silent --show-error --dump-header - --output /dev/null \
  https://tooling.chuksapp.online/login.php | grep -i '^set-cookie:.*secure'
curl --silent --show-error --dump-header - --output /dev/null \
  https://dev-tooling.chuksapp.online/login.php | grep -i '^set-cookie:.*secure'
```

The HTTP checks should report a 301 redirect whose destination uses `https://`. The cookie checks should show the `Secure` attribute. The HTTPS request loop above follows redirects and fails on HTTP errors or redirect loops.

## State management

Terraform state is configured with:

- S3 backend in `eu-north-1`
- Dedicated bucket `chukstech126-terraform-state-eu-north-1`, managed separately from application environments
- State key `terraform.tfstate`
- Native S3 state locking
- AES256 encryption

![S3 buckets for Terraform state and application artifacts](images/s3.png)

Terraform state is a critical infrastructure asset: it maps Terraform resource addresses to real AWS resource identities and records attributes needed to plan safe changes. Losing or corrupting it can leave live infrastructure unmanaged, cause Terraform to propose duplicate resources or destructive replacements, and complicate recovery. State can also contain sensitive values. Protect the bucket with restricted IAM access, versioning, encryption, and locking; never delete or edit state objects manually. Keep the backend infrastructure outside application workspaces and never run its destroy operation as part of environment cleanup.

Useful state commands:

```bash
terraform state list
terraform state show module.rds.aws_db_instance.chuks_db
terraform output
```

## Outputs

The root module outputs IDs and references for resources such as:

- S3 bucket ARN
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

The included screenshots document resources created during deployment, including the WordPress site, VPC security boundaries, load balancers, target groups, launch templates, EC2 instances, Auto Scaling Groups, and S3 buckets. Screenshots are point-in-time evidence; check live AWS health before relying on an endpoint.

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
terraform destroy -var-file="terraform.tfvars" -var-file="dev.tfvars"
```

Before destroying, review the plan and consider that RDS:

- Has `deletion_protection = false`
- Creates a final snapshot when deleted
- Uses `skip_final_snapshot = false`

Destroying an application environment does not destroy the dedicated state bucket: it is managed independently in `backend-infrastructure/` and protected by `prevent_destroy`. Retain the state bucket and its version history for as long as any environment state may be needed. The Route 53 hosted zone is also managed separately.

## Security considerations

- Restrict bastion SSH access to a known public IP or corporate network.
- Keep the RDS master credential and application credentials in Secrets Manager; restrict application roles to their own application secret.
- Protect Terraform state because it contains generated application secret values, and rotate credentials according to organizational policy.
- Use private subnets for application and database instances.
- Keep EFS and RDS security groups limited to application traffic.
- Enable CloudTrail and infrastructure logging.
- Keep bootstrap user data limited to secret references and use IAM roles for EC2 access.
- Use remote CI/CD service credentials instead of local AWS access keys.
- Review S3 bucket policies and public-access settings regularly.

## Troubleshooting

### `bucket` does not exist during init

Apply `backend-infrastructure/` before initializing the root configuration. If bucket creation fails because the name is already in use, choose a globally unique name and update both the bootstrap configuration and `backends.tf` to match.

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
