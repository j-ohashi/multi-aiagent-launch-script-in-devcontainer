#!/bin/bash
set -eu
name="${AGENT_SETTING_FILE_NAME}"
target="/home/${EXEC_USERNAME}/${CONTAINER_AGENT_DIR}/${name}"
if [ ! -e "$target" ] && [ ! -L "$target" ]; then
    ln -s /home/${EXEC_USERNAME}/.codex-config/config.toml "$target"
fi
