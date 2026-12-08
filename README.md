# AWS Cowrie Honeypot

An internet-facing SSH honeypot built with Terraform, Ubuntu 24.04, Docker, and Cowrie. It is intended for authorized cybersecurity research, defensive monitoring, and SOC analyst training. Cowrie emulates an SSH environment and records attacker interactions inside a container.

> Research system: deploy only in an AWS account and network you control. Do not enter real passwords or personal/customer information. Review the AWS cost implications and Terraform plan before creating resources.

## Project status

The repository currently provisions the network, security group, SSM IAM role/profile, and EC2 instance that runs Cowrie in Docker. Terraform formatting, validation, and a read-only plan have been run for this configuration.

CloudWatch log shipping, CloudWatch alarms, SNS notifications, AWS Budgets, and SOC investigation examples are not implemented yet. Until central logging is added, logs remain on the instance in Docker-managed volumes and are accessible through SSM.

## Architecture

```mermaid
flowchart LR
    Internet[SSH scanners] -->|TCP 22| Cowrie[Cowrie container]
    subgraph AWS[ AWS account · us-east-1 ]
        IGW[Internet Gateway] --> Subnet[Public subnet]
        Subnet --> EC2[Ubuntu 24.04 EC2 · t3.micro]
        EC2 --> Docker[Docker]
        Docker --> Cowrie
        Cowrie --> Logs[Persistent Docker volumes]
        Admin[Administrator] -->|AWS Systems Manager| EC2
    end
    EC2 -->|HTTP/HTTPS egress| Internet
```

The networking module creates a VPC, public subnet, Internet Gateway, and route table. The security module permits public TCP port 22 for Cowrie, creates the EC2 role and SSM instance profile, and restricts outbound protocols to TCP 80 and 443. The compute module launches Ubuntu with IMDSv2 required and encrypted EBS storage. The bootstrap script disables host SSH, then publishes Cowrie's container port 2222 on the instance's TCP port 22.

Outbound destinations for HTTP and HTTPS are currently unrestricted. These rules allow bootstrap downloads, SSM connectivity, and image retrieval, but do not restrict the destination IPs; stricter egress controls remain future work.

## Technology and configuration

| Component | Current configuration |
| --- | --- |
| AWS Region | `us-east-1` |
| VPC | `10.0.0.0/16` |
| Public subnet | `10.0.1.0/24` in the first available AZ |
| Operating system | Ubuntu 24.04 LTS AMI from Canonical |
| Instance | `t3.micro`, CPU credit mode `standard` |
| Public listener | TCP `22`, routed to Cowrie in Docker |
| Administration | AWS Systems Manager Session Manager; no SSH ingress rule |
| Storage | Encrypted 20 GiB `gp3` root volume; persistent Docker volumes |
| Container | `cowrie/cowrie:latest` with restart policy `unless-stopped` |

## Repository layout

```text
.
├── main.tf
├── providers.tf
├── variables.tf
├── outputs.tf
├── terraform.tfvars          # ignored by Git
├── modules/
│   ├── networking/
│   ├── security/
│   └── compute/
└── scripts/
    └── user_data.sh
```

The planned `monitoring` module is not present yet. Module inputs and outputs are defined in each module's `variables.tf` and `outputs.tf` files.

## Prerequisites

- An AWS account and credentials configured through an AWS-supported credential source (AWS CLI profile, environment, or IAM role).
- Terraform `>= 1.5.0` and the AWS provider `~> 6.0`.
- AWS CLI v2 for checking credentials and opening an SSM session.
- IAM permissions to create VPC networking, EC2, security groups, IAM roles/profiles, and to query AMIs and Availability Zones.

Do not put AWS access keys in Terraform files, `terraform.tfvars`, or this repository. The current configuration uses Terraform's default local state. State files are ignored by Git but must still be protected and backed up; use an encrypted, access-controlled remote backend before team or long-term use.

Check the active AWS identity and region before planning:

```bash
aws sts get-caller-identity
aws configure get region
```

Set `us-east-1` as the region if needed:

```bash
aws configure set region us-east-1
```

## Deploy

Clone the repository and enter its directory:

```bash
git clone https://github.com/Copubah/aws-cowrie-honeypot.git
cd aws-cowrie-honeypot
```

Initialize providers and modules, format, and validate:

```bash
terraform init
terraform fmt -recursive
terraform validate
```

Review the complete plan before creating resources:

```bash
terraform plan
```

Check the account, region, resource changes, and expected costs. Create infrastructure only after you approve the plan:

```bash
terraform apply
```

Terraform uses `terraform.tfvars` when present. It is Git-ignored; keep it for local non-secret overrides only. The defaults are `us-east-1`, project name `cowrie-honeypot`, and `t3.micro`.

## Verify the honeypot

Get the public IP and instance ID:

```bash
terraform output -raw honeypot_public_ip
terraform output -raw instance_id
```

From a separate machine, connect to the public listener. Use a made-up username and password, never a real credential:

```bash
ssh -o PreferredAuthentications=password \
  -o PubkeyAuthentication=no \
  root@$(terraform output -raw honeypot_public_ip)
```

Cowrie presents a simulated shell. Try harmless commands such as `whoami`, `uname -a`, `ls`, or `cat /etc/passwd`; Cowrie should record the interaction in its own data and logs. These commands are interpreted by Cowrie and should not run on the Ubuntu host.

## Administration and logs

Open an administrative shell through Systems Manager Session Manager:

```bash
aws ssm start-session \
  --target "$(terraform output -raw instance_id)" \
  --region us-east-1
```

On the instance, check the container and view its stdout/stderr logs:

```bash
sudo docker ps
sudo docker logs --follow cowrie
```

Cowrie's persistent log and session data are stored in Docker volumes named `cowrie-logs` and `cowrie-data`. They persist across container restarts on the instance's encrypted root disk. They are not currently shipped to CloudWatch. To inspect the mounted log directory from the container:

```bash
sudo docker exec cowrie ls -la /cowrie/cowrie-git/var/log/cowrie
```

When reviewing captured activity, consider source IPs, attempted usernames, password-guessing patterns, commands, session duration, and repeated payloads. Treat collected data as sensitive research data and retain it only as long as needed.

## Security notes

- The only inbound security group rule is public TCP 22 for the Cowrie listener. The bootstrap script disables the Ubuntu SSH service; use SSM for administration.
- The instance role is attached to AWS's `AmazonSSMManagedInstanceCore` managed policy. No CloudWatch permissions are attached yet.
- IMDSv2 is required, EBS is encrypted, and the Cowrie container uses a restart policy and persistent volumes.
- Outbound traffic is limited to TCP 80 and 443 but is allowed to all IPv4 destinations. A compromised host could still make outbound web requests. Destination-restricted egress and stronger containment should be addressed before using this design for higher-risk research.
- Do not connect the honeypot to production networks, mount the Docker socket into Cowrie, add real credentials, or run attacker-provided commands on the host.
- Terraform state may contain infrastructure details. Keep local state out of Git, restrict access, and configure encrypted remote state and backups for shared use.
- This repository does not yet configure AWS Budgets, CloudWatch monitoring, or SNS alerts. Set an account budget independently and monitor AWS Billing while running the lab.

## Costs

Resources may incur charges while deployed, including:

- EC2 instance runtime and possible T3 CPU-credit usage.
- The encrypted 20 GiB EBS root volume.
- The public IPv4 address, Internet data transfer, and any Docker image/package downloads.
- CloudWatch log ingestion/storage and SNS notifications once those integrations are added.

Costs vary by usage and current AWS pricing. The plan does not provide a complete cost estimate. Destroy the lab when it is not in use and check AWS Billing for remaining charges.

## Cleanup

Use the same checkout and Terraform state used to deploy the environment:

```bash
terraform plan -destroy
terraform destroy
```

Review and confirm the destroy operation. Do not delete the state file before destroying the resources; if state is lost, Terraform can no longer track them normally. Afterward, check the AWS console for orphaned resources and the Billing page for charges.

## Next implementation steps

1. Add a `monitoring` module for CloudWatch Agent/log groups, alarms for suspicious activity, and SNS notifications.
2. Add AWS Budget configuration or documented account-level budget setup.
3. Tighten egress destinations and define retention/access controls for collected logs.
4. Add SOC investigation examples and validation for bootstrap success and log delivery.

## Disclaimer

This project is for authorized cybersecurity research, defensive monitoring, and education. You are responsible for complying with applicable laws, AWS policies, and data-protection requirements.
