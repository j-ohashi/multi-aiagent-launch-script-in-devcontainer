FROM node:22

# --build-arg(devcontainer upの場合はdevcontainer.json の build.args)で指定された引数の受け取り(ARGはbuild時のみ、ENVはイメージ内に残る)
ARG TZ
ARG USERNAME=node
ARG AGENT_VERSION=latest
ARG GIT_DELTA_VERSION=0.18.2
ARG ZSH_IN_DOCKER_VERSION=1.2.0
ARG FW_SCRIPT_NAME=init-firewall.sh

ENV TZ="$TZ"

# Set `DEVCONTAINER` environment variable to help with orientation
ENV DEVCONTAINER=true

# Install global packages
ENV NPM_CONFIG_PREFIX=/usr/local/share/npm-global
ENV PATH=$PATH:/usr/local/share/npm-global/bin

# Set the default shell to zsh rather than sh
ENV SHELL=/bin/zsh

# デフォルトエディタを設定
ENV EDITOR=nano
ENV VISUAL=nano

# 必要なパッケージをインストールし、aptのキャッシュを削除する
RUN apt-get update && apt-get install -y --no-install-recommends \
  less \
  git \
  procps \
  sudo \
  fzf \
  zsh \
  man-db \
  unzip \
  gnupg2 \
  gh \
  iptables \
  ipset \
  iproute2 \
  dnsutils \
  aggregate \
  jq \
  nano \
  vim \
  && apt-get clean && rm -rf /var/lib/apt/lists/*

# Ensure default node user has access to /usr/local/share
RUN mkdir -p /usr/local/share/npm-global && \
  chown -R $USERNAME:$USERNAME /usr/local/share

# Persist bash history.
RUN SNIPPET="export PROMPT_COMMAND='history -a' && export HISTFILE=/commandhistory/.bash_history" \
  && mkdir /commandhistory \
  && touch /commandhistory/.bash_history \
  && chown -R $USERNAME /commandhistory

# Create workspace and config directories and set permissions
RUN mkdir -p /workspace /home/$USERNAME/.claude && \
  chown -R $USERNAME:$USERNAME /workspace /home/$USERNAME/.claude

WORKDIR /workspace

RUN ARCH=$(dpkg --print-architecture) && \
  wget "https://github.com/dandavison/delta/releases/download/${GIT_DELTA_VERSION}/git-delta_${GIT_DELTA_VERSION}_${ARCH}.deb" && \
  sudo dpkg -i "git-delta_${GIT_DELTA_VERSION}_${ARCH}.deb" && \
  rm "git-delta_${GIT_DELTA_VERSION}_${ARCH}.deb"

# Set up non-root user
USER $USERNAME

RUN sh -c "$(wget -O- https://github.com/deluan/zsh-in-docker/releases/download/v${ZSH_IN_DOCKER_VERSION}/zsh-in-docker.sh)" -- \
  -p git \
  -p fzf \
  -a "source /usr/share/doc/fzf/examples/key-bindings.zsh" \
  -a "source /usr/share/doc/fzf/examples/completion.zsh" \
  -a "export PROMPT_COMMAND='history -a' && export HISTFILE=/commandhistory/.bash_history" \
  -x

# Install Claude Code
RUN npm install -g @anthropic-ai/claude-code@${AGENT_VERSION}
RUN git config --global --add safe.directory /workspace

# COPY Post create command script
COPY post-create-command.sh /usr/local/bin/
# Copy and set up firewall script
# rootで実行するため、実行ユーザーに sudo権限を付与
COPY ${FW_SCRIPT_NAME} /usr/local/bin/
USER root
RUN chmod +x /usr/local/bin/post-create-command.sh
RUN chmod +x /usr/local/bin/${FW_SCRIPT_NAME} && \
  echo "$USERNAME ALL=(root) NOPASSWD: /usr/local/bin/$FW_SCRIPT_NAME" > /etc/sudoers.d/node-firewall && \
  chmod 0440 /etc/sudoers.d/node-firewall
USER $USERNAME
