# Tools image

The infrastructure tools run in a container of the tools image ([Dockerfile](../Dockerfile)), with the checkout
mounted at the same path and the host network. `devbox shell` ([devbox.json](../devbox.json)) brings the developer
tools on the host. This page is the single list of the tools and their versions.

Task is in both places: on the host for the developer [Taskfile.yml](../Taskfile.yml), and in the image for the
operator Taskfile [local/Taskfile.yml](../local/Taskfile.yml), which the Atmos workflows call in the container. The
image keeps no other developer tools. How to run an operator task:
[Devbox, Taskfiles and the tools container](local-development.md#devbox-taskfiles-and-the-tools-container).

## Contents and versions

| Tool | Version | Where |
|---|---|---|
| Task | 3.53.1 | `devbox shell` ([devbox.json](../devbox.json)) and the tools image, for the operator Taskfile |
| GitHub CLI (`gh`) | 2.104.0 | `devbox shell`: pull requests, issues and workflow runs ([signing in](getting-started.md#github-cli-sign-in)) |
| Atmos | 1.234.1 | tools image ([Dockerfile](../Dockerfile)) |
| OpenTofu | 1.13.9 (modules require >= 1.8.0) | tools image |
| kubectl | 1.34.3 | tools image |
| Helm, helm-diff | 4.3.1, 3.15.13 | tools image |
| Helmfile | 1.8.1 | tools image |
| AWS CLI | 2.37.9, 17 service models (`AWSCLI_SERVICES`) | tools image |
| Kubemarine | 0.55.0 | tools image |
| sops, age | 3.13.3, 1.3.2 | tools image |
| crane, yq | 0.22.1, 4.53.6 | tools image |
| gpg, gpg-agent | Ubuntu package (for sops) | tools image |

The Dockerfile pins the versions; a version change also needs the new `<TOOL>_SHA256_AMD64` and `_ARM64` build args,
or the build fails. The first task that needs the tools builds the image, and a Dockerfile change rebuilds it.

Not in the image: unzip, binutils, python3-venv, gpgsm/dirmngr, the Docker CLI and Compose, Terraform; a derived image
installs what it needs.

## Image tags

The dev tools image is `qcm-tools:dev-<hash>`, the hash of its build input (`Dockerfile`, `.dockerignore`): checkouts
with the same input share one image, others build their own. `task image:prune` removes dev tags that no container uses.
`task image:release` builds the linux/amd64 image as CI does (`qcm-tools:local`); pass it as
`task tools:shell IMAGE=qcm-tools:local` to use it instead of the native build.

## Extending the image

Edit the [Dockerfile](../Dockerfile); `task image` (or any task that starts the tools container) rebuilds it.

1. **AWS CLI service:** the image keeps 17 service models. Append the name (as in `aws <service>`) to `AWSCLI_SERVICES`
   (an empty value keeps all of them), rebuild, and check with `task run -- aws <service> help`.
2. **Helm plugin:** add a pinned, sha256-verified download like the `helm-diff` part of the `helm` stage, installed
   into `/plugins`, which the final image copies to `HELM_PLUGINS=/usr/local/share/helm/plugins` (readable by any uid).
3. **Another tool binary:** add a stage `FROM gobase AS <tool>` with `ARG <TOOL>_VERSION <TOOL>_SHA256_AMD64
   <TOOL>_SHA256_ARM64 TARGETARCH`, download with `fetch URL FILE SHA_AMD64 SHA_ARM64` into `/out`, run
   `strip-check /out/<tool> version` for a Go binary (strip, start check), and add `COPY --from=<tool> /out/ /usr/local/bin/`
   to the final stage. Take the hashes from the project's release checksums; a mismatch fails the build.
4. **System package:** a package goes into the `rootfs` stage's `apt-get install`; one that needs perl needs the
   [perl note](#image-notes).

## Bumping a tool by hand

[Renovate](../renovate.json) does not see the tool versions: the versions and checksums are plain `ARG`s,
not a package manifest. The same goes for `devbox.lock`. To bump a tool:

1. Change `<TOOL>_VERSION` in the [Dockerfile](../Dockerfile).
2. Copy the new `<TOOL>_SHA256_AMD64` and `_ARM64` from the release's checksum file (or `sha256sum` the two
   downloaded binaries); a wrong hash fails the build, which is intended.
3. Update the version in the [tools table](#contents-and-versions) and run `task image:release` (or `task test`) to
   check the build.
4. Task and the other Devbox packages: `devbox update <package>` (or `devbox update` for all) rewrites `devbox.lock`;
   commit it with `devbox.json`. Keep `devbox-version` in `.github/workflows/*.yml` in step with the local Devbox.
5. Images inside Taskfiles, which Renovate does not see either, are two variables of the
   [Taskfile](../Taskfile.yml). `SYSTEM_IMAGES` of `lab:cache-warm` lists the k3s system images
   `rancher/mirrored-coredns-coredns`, `mirrored-metrics-server` and `mirrored-pause`; change them together with the
   k3s version of Floci, whose image is in [local/compose.yml](../local/compose.yml). `ALPINE_IMAGE` serves the
   warm-up, `lab:release` and the Docker queries of [local/lab-env.sh](../local/lab-env.sh); it keeps the digest of
   `local/lab/Dockerfile`, which Renovate updates. Renovate also skips the scanner images of
   [compose.lint.yml](../compose.lint.yml) (Trivy, tflint, yamllint), because their registry prefix
   `${LINT_REGISTRY:-...}` is a variable: change their tag and digest there by hand.
6. Renovate does not read the images inside a `kubernetes_manifest` block either: the `nginx` image of
   [manifest-wait](../components/terraform/kubernetes/manifest-wait/main.tf) is bumped by hand. Keep it on the tag of
   [nginx](../components/terraform/kubernetes/nginx/main.tf), which Renovate updates.

## Image notes

The Go tools are not packed: a packed binary unpacks itself into private memory at every start, which slows every
atmos call and multiplies the memory of parallel calls. Helm plugins live in
`HELM_PLUGINS=/usr/local/share/helm/plugins`, outside HOME: install more there in a derived image.
The image sets `ATMOS_VERSION_CHECK_ENABLED=false`: the release check adds a network request to every atmos call,
and the version is pinned in the Dockerfile. Set it to `true` to see the notice.
To keep the image small, perl is replaced by empty placeholder packages; before installing a package that needs perl
into the image or a derived one, run `apt-get install --reinstall perl liberror-perl git-man`.
