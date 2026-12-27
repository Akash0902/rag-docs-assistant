# EC2 K3s deployment • Windows and GitHub Actions

This overlay targets a fresh dedicated Ubuntu 24.04 amd64 host and the supplied project layout. Keep your existing application manifests. This bundle updates all three workflow files. There is one cluster on one host. Local-path data lives on the root disk, so back up Qdrant before replacing or deleting the host. No public gateway or monitoring stack is installed.

## 1. Install on feature

Start with a clean working tree. Copy the ZIP contents into the project root, including the .github directory. Inspect git diff. If your current ci.yml has diverged, keep your other jobs and copy the deploy and verify jobs and the monitoring schema check from the supplied ci.yml. It calls deploy.yml with two digest references and one dedicated SSH secret. Keep AWS_ENABLED and ENABLE_K3S false during setup. Never set ENABLE_EKS to true for this path.

    git switch feature
    git status --short
    git diff --stat
    git add -- .github/workflows/ci.yml .github/workflows/deploy.yml .github/workflows/infrastructure.yml infra/bootstrap/github-aws.yaml infra/main.tf infra/variables.tf infra/modules/ec2/main.tf infra/modules/ec2/variables.tf infra/install-docker.sh scripts/deploy.sh scripts/verify.sh scripts/monitor.sh monitoring/k3s/stack.yaml K3S.md
    git diff --cached --stat
    git commit -m "verify-k3s"
    git push origin feature

Protect feature and restrict changes to workflows before trusting it with AWS access. The AWS role can change project security groups. The deploy SSH key allows administration inside the rag-docs namespace, including access to its secrets.

## 2. Prepare the EC2 host

Choose the same InstanceType in the CloudFormation access stack and EC2_INSTANCE_TYPE in GitHub repository variables. There is no default. The choices are t3.small, c7i-flex.large and m7i-flex.large. Verify availability, remaining credits, AMI eligibility and regional costs. A 2 GiB node has little headroom. Use at least 4 GiB for a short app test if your credits permit. Monitoring needs additional headroom. The infrastructure job checks the instance type flag only. That flag does not establish your account benefits or remaining credits.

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

Open the push run. The publish job provides immutable API and chat digests. Deployment temporarily authorizes port 22 from the GitHub runner's IPv4 /32 on the single project security group. It pins the server host key and uses a short-lived namespace credential. scripts/deploy.sh accepts k3s and uses the existing default PVC path. It runs Qdrant, ingestion, API, chat and scripts/smoke-test.sh. The checkout stays unchanged. The final step revokes the temporary ingress rule by ID. If the runner is interrupted or cleanup fails, inspect the project's EC2 inbound rules and remove the specific leftover rag-ci-RUN_ID-ATTEMPT rule. Keep your own SSH /32. No public Kubernetes port is needed.

To read the new chat access key privately on your laptop, run the following. Do not share the output.

    ssh -i $pem "ubuntu@$ip" "sudo k3s kubectl -n rag-docs get secret rag-keys -o jsonpath='{.data.CHAT_ACCESS_KEY}' | base64 -d; echo"

Keep this SSH tunnel open while using http://127.0.0.1:8501 in your browser.

    ssh -t -i $pem -L 8501:127.0.0.1:8501 "ubuntu@$ip" "sudo k3s kubectl -n rag-docs port-forward service/chat 8501:8501"

For failures, inspect pods and events with sudo k3s kubectl -n rag-docs get pods,pvc and sudo k3s kubectl -n rag-docs get events --sort-by=.lastTimestamp. Check image access, memory, disk and the ingestion job. Set AUTO_DEPLOY_K3S=true only after the first successful deployment if you want normal feature pushes to deploy. Disable it before infrastructure maintenance.

## Test while waiting for AWS

Use the commit in section 1 now. Leave AWS_ENABLED, ENABLE_K3S, ENABLE_EKS and both automatic deployment switches false. RELEASE_BRANCH must be feature. The exact single-line message verify-k3s on a feature push runs checks and GHCR publish, then the temporary K3s integration job. No AWS credentials, Groq key, SSH key, external Grafana account or local Docker are required. Ensure both GHCR packages allow this repository to read them. Normal GitHub Actions usage and GHCR publication still apply. An open PR also runs its normal checks.

The verification job starts a privileged K3s container on a disposable GitHub-hosted runner, with the Kubernetes API bound to runner loopback. Only run on trusted commits. It creates disposable credentials, installs the API and chat images by digest, and checks ingestion, unauthorized requests, refusal, Qdrant access and Streamlit health. It then checks the provisioned dashboard and a successful Prometheus scrape. The node and its volumes are removed at the end. Results are in the push job summary. There is no live dashboard URL from this test. This exercises manifests and containers, and leaves AWS setup, the Ubuntu host, real generation, production network access and load testing for later.

To repeat with a clean index use git commit --allow-empty -m "verify-k3s" and git push origin feature.

## Optional monitoring on the actual EC2 host

After a successful app deployment, review memory with free -h on the host and verify free disk space. Install once from PowerShell using the same $ip and $pem as above. Review scripts/monitor.sh before running it as administrator. The regular deployment user cannot manage the monitoring namespace.

    ssh -i $pem "ubuntu@$ip" "mkdir -p ~/rag-ops/scripts ~/rag-ops/monitoring"
    scp -i $pem scripts/monitor.sh "ubuntu@${ip}:rag-ops/scripts/"
    scp -i $pem -r monitoring/k3s monitoring/grafana "ubuntu@${ip}:rag-ops/monitoring/"
    ssh -i $pem "ubuntu@$ip" "cd rag-ops && sudo bash scripts/monitor.sh"
    ssh -i $pem "ubuntu@$ip" "sudo k3s kubectl -n monitoring get secret rag-grafana-login -o jsonpath='{.data.password}' | base64 -d; echo"
    ssh -t -i $pem -L 3000:127.0.0.1:3000 -L 9090:127.0.0.1:9090 "ubuntu@$ip" "sudo k3s kubectl -n monitoring port-forward deployment/rag-monitor 3000:3000 9090:9090"

Keep the password output private. Visit http://127.0.0.1:3000 and sign in as admin with the generated password. Open DevOps Docs Assistant. Check http://127.0.0.1:9090/targets and /alerts for scrape health and alert state. Send a few queries and wait for scrapes. Usage panels need actual provider activity. The collector uses local storage capped at a 24-hour target and 256 MB retention size. Metrics and dashboard edits reset when the pod is replaced. The dashboard definition is restored from Git. There are no external alerts, remote write, public ports or HTTPS endpoint in this profile.

To stop the monitoring pod without deleting credentials run sudo k3s kubectl -n monitoring scale deployment/rag-monitor --replicas=0. To restart, set replicas to 1. Stopping monitoring does not stop the EC2 instance.
