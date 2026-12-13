# EC2 K3s deployment • Windows and GitHub Actions

This overlay targets a fresh dedicated Ubuntu 24.04 amd64 host and the supplied project layout. Keep the existing infrastructure.yml and application manifests. There is one cluster on one host. Local-path data lives on the root disk, so back up Qdrant before replacing or deleting the host. No public gateway or monitoring stack is installed.

## 1. Install on feature

Start with a clean working tree. Copy the ZIP contents into the project root, including the .github directory. Inspect git diff. If your current ci.yml has diverged, keep your other jobs and copy only the final deploy job from the supplied ci.yml. It calls deploy.yml with two digest references and one dedicated SSH secret. Keep AWS_ENABLED and ENABLE_K3S false during setup. Never set ENABLE_EKS to true for this path.

    git switch feature
    git diff --stat
    git add -- infra/install-docker.sh .github/workflows/deploy.yml .github/workflows/ci.yml
    git commit -m "Install K3s and deploy verified GHCR images to EC2"
    git push origin feature

Protect feature and restrict changes to workflows before trusting it with AWS access. The AWS role can change project security groups. The deploy SSH key allows administration inside the rag-docs namespace, including access to its secrets.

## 2. Prepare the EC2 host

The original infra/modules/ec2/main.tf and infra/bootstrap/github-aws.yaml both specify t3.medium. Before applying, check BOTH files for your selected eligible amd64 instance and ensure they agree. A 2 GiB t3.small has little headroom for K3s plus the app. Prefer a 4 GiB or larger eligible amd64 machine for short tests if your remaining credits permit. Verify Mumbai availability, AMI eligibility and credit usage first. These files are outside this overlay.

Use the existing WORKFLOWS.md AWS bootstrap instructions with ReleaseBranch=feature and EnableEks=no. Use the existing GitHub variables AWS_ACCOUNT_ID, AWS_ROLE_ARN, AWS_REGION, TF_STATE_BUCKET, PUBLIC_SUBNET_ID, EC2_KEY_NAME, SSH_CIDR and RELEASE_BRANCH. Set ENABLE_EKS=false, AUTO_DEPLOY_EKS=false and AUTO_DEPLOY_K3S=false. Only enable AWS_ENABLED when ready to plan. Run infra-plan and review it before infra-apply as described there. The Terraform user-data script runs automatically on first boot. Changing user_data on an existing host can trigger replacement. Do not force a replacement to install K3s.

Check the infrastructure job summary for instance ID and public IP. Verify the host key fingerprint through EC2 system log or another trusted channel before accepting it in SSH. Use your existing EC2 administrator key only from your laptop. Replace the example address and key path below.

    $ip = "YOUR_EC2_PUBLIC_IP"
    $pem = "$HOME\.ssh\your-ec2-key.pem"
    ssh -i $pem "ubuntu@$ip" "sudo k3s kubectl get nodes; sudo k3s kubectl get storageclass"

Expect a Ready node and local-path storage. For a startup failure inspect /var/log/cloud-init-output.log and sudo journalctl -u k3s. The existing Docker success marker now requires K3s readiness too. K3s uses the upstream stable channel and bundled containerd. Docker remains available for Compose. Do not run a second copy of this stack in Compose.

## 3. Authorize the dedicated deployment user once

In PowerShell generate a NEW key. At the passphrase prompts press Enter twice for this automation key. Do not overwrite an existing key. Keep both files outside the repository.

    New-Item -ItemType Directory -Force "$HOME\.ssh" | Out-Null
    ssh-keygen -t ed25519 -f "$HOME\.ssh\rag-deploy" -C rag-deploy
    Get-Content "$HOME\.ssh\rag-deploy.pub"
    ssh -t -i $pem "ubuntu@$ip" "sudo /usr/local/sbin/rag-setup"

Paste the single public key line starting with ssh-ed25519. Enter your Groq key at the hidden prompt. For two public images leave the registry username empty. If either GHCR package is private, use a GitHub username and a classic token with read:packages and package read access. The helper generates random internal credentials on the host, preserves existing app keys, and prints the public host key. Running it again replaces the authorized deployment key. Never paste private keys, Groq credentials or tokens into chat.

Open the repository's Settings → Secrets and variables → Actions. Create one repository secret K3S_SSH_KEY with the full private key including header and footer. To copy it locally use the following command, then clear the clipboard after saving.

    Get-Content -Raw "$HOME\.ssh\rag-deploy" | Set-Clipboard

Set these repository variables.

| Name | Value |
|---|---|
| EC2_INSTANCE_ID | The Terraform instance ID starting with i- |
| EC2_HOST_KEY | Both fields printed by rag-setup, starting with ssh-ed25519, without a comment |
| ENABLE_K3S | true |
| ENABLE_EKS | false |
| AUTO_DEPLOY_K3S | false |
| AWS_ENABLED | true |
| RELEASE_BRANCH | feature |

## 4. Deploy and verify

With no staged changes on feature, run the following.

    git commit --allow-empty -m "deploy"
    git push origin feature

Open the push run. The publish job provides immutable API and chat digests. Deployment temporarily authorizes port 22 from the GitHub runner's IPv4 /32 on the single project security group. It pins the server host key and uses a short-lived namespace credential. A temporary copy of scripts/deploy.sh accepts k3s and uses the existing default PVC path. It runs Qdrant, ingestion, API, chat and scripts/smoke-test.sh. The checkout stays unchanged. The final step revokes the temporary ingress rule by ID. If the runner is interrupted or cleanup fails, inspect the project's EC2 inbound rules and remove the specific leftover rag-ci-RUN_ID-ATTEMPT rule. Keep your own SSH /32. No public Kubernetes port is needed.

To read the new chat access key privately on your laptop, run the following. Do not share the output.

    ssh -i $pem "ubuntu@$ip" "sudo k3s kubectl -n rag-docs get secret rag-keys -o jsonpath='{.data.CHAT_ACCESS_KEY}' | base64 -d; echo"

Keep this SSH tunnel open while using http://127.0.0.1:8501 in your browser.

    ssh -t -i $pem -L 8501:127.0.0.1:8501 "ubuntu@$ip" "sudo k3s kubectl -n rag-docs port-forward service/chat 8501:8501"

For failures, inspect pods and events with sudo k3s kubectl -n rag-docs get pods,pvc and sudo k3s kubectl -n rag-docs get events --sort-by=.lastTimestamp. Check image access, memory, disk and the ingestion job. Set AUTO_DEPLOY_K3S=true only after the first successful deployment if you want normal feature pushes to deploy. Disable it before infrastructure maintenance.
