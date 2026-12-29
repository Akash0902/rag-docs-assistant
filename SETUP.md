# Monitoring preview

Extract separately. From the clean feature checkout run `py -3.12 path/to/install.py`.
The installer preserves CI triggers, audit policy, release logic and reusable AWS jobs.
It replaces the verification job and scripts/verify.sh and adds the helper scripts and links job.
Review git diff before committing. Full workflow files are included for comparison.

In Settings → Secrets and variables → Actions → Secrets, add PREVIEW_EMAIL as one
repository secret containing your own email address. Only allow trusted people to push to
feature. Use the exact commit subject verify-k3s with no body. This publishes to GHCR.
The existing temporary Pillow audit exception expires January 11, 2027 UTC.

Open the Actions run Summary and refresh after Dashboard links finishes. A second
runner polls for the report while K3s starts. Two concurrent runner slots are needed
for live links. The 15 minutes start when both tunnels register, before upload.
URLs are visible to people who can read the run. Cloudflare requires an email PIN.
The disposable Grafana instance allows Viewer access inside the cluster behind that gate.
Prometheus exposes its query UI to the approved visitor. Use only disposable demo data.
No AWS resources are required. The extra job and waiting time consume Actions minutes.
Only verification uses this setup. No tunnel is opened without PREVIEW_EMAIL.

The monitoring artifact contains Kubernetes status, the Grafana dashboard definition,
Prometheus snapshots and temporary link metadata. It is a snapshot before the viewing window,
not a replay. The report remains available for up to seven days subject to repository settings.
If the links expire, push a new verify-k3s commit. If the monitoring job fails,
check the earliest error. If retrying, rerun all jobs so both jobs share the attempt number.
