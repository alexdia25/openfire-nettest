#!/usr/bin/env bash
# Fetches the engine submodule on a CI runner (alexdia25/openfire#140, wiki document 192). The engine's repo is private: it is fetched over SSH
# with a read-only deploy key on openfire-engine, which the workflow passes in $KEY from this repo's ENGINE_DEPLOY_KEY secret. Pull requests
# from forks get no secrets, so they cannot build.
set -eu
mkdir -p ~/.ssh
printf '%s\n' "$KEY" > ~/.ssh/engine_key
chmod 600 ~/.ssh/engine_key
echo "github.com ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAAIOMqqnkVzrm0SdG6UOoqKLsabgH5C9okWi0dh2l9GKJl" >> ~/.ssh/known_hosts
git -c url."git@github.com:alexdia25/openfire-engine.git".insteadOf=https://github.com/alexdia25/openfire-engine.git \
	-c core.sshCommand="ssh -i ~/.ssh/engine_key -o IdentitiesOnly=yes" submodule update --init --depth 1
rm -f ~/.ssh/engine_key
git -C addons/openfire_engine log --oneline -1
