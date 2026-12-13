# Linux: practical DevOps runbook

## Disk usage and filesystem capacity
Use `df -h` to inspect available space on mounted filesystems in human-readable units. Use `du -sh /path` for the total size occupied by a particular directory. These commands measure different things: df reports filesystem allocation and du walks files. Check inode usage with `df -i` when file creation fails despite free byte capacity. Investigate large directories before deleting anything.

## Systemd service troubleshooting
Use `systemctl status SERVICE` to see whether a unit is active, its last failure and recent logs. Use `journalctl -u SERVICE -n 100 --no-pager` to inspect recent service journal entries and `journalctl -u SERVICE -f` to follow logs. Check the service configuration, exit status, resource limits and dependency availability. Restart only a service you are authorized to manage, after understanding the failure.

## Process and resource inspection
Use `ps aux` to inspect running processes, `top` for live CPU and memory usage, and `free -h` for memory statistics. A high-memory process may be legitimate; investigate trends and the application's resource requirements. Avoid killing processes blindly.

## Networking diagnostics
Use `ss -lnt` to list listening TCP sockets. Use `curl --fail --show-error https://host/health` to check an authorized HTTPS endpoint; verify the actual hostname and certificate chain. A connection refusal can mean no listener, while a timeout may indicate routing or firewall issues. Never use insecure TLS flags to mask a certificate error.

## Permissions and secrets
File permissions determine which users can read, modify or execute a file. Apply least privilege. Do not commit passwords, API keys or private keys. Use an approved secret store and inject credentials at runtime. Do not turn off endpoint protection to install software.

References:
- https://www.gnu.org/software/coreutils/manual/html_node/df-invocation.html
- https://www.gnu.org/software/coreutils/manual/html_node/du-invocation.html
- https://www.freedesktop.org/software/systemd/man/latest/systemctl.html
- https://www.freedesktop.org/software/systemd/man/latest/journalctl.html
