#!/usr/bin/env bash
# Build the compute server for Linux x64 on this Mac and install it on victus.
# Needs: SSH alias `victus` (tailnet). Adds Tailscale paths; never replaces one.
set -euo pipefail
here="$(cd "$(dirname "$0")/.." && pwd)"
out="$(mktemp -d)/projectfit-compute"
(cd "$here" && dart pub get >/dev/null && dart compile exe bin/server.dart \
  --target-os=linux --target-arch=x64 -o "$out")
ssh victus 'mkdir -p ~/projectfit-server/compute ~/.config/systemd/user'
scp "$out" victus:projectfit-server/compute/projectfit-compute.new
scp "$here/deploy/projectfit-compute.service" victus:.config/systemd/user/projectfit-compute.service
ssh victus 'set -e
  mv ~/projectfit-server/compute/projectfit-compute.new ~/projectfit-server/compute/projectfit-compute
  chmod 700 ~/projectfit-server/compute/projectfit-compute
  systemctl --user daemon-reload
  systemctl --user enable --now projectfit-compute.service
  systemctl --user restart projectfit-compute.service
  # Same base as the archive server, one path deeper (added, never replacing):
  tailscale funnel --bg --https=443 --set-path=/pfs/v1/compute http://127.0.0.1:8772
  tailscale serve --bg --https=8771 --set-path=/v1/compute http://127.0.0.1:8772
  sleep 1; curl -fsS http://127.0.0.1:8772/health; echo'
