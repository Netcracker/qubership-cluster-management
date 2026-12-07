# Windows laptop (WSL 2)

Everything runs in Linux, so on Windows the lab runs in WSL 2. These steps target a typical corporate laptop
(x64, 16–32 GB RAM, 512 GB SSD, VPN and proxy). They follow the tested Ubuntu 24.04 setup;
the complete sequence on such a laptop has not been run end to end yet. Steps 1-5 prepare the laptop once;
steps 6-8 apply later, while you work.

## 1. WSL and its limits

In PowerShell as administrator: `wsl --install -d Ubuntu-24.04`, then reboot.
WSL takes half of the RAM by default. A running AWS lab used about 4 GB on the test VM (k3s node, applications,
tools container); with Nexus installing, plan for about 8 GB at the peak and 40 GB of disk with the image cache
(an estimate, not a measurement). Create `%UserProfile%\.wslconfig`:

```ini
[wsl2]
memory=10GB        # 16 GB laptop; 20GB on a 32 GB one
processors=6
swap=8GB
[experimental]
sparseVhd=true     # the virtual disk gives freed space back to Windows
```

`sparseVhd` applies to distributions installed afterwards; for one that already exists, run
`wsl --manage Ubuntu-24.04 --set-sparse true` once (with WSL shut down). On a 16 GB laptop run one lab at a time;
close the browser tabs you do not need during `task lab:deploy`.

Enable systemd in the distribution, so Docker and the Nix daemon of Devbox start with WSL:

```bash
printf '[boot]\nsystemd=true\n' | sudo tee /etc/wsl.conf
```

Apply both files with `wsl --shutdown` in PowerShell and open a new WSL shell.

## 2. VPN, proxy and certificates

Set up the network first: on a corporate laptop the Docker installation and the clone need the proxy and its CA.

- Windows proxy settings do not reach WSL: export `HTTPS_PROXY`, `HTTP_PROXY` and `NO_PROXY` in `~/.bashrc`
  ([proxies](getting-started.md#4-network-access-proxies-and-providers)).
- Give Docker the same proxy in `/etc/systemd/system/docker.service.d/proxy.conf`
  ([Docker daemon proxy](https://docs.docker.com/engine/daemon/proxy/)); Docker reads it when it starts.
- A corporate TLS-inspecting proxy needs its root CA in WSL: copy it to `/usr/local/share/ca-certificates/` and run
  `sudo update-ca-certificates`. If Docker is already running, restart it.
- If the VPN breaks WSL networking altogether, try `networkingMode=mirrored` under `[wsl2]` in `.wslconfig`.
- Corporate VPNs often hold 172.18.0.0/16: `lab:up` then skips slot 0 and takes slot 1
  ([Parallel lab environments](local-development.md#parallel-lab-environments) shows how to keep slot 0).

## 3. Docker inside WSL

Install [Docker Engine for Ubuntu](https://docs.docker.com/engine/install/ubuntu/) with the Compose plugin in the
WSL distribution, not Docker Desktop: that is the tested setup, the tools container's host network is then the WSL
machine itself, and no Docker Desktop licence is needed. Let your user run it:

```bash
sudo usermod -aG docker "$USER"
```

Open a new WSL shell and check `docker info --format '{{.OSType}}'` (expected `linux`). Docker Desktop with
WSL integration still works if you already use it: then enable Settings → Resources → Network → **Enable host
networking** and stop its Kubernetes. Do not run both engines at once.

## 4. Checkout in the Linux file system

Clone into the WSL home, for example `~/work/qubership-cluster-management`, never under `/mnt/c/...`: the tools
container mounts the checkout at the same path, and a Windows drive is slow through 9P, has no Unix owners, and
turns scripts' line endings and symlinks into broken files. Clone with Git in WSL
(`git config --global core.autocrlf input`), not with Git for Windows. Edit the files from Windows through
VS Code **WSL** or JetBrains Gateway (WSL); `\\wsl$\Ubuntu-24.04\home\<user>\work` opens the folder in Explorer.

## 5. Continue with First run

Install Devbox in WSL and continue with
[First run](getting-started.md#3-get-the-repository-and-create-settings). The steps below apply once the lab runs.

## 6. Browser on Windows

WSL forwards its localhost ports to Windows, so Edge or Chrome on Windows opens the URLs listed in
[AWS application endpoints](local-development.md#aws-application-endpoints). Port 80 can already be in use on
Windows (IIS, another proxy): `netstat -ano | findstr :80` in PowerShell shows the owner; stop it, or use a lab in
another slot, whose ALB port `task lab:env` prints.

## 7. First build

The first `task test` builds the tools image; later builds reuse the BuildKit cache. The image cache
([Image cache](local-development.md#image-cache)) keeps the cluster images after the first deployment.

## 8. Free the laptop after work

`task lab:stop` keeps data; `task lab:destroy` first if you do not need the deployment. `wsl --shutdown` in
PowerShell gives all memory back to Windows. Disk: `docker system df`, then `docker image prune` or
`docker volume rm qcm-registry-cache`.
