# GitHub Actions: CI/CD security and delivery

## Pull-request validation versus trusted publication
A pull request workflow should lint, test and build without publishing packages or deploying to an environment. Only the trusted main branch or a protected release environment should publish verified images to GHCR and deploy. Never grant untrusted pull-request code publishing credentials or privileged deployment permissions. Avoid checking out untrusted code in a privileged pull_request_target workflow.

For this project the delivery sequence is Ruff lint, pytest tests, dependency security checks, Docker builds, image vulnerability checks, GHCR publication and verified Kubernetes rollout. A failed gate stops publication and deployment.

## AWS authentication using OIDC
GitHub Actions OpenID Connect lets a workflow exchange a short-lived identity token for temporary AWS role credentials. Configure an IAM trust policy restricted to the intended repository and branch or protected environment. Grant id-token: write only to the authorized deployment job. Configure EKS access and scoped Kubernetes RBAC separately from the AWS role trust relationship. Do not store long-lived AWS access keys or kubeconfig in source control.

## Container image publication
Use the GitHub Container Registry (GHCR) with minimal packages permissions. Use a commit SHA tag and verified digest to identify the exact artifact promoted to Kubernetes. Avoid relying on a mutable latest tag for reproducibility. For private images, give the cluster appropriately scoped pull credentials.

## Dependencies and workflow safety
Commit a dependency lock and use locked installation in CI. Pin third-party Actions to reviewed commit SHAs. Scan dependencies and container images, review relevant vulnerabilities, and avoid dumping secrets in logs. Restrict workflow permissions to those each job actually needs.

References:
- https://docs.github.com/en/actions/how-tos/secure-your-work/security-harden-deployments/oidc-in-aws
- https://docs.github.com/en/actions/security-for-github-actions/security-guides/security-hardening-for-github-actions
- https://docs.github.com/en/packages/working-with-a-github-packages-registry/working-with-the-container-registry
