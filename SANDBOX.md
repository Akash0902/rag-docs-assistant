# Test from feature before merging

This overlay replaces .github/workflows/ci.yml, adds .github/workflows/sandbox.yml and adds a separate bootstrap template. Keep the existing deploy.yml and infrastructure.yml. Review the diff before committing. Only trusted maintainers should push to feature. Anyone who can change a workflow there can use any AWS role trusting that branch. Commit messages select operations but do not provide authorization.

## Publish first

Keep the PR open. On feature, stage the four overlay files and commit with the exact one-line message `sandbox-publish`. Push to origin feature. The PR still runs the original validation jobs, with publishing skipped. The separate Feature sandbox push run calls CI again for the actual branch head and publishes only after all five checks pass. This duplicates checks on release pushes. No AWS role is needed. Ensure GitHub Actions can write packages. Keep GHCR packages private as the API includes docs/. Verify both image digests in the release summary.

- ghcr.io/akash0902/rag-docs-assistant-api-feature
- ghcr.io/akash0902/rag-docs-assistant-chat-feature

Each image is tagged with its commit SHA. The regular main release uses separate package names. No production deployment or merge is performed by these commands.

## Optional AWS test

Use a disposable, separate AWS account or a dedicated test-only account without production resources. This kit reuses the Terraform resource names, EKS cluster name and backend key. Never point it at the production account or state bucket. No second account available? Stop after publishing and continue testing locally until a suitable environment is available.

1. Set a budget and review charges for compute, storage, IPs and optional EKS and load balancers. Follow infra/README.md for subnet, SSH and identity provider setup in the sandbox account. Create a separate stack rag-docs-sandbox-access from infra/bootstrap/sandbox.yaml. Use the exact repository identifier for the feature OIDC subject, including immutable IDs if applicable. Preserve the existing provider when one exists. Leave EnableEks at no. The template trusts feature only.
2. In GitHub repository Actions variables set SANDBOX_ACCOUNT_ID to the 12 digit test account ID, SANDBOX_AWS_ROLE_ARN to RoleArn, SANDBOX_TF_STATE_BUCKET to StateBucket, SANDBOX_AWS_REGION to the stack region, SANDBOX_PUBLIC_SUBNET_ID, SANDBOX_EC2_KEY_NAME and SANDBOX_SSH_CIDR (your public IPv4 /32). Set SANDBOX_AWS_ENABLED=true only after review. Never put private keys or cloud credentials into these variables.
3. Start with a clean working tree on feature. For each operation below, make a separate empty commit and push it. Wait for the run to complete before the next step.

```powershell
git commit --allow-empty -m "sandbox-plan"
git push origin feature
```

4. Read the plan, verify all PR checks, account and charges. To authorize provisioning set SANDBOX_REVIEWED_SHA to the full 40-character SHA from the successful plan run. Make no other changes. The next push must be exactly one empty commit on top of the reviewed SHA. The workflow checks the tree, regenerates the plan and blocks deletions and replacements. It does not reuse the prior plan file. Infrastructure drift or changed variables can change the new plan. Repeat plan and review if anything changes.

```powershell
git commit --allow-empty -m "sandbox-apply"
git push origin feature
```

5. Clear SANDBOX_REVIEWED_SHA afterwards. Verify first boot and use DOCKER_SETUP.md on EC2 with the feature checkout and the two feature digest references. Compose startup over SSH is manual. Test health, chat, citations and refusals via the SSH tunnel. Do not put secrets in Git.
6. For optional EKS, update only the sandbox stack with EnableEks=yes. Follow the EKS section in infra/README.md with SANDBOX_ENABLE_EKS=true, SANDBOX_SECOND_SUBNET_ID, SANDBOX_EKS_ADMIN_ROLE and SANDBOX_EKS_DEPLOY_ROLE (DeploymentArn). Repeat plan, review and apply. Use the sandbox administrator and confirm the AWS account and cluster context before following k8s/README.md for cluster setup and a private GHCR pull secret. Protect the test environment with separate credentials.

```powershell
git commit --allow-empty -m "sandbox-deploy"
git push origin feature
```

This publishes fresh feature digests and deploys those to the sandbox EKS cluster. Verify smoke tests and a real cited answer. Use the optional HTTPS and monitoring guides with a test subdomain and separate dashboard destination. Check rollback with known good revisions. A successful smoke test does not verify the external Groq account.

## Finish

Record evidence, disable SANDBOX_AWS_ENABLED, remove the test branch trust when retired, and follow infra/README.md retirement in the test account only. Remove load balancers before controllers. Review retained disks, bucket versions, images and snapshots. Stopping EC2 does not stop EKS billing. Preserve shared OIDC providers. Keep production AWS variables and credentials separate. Merge via the existing PR only after review. Main builds its own images and can run its existing AWS workflows if configured.
