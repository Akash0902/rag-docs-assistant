# Nova full stack and Argo CD

This archive contains the complete source from Akash0902/rag-docs-assistant, feature commit 980300cabda89fcfd724761cbc0f950911fea5a6, with the blue–green integration already merged. No earlier ZIP or install.py is needed. Keep your own .env, credentials and Git history private. Dependencies, deployed state, secrets and container images are excluded.

## Run the integrated preview

In GitHub Actions repository variables set ENABLE_BLUE_GREEN=true, RELEASE_BRANCH=feature and AWS_ENABLED=false. Leave EKS and AWS auto-deploy switches disabled. In Actions repository secrets add ARGO_OPERATOR_PASSWORD, using a unique 24–64 character random string containing letters, digits, underscores or hyphens. Keep your existing NGROK_AUTHTOKEN, PREVIEW_WEB_PASSWORD, PREVIEW_CHAT_KEY and PREVIEW_GROQ_KEY. The existing OpenAI option is unnecessary for this lab. The router is configured for same-late-chill.ngrok-free.dev.

Extract this archive to a new folder. To update your existing Windows clone safely, use these PowerShell commands. They copy just the integrated changes. Stop on any error. If the checkout has changed since the snapshot, compare the files manually before merging.

~~~powershell
Expand-Archive -LiteralPath "$HOME\Downloads\nova-full-stack.zip" -DestinationPath D:\nova-review
Set-Location D:\rag-docs-assistant
git switch feature
git pull --ff-only origin feature
if ((git rev-parse HEAD) -ne '980300cabda89fcfd724761cbc0f950911fea5a6' -or (git status --porcelain) -or (Test-Path platform)) { throw 'Checkout differs. Compare before copying.' }
$src = 'D:\nova-review\nova-full-stack'
Copy-Item "$src\platform" . -Recurse -ErrorAction Stop
foreach ($path in @('.github/workflows/ci.yml','scripts/verify.sh','scripts/ngrok.sh','scripts/links.sh','README.md','START-HERE.md')) {
  Copy-Item (Join-Path $src $path) $path -ErrorAction Stop
}
git add .github/workflows/ci.yml scripts/verify.sh scripts/ngrok.sh scripts/links.sh platform README.md START-HERE.md
git diff --cached --check
git diff --cached --stat
~~~

Review the changes before running these commands. They publish container images and start a temporary public preview behind authentication.

~~~powershell
git commit -m "verify-k3s"
git push origin feature
~~~

Use the push run summary. The existing workflow has a temporary, narrowly scoped Pillow audit exception for this preview. Review and resolve the advisory before any production use. For local development see NOVA.md, starting at the persistent Compose section. Ignore earlier ZIP installation instructions.

## Demo

Open the run summary as soon as the links appear. The live window lasts up to 15 minutes. At the gateway enter preview and your PREVIEW_WEB_PASSWORD value. At Argo CD, enter operator and your separate ARGO_OPERATOR_PASSWORD. Use trusted test data only. These services share an origin and belong in a short-lived private demo.

| Path | Expected before promotion |
| --- | --- |
| / | Blue Nova banner |
| /preview/ | Green Nova banner |
| /release.txt | blue |
| /preview/release.txt | green |
| /argocd/ | Open Applications, then nova-web |
| /grafana/d/rag-docs/nova-ai | Existing API metrics |
| /prometheus/targets | Existing scrape targets |

1. Sign in to Nova, open the preview and check the green label. Both releases share the chat backend, sessions and API. Preview interactions affect the same database.
2. In Argo CD look for a synced application with a suspended Rollout. Click the three dots on the nova-web Rollout resource, not the Application. Choose promote-full to switch the active Service to Green, or abort before promotion to leave Blue live. Only promote after checking Green. The operator cannot change manifests, edit repositories or administer the cluster.
3. Refresh /release.txt and the home page. Allow a few seconds for routing to settle. The hold step records observed color changes about every 30 seconds. A tab already open on Blue needs a refresh.
4. Abort is not a post-promotion rollback. To return to Blue after promotion in this temporary demo, stop the run and start a fresh verify-k3s preview. For normal Nova previews set ENABLE_BLUE_GREEN to false before starting a new run.

## What is deployed

The workflow builds two local Linux frontend images from the same React source with different visible release markers. It imports both into the temporary single-node K3s runtime. The two builds share the same bundled assets. The /preview/ path switches the HTML entry point. The root assets are served by the active frontend. Do not substitute different bundles without isolating their asset URLs. The backend, login, database and existing monitoring stay shared. This is a frontend rollout lab, not a full environment failover.

The workflow installs checksum-verified Argo CD and Argo Rollouts manifests, supplies short-lived read-only Git credentials, then creates an AppProject and Application pointing to the checked-out commit. The Helm color override starts Blue and then stages Green. Promotion changes the active Service selector. There is no automatic promotion or traffic splitting. The workflow controls the Helm parameter for this run. No automated write-back to Git occurs.

The lab needs additional runner memory and disk. If setup fails, inspect the K3s live checks stage and pod diagnostics. A missing operator secret, application sync failure or failed protected route check blocks publication. Never share unredacted logs, passwords or kubeconfig. Stopping the job destroys the lab, including Argo CD. For persistent use, migrate the configuration to a dedicated cluster with separate authenticated origins and durable storage.
