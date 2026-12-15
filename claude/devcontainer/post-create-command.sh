#!/bin/bash
if [ ! -L /home/${EXEC_USERNAME}/${CONTAINER_AGENT_DIR}/agents ]; then
    ln -sf /scripts/agents /home/${EXEC_USERNAME}/${CONTAINER_AGENT_DIR}/agents
fi