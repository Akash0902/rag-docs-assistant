# One environment, three workflows

Use this guide for trigger and branch settings. It supersedes earlier instructions about main-only workflows, separate test stacks and manual workflow buttons. There is one GitHub repository, one AWS account, one bootstrap stack and one Terraform state. No new account is needed. Terraform still uses the existing VPC and subnet inputs.

## Install on feature

Start with a clean working tree. Extract this ZIP into the repository root, preserving .github and infra. It updates workflow files and the bootstrap template. Leave other application files in place. Remove the previous tracked workflow wrappers and guide in this same commit. Review any local changes before removing files.

```powershell
git switch feature
git rm --ignore-unmatch -- .github/workflows/sandbox.yml .github/workflows/release.yml infra/bootstrap/sandbox.yaml SANDBOX.md
Get-ChildItem .github\workflows -File
git add -- .github/workflows/ci.yml .github/workflows/infrastructure.yml .github/workflows/deploy.yml infra/bootstrap/github-aws.yaml WORKFLOWS.md
git diff --cached --stat
git commit -m "Run CI and publish images directly from feature"
git push origin feature
```

Only ci.yml, infrastructure.yml and deploy.yml should remain in the workflows folder. If obsolete files were extracted but never tracked, move those copies outside the repository before staging. No changes to the Python setup, .env or local cache are required.

## Run behavior

| Event | Behavior |
|---|---|
| Pull request | Five checks, no publishing or AWS jobs |
| Ordinary push to active branch | Five checks, then GHCR publish. Optional automatic EKS rollout only if explicitly enabled |
| Push to inactive feature or main | Checks only |
| Manual CI dispatch if available | Checks only |
| Active branch head commit infra-plan or infra-apply | Checks, then the requested Terraform operation if AWS_ENABLED=true. No publishing |
| Active branch head commit deploy | Checks and publishing, then rollout if AWS_ENABLED and ENABLE_EKS are true |

The checked-out project must include the original Dockerfile, Compose file, deploy and health scripts, deployment manifests and Terraform modules. The open PR and the branch push can produce two runs. Inspect the push run for publishing. No special commit message is needed for a regular build. Keep GHCR images private as the API includes the documentation corpus. Grant the repository Actions write access to its packages. Existing packages may need to be linked or granted access. Use the API and chat digest references printed in the summary. The image names end in -api and -chat, tagged with branch name and full commit SHA.

## One-time AWS access

Restrict writes to the active branch before enabling AWS. Anyone who can change a trusted workflow can exercise the role's permissions. Commit commands and repository variables are operational controls, not an IAM boundary. Keep API credentials, private keys, cloud secrets and state outside Git. Review estimated charges and set a budget before provisioning.

1. Follow infra/README.md for the public subnet, SSH key pair and GitHub OIDC provider. Use infra/bootstrap/github-aws.yaml with ReleaseBranch=feature and EnableEks=no. Use your exact GitHubRepository subject identifier, including owner and repository IDs for immutable subjects. For legacy subjects use Akash0902/rag-docs-assistant.
2. For a fresh setup create the bootstrap stack once. If already bootstrapped, update the same stack and preserve the provider setting, role configuration and state bucket. Review the change set and stop if it replaces resources. Never point this workflow at a new empty state when infrastructure already exists.
3. Under repository Settings → Secrets and variables → Actions → Variables configure the following.

| Variable | Initial value |
|---|---|
| RELEASE_BRANCH | feature, also the default |
| AWS_ACCOUNT_ID | Your 12 digit AWS account number |
| AWS_REGION | Your stack region, defaults to ap-south-1 |
| AWS_ROLE_ARN | RoleArn output |
| TF_STATE_BUCKET | StateBucket output |
| PUBLIC_SUBNET_ID | Existing public subnet |
| EC2_KEY_NAME | Existing key pair name |
| SSH_CIDR | Your public IPv4 address with /32 |
| ENABLE_EKS | false |
| AUTO_DEPLOY_EKS | false |
| AWS_ENABLED | true only when ready to plan |

## Terraform

Use exact single-line commit messages and push one at a time. Start with no staged edits.

```powershell
git commit --allow-empty -m "infra-plan"
git push origin feature
```

Review the successful plan log, expected resources, estimated cost, target account and region. To permit the next empty apply commit, set TF_REVIEWED_SHA to the full 40-character plan commit SHA and TF_PLAN_HASH to the 64-character Terraform fingerprint shown in the infrastructure job summary. Avoid any changes in between.

```powershell
git commit --allow-empty -m "infra-apply"
git push origin feature
```

This creates billable resources. The job checks that the parent is the reviewed commit, the tree is unchanged, and the apply commit is current. It generates a fresh plan and compares a digest of its configuration, inputs, proposed values and changes. It rejects deletions, replacements and mismatches. It applies the newly saved plan only after these checks. Clear both review variables afterwards. If inputs or drift change the plan, repeat the review. A failed bootstrap check can occur after EC2 creation. Inspect the existing instance before retrying.

Terraform provisions Ubuntu EC2 and installs Docker at boot. Start Compose on that host through SSH using DOCKER_SETUP.md and the published digests. This part is manual. Keep real service credentials on the host. Verify chat through an SSH tunnel.

## Optional EKS

Update the same bootstrap stack with EnableEks=yes and the same ReleaseBranch. Follow infra/README.md for SECOND_SUBNET_ID, EKS_ADMIN_ROLE, EKS_DEPLOY_ROLE and ENABLE_EKS=true. Repeat the plan and review flow. EKS control plane, workers and storage cost extra. Use k8s/README.md for one-time administrator setup, secrets and package pull access. Verify the correct cluster before running cluster-setup.sh. Keep AUTO_DEPLOY_EKS false for the first release.

```powershell
git commit --allow-empty -m "deploy"
git push origin feature
```

This publishes new image digests and calls deploy.yml from ci.yml. Check the ingestion Job, rollouts and smoke tests, then verify an actual cited answer. Configure HTTPS and monitoring separately with the existing guides. Set AUTO_DEPLOY_EKS=true only if every regular release should deploy. See infra/README.md for retirement and retained storage. Disabling a workflow does not stop charges.

## Switch to main later

Keep the current PR open until testing passes. Stop new pushes and wait for active jobs. Turn off AWS_ENABLED and AUTO_DEPLOY_EKS and clear review variables. Merge the reviewed PR. Update the same CloudFormation stack with ReleaseBranch=main, preserving all other parameters and state. Set RELEASE_BRANCH=main in GitHub and re-enable AWS_ENABLED when ready. Test infra-plan from main and review before further changes. Use main in future push commands. No duplicate infrastructure is required.
