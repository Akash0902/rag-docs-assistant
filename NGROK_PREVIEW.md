# RAG assistant preview on feature

This overlay requires the existing RAG repository, including scripts/deploy.sh, the dashboard, the application, tests and reusable AWS workflows. It replaces .github/workflows/ci.yml and the preview scripts. Review git diff before committing, particularly if you edited the workflow on GitHub. The supplied CI file retains the previous time-limited Pillow audit exception for verify-k3s. It expires on 11 January 2027 UTC. Do not treat that exception as remediation.

## Setup

Use the feature branch with repository variable RELEASE_BRANCH set to feature. For this preview leave AWS_ENABLED, AUTO_DEPLOY_EKS and AUTO_DEPLOY_K3S false. A push with the exact commit message `verify-k3s` runs the preview. An open pull request can still trigger a separate validation run.

Use GitHub Actions repository secrets. Never commit the values.

| Secret | Purpose |
| --- | --- |
| NGROK_AUTHTOKEN | Agent token from the account owning same-late-chill.ngrok-free.dev |
| PREVIEW_WEB_PASSWORD | Existing 64-character lowercase hexadecimal preview password |
| PREVIEW_CHAT_KEY | Separate chat access key, 32–128 letters, numbers, underscores or hyphens |
| PREVIEW_GROQ_KEY | Groq key for the temporary chatbot |

No PREVIEW_EMAIL or Cloudflare configuration is used. Do not run install.py or enable_ngrok.py. Leave the shared AWS stack and scripts/monitor.sh in place. Only scripts/monitor-preview.sh applies monitoring/preview/stack.yaml to the temporary cluster. This preview manifest enables a Grafana viewer behind the gateway. Never apply it to a shared or public cluster.

## Open the preview

Open the push run summary when Preview links finishes. Follow the RAG Assistant link. If ngrok displays a browser warning, verify the domain and choose Visit Site. Sign in as preview using PREVIEW_WEB_PASSWORD and enter PREVIEW_CHAT_KEY in the app. Ask a documentation question, then check Prometheus targets for rag-api UP and open Grafana. Allow at least two scrapes for rates. Empty panels can reflect no traffic. The three links share one domain and a 15-minute window. The agent stops during cleanup. The same address can serve a different run later.

The ngrok agent exposes the gateway on loopback port 28501. The gateway checks HTTP and WebSocket access, then forwards to Nginx on 28502. Nginx strips the monitoring prefixes before forwarding to the two private monitoring ports. The K3s API, Qdrant and the raw RAG API have no public tunnel. Use test data only. Anyone holding the web password can view the monitoring interfaces.

## Troubleshooting

- If publishing skips, check the push event, message, branch and RELEASE_BRANCH.
- If a run fails before the tunnel starts, inspect the first failing step in K3s live checks. Check the Nginx configuration test and local authenticated probes.
- If Preview links shows unavailable, read tunnel.txt in the monitoring artifact. Confirm the token belongs to the assigned domain and stop any other agent using it. Share only the error code and sanitized output.
- The summary checks the agent mapping and public password challenge. Browser rendering and interactive login still need verification. If the old password is cached, open a new private browser window.
- If the preview fails after opening, check the hold step for a stopped process or lost connectivity. Reports are snapshots taken before the live window.

## Optional cleanup

After a successful test, check for references before removing old files. The overlay does not delete anything. Old preview files can include scripts/cloudflare.sh, scripts/check-preview.py, scripts/public-dns.py and scripts/ngrok-chat.sh. Remove only unused files tracked by your repository. Review git status before committing. To roll back a dedicated preview commit, use git revert with its commit ID.
