# Release checks

The bundled lock combines the earlier project lock with the supplied ONNX lock entries. The offline uv lock check resolved 116 packages. Windows AMD64 and Linux x86_64 installation plans both succeeded in dry-run mode. Packages and model weights are downloaded on the target system.

Using Python 3.12 and the available test environment, 34 of 35 unittest cases passed. The persistence case failed to start because qdrant-client was unavailable. The package is in uv.lock and the test remains enabled. Python compilation, YAML and JSON parsing, shell syntax, internal Markdown links and simulated manifest rendering were checked. These checks do not exercise cloud permissions, Kubernetes admission, real containers or upstream model availability.

## Acceptance checklist

- [ ] Run scripts/setup.py and the full test command in README.md. Check that the persistence test passes.
- [ ] Record preflight, evaluate, two ingest runs and a search after reopening the index. Review one question outside the calibration set.
- [ ] Verify a cited answer through Streamlit, an unrelated question refusal, and a 401 with an invalid API key. Redact all credentials.
- [ ] Record a green CI run and both full image digests. Review the Terraform plan, apply manually and verify Docker on the host.
- [ ] Confirm the second Terraform plan, Compose health and local SSH tunnel. Verify the EKS deployment, persistence after restarting Qdrant and rollback in a test cluster.
- [ ] Verify the Prometheus target, traffic dashboard, alert routing and HTTPS certificate if enabled. Document cleanup and retained storage charges.
