# Docker on Ubuntu EC2

Provision the host through [AWS infrastructure](../infra/README.md). In VS Code Remote SSH open your checkout on the host or clone the private repository using your own Git credentials. Run from the repository root on Ubuntu.

```bash
umask 077
if [ ! -e .env ]; then
  cp .env.example .env
  sed -i "s/^APP_API_KEY=$/APP_API_KEY=$(openssl rand -hex 32)/" .env
fi
chmod 600 .env
nano .env
```

Set GROQ_API_KEY privately. Keep the generated APP_API_KEY and the sample threshold. For an existing .env verify all three. To build on the host run these commands.

```bash
sudo docker compose config --quiet
sudo docker compose up -d --build
sudo docker compose ps
sudo docker compose logs --tail 60 api
```

To use the exact CI release instead, add API_IMAGE and CHAT_IMAGE to .env with their full ghcr.io/...@sha256:... references from the CI summary. For private packages run sudo docker login ghcr.io and enter a scoped package reader credential when prompted. Then run the following.

```bash
sudo docker compose up --no-build --pull always -d
sudo docker logout ghcr.io
```

The host docs/ directory is mounted read-only over the bundled corpus. Check out the matching commit. First startup downloads the model and indexes the docs. Once healthy, forward the loopback ports from Windows.

```powershell
ssh -N -i "$env:USERPROFILE\.ssh\YOUR_KEY.pem" -L 8501:127.0.0.1:8501 -L 8000:127.0.0.1:8000 ubuntu@PUBLIC_IP
```

Open http://127.0.0.1:8501. Keep the SSH session open. Avoid exposing 8501 or 8000 in the security group. Use sudo docker compose restart api after changing docs. Use sudo docker compose up -d --force-recreate after changing environment settings. Use sudo docker compose down to stop the stack and retain the named volumes. Stop the instance separately to stop compute usage.
