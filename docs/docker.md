# Docker: images, containers and local diagnostics

## Images versus containers
A Docker image is a packaged filesystem and metadata used as a template for containers. A container is a running or stopped instance of an image with its own writable layer. Building an image does not start a container. Use a Dockerfile to describe the image, and use a repeatable version tag or immutable digest to identify it.

Example:
```powershell
docker build -t docs-assistant:local .
docker run --rm docs-assistant:local
docker images
docker ps -a
```

## Inspect a running container
Find the container name or ID with `docker ps`. Inspect its logs using `docker logs <container>` and use `docker logs --tail 100 <container>` for the most recent output. Use `docker logs -f <container>` to follow new output; Ctrl+C stops following the logs without stopping the container. Docker collects standard output and standard error according to the configured logging driver. Inspect metadata with `docker inspect <container>` and resource usage with `docker stats`.

## Ports and network access
The host port and container port may differ. With `docker run -p 127.0.0.1:8080:80 IMAGE`, port 8080 is bound to the host loopback interface and forwarded to port 80 inside the container. Avoid exposing a private database to an unrestricted interface. Containers on the same user-defined network can discover each other by name.

## Persistent data and layers
Container writable layers disappear when the container is removed. Named volumes and appropriate bind mounts allow data to survive container replacement. Inspect volumes before deleting anything. For a database, use the application's documented storage directory and maintain backups. Never put credentials in Dockerfile instructions, build arguments, or image layers.

## Troubleshoot image builds
Check the build context, Dockerfile path, base image availability and actual error message. Use .dockerignore to exclude virtual environments, secret files and generated data. Prefer small, versioned base images and non-root runtime users. Run dependency and image scans before publishing. Do not disable TLS or bypass endpoint controls to solve registry errors.

References:
- https://docs.docker.com/get-started/docker-concepts/the-basics/what-is-an-image/
- https://docs.docker.com/reference/cli/docker/container/logs/
- https://docs.docker.com/engine/storage/volumes/
