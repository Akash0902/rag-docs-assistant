# GitHub Actions for the Docker host

Use a private repository and protect main. Anyone able to change the workflow on main can use its AWS permissions.

## One-time AWS setup

Leave EnableEks set to no for the initial EC2 run. Use the AWS console in Mumbai (ap-south-1). You can select a different region if you use it consistently.

1. Choose a public subnet with an active route for 0.0.0.0/0 to an internet gateway. A public subnet in the default VPC is suitable. Record its subnet ID.
2. Under EC2 → Key pairs, create or select a key pair you control. Keep the private key on your laptop. Record the key pair name.
3. In IAM → Identity providers, check whether token.actions.githubusercontent.com already exists. An existing provider needs the sts.amazonaws.com audience.
4. Open CloudFormation → Create stack → With new resources → Upload a template file. Choose infra/bootstrap/github-aws.yaml. Use stack name rag-docs-access. Set CreateProvider to no if the provider exists. GitHubRepository must match the subject format for your main branch. For legacy repositories enter OWNER/REPO. For immutable subjects enter OWNER@OWNER_ID/REPO@REPO_ID. Use exact spelling. Check GitHub's OIDC documentation at https://docs.github.com/en/actions/how-tos/secure-your-work/security-harden-deployments/oidc-in-aws. For a public repo, find numeric IDs with PowerShell:

```powershell
$repo = Invoke-RestMethod https://api.github.com/repos/OWNER/REPO
"$($repo.owner.login)@$($repo.owner.id)/$($repo.name)@$($repo.id)"
```

5. Review the IAM permissions and acknowledge named IAM resource creation. Create the stack. Open Outputs once it reaches CREATE_COMPLETE. This creates the trust relationship and shared state storage needed before GitHub can run Terraform. It creates zero EC2 instances.

## GitHub setup

Under Settings → Secrets and variables → Actions → Variables add these repository variables before pushing the workflow. The workflow uses the main branch.

| Variable | Value |
|---|---|
| AWS_ROLE_ARN | RoleArn stack output |
| TF_STATE_BUCKET | StateBucket stack output |
| AWS_REGION | Region output, defaults to ap-south-1 |
| EC2_KEY_NAME | Existing EC2 key pair name |
| PUBLIC_SUBNET_ID | Public subnet ID in that region |
| SSH_CIDR | Your laptop connection's public IPv4 address followed by /32 |

GitHub obtains temporary AWS credentials with OIDC. Keep private keys, AWS credentials, application keys, Terraform state, and .env outside Git. The plan log includes network identifiers and your SSH CIDR.

From the repository root, on your working branch:

```powershell
git add -- .github/workflows/infrastructure.yml infra
git diff --cached --stat
git commit -m "Provision Docker host through GitHub Actions and Terraform"
git push -u origin HEAD
```

Merge into main if working on another branch. A push touching these files on main runs formatting, validation and a plan. The first plan should add one EC2 instance and one security group. Check the region and costs before applying. In Actions → AWS infrastructure → Run workflow, select main and apply. The job creates a fresh plan and applies that exact plan. It blocks deletions and replacements. A second plan should show no changes. A new public IP at home requires updating SSH_CIDR and running apply again.

## Verify

The job summary includes the instance ID and public IP. The first boot installs Docker Engine, CLI, Buildx and Compose using Docker's Ubuntu repository. The workflow checks the EC2 console for the first-boot result. This historical check describes installation. For a live check use PowerShell:

```powershell
ssh -i "$env:USERPROFILE\.ssh\YOUR_KEY.pem" ubuntu@PUBLIC_IP
```

On EC2 run:

```bash
sudo cloud-init status --wait
sudo docker info
sudo docker compose version
sudo docker buildx version
```

If boot fails or the console marker is unavailable, inspect sudo tail -n 100 /var/log/cloud-init-output.log. After correcting a network or package issue, retry with sudo bash /var/lib/cloud/instance/scripts/part-001 on this dedicated host. Check the commands above before considering it ready. The installation script runs as root. Use sudo for Docker.

Only SSH from the configured IPv4 address is admitted. Later, forward ports 8000 and 8501 in VS Code Remote SSH when the application is deployed. Existing laptop files and the local vector index stay on your laptop.

## Lifecycle

The host uses Ubuntu 24.04 AMD64, t3.medium, a public IPv4 address and an encrypted 30 GiB gp3 root disk. Compute, storage, public IPv4 and state storage can incur charges. Stop the instance in EC2 when idle. After starting again, check the current public IP. Stopping retains disk charges. Host replacement or termination deletes the root disk including Docker volumes. Back up data before retirement. The GitHub role has no instance termination permission. For permanent cleanup an AWS administrator can terminate the host and remove the dedicated security group after retiring the workflow. Retain the state bucket until the environment is retired. CloudFormation retains the bucket and shared OIDC provider on stack removal.

## Optional EKS

This adds a cluster and two t3.large workers alongside the Docker host. The control plane, nodes, EBS, public addresses, data transfer and optional load balancer can all cost money. Check your region, quotas, budget and account access first.

1. Update the same bootstrap stack with EnableEks set to yes, preserving its other parameters. Review the additional roles and access permissions. The Terraform role can grant cluster access. Restrict changes to main.
2. Select two public subnets with automatic IPv4 assignment and internet gateway routes in distinct availability zones of the same VPC. Enable VPC DNS support and hostnames. Use the existing PUBLIC_SUBNET_ID and add SECOND_SUBNET_ID.
3. Set GitHub variables EKS_DEPLOY_ROLE to DeploymentArn from the stack, EKS_ADMIN_ROLE to an existing separate IAM role ARN that your administrator can assume, and ENABLE_EKS to true. The administrator needs eks:DescribeCluster. Leave AUTO_DEPLOY_EKS unset.
4. Dispatch plan. Inspect the cluster version, nodes, Pod Identity, storage driver and access entries. Dispatch apply if correct and proceed to [cluster setup](../k8s/README.md). If the existing host has rebooted and its first-boot marker is unavailable, check Terraform results and live Docker status before retrying.

## Retirement

Disable the release workflows. Back up any needed data and record EBS volume IDs. Remove gateway and load balancer resources while controllers still run. Verify AWS load balancer deletion. Retire application and monitoring resources. The storage class retains volumes. Have an administrator review retained disks and snapshots separately.

Use the same backend and matching input values with administrator credentials to retire the Terraform stack. From infra/ create a private terraform.tfvars using terraform.tfvars.example and mirror the repository variables including enable_eks, second_subnet_id, admin_role and deploy_role when applicable.

```bash
terraform init -backend-config="bucket=$TF_STATE_BUCKET" -backend-config="region=$AWS_REGION"
terraform plan -destroy -out=retire.tfplan
```

Only after reviewing the destructive plan and backups, the administrator can run terraform apply retire.tfplan. Keep bootstrap IAM roles until teardown finishes. Then retire the CloudFormation stack and review retained state bucket versions, shared identity provider and residual costs. Do not delete a provider in use by other repositories.
