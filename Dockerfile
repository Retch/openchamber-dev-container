FROM fedora:44

RUN dnf update -y && dnf install -y \
    curl \
    git \
    tar \
    gzip \
    bzip2 \
    procps-ng \
    libatomic \
    && dnf clean all

ENV NVM_DIR="/usr/local/nvm"

# Required build args, passed by run_openchamber_podman.sh from
# node-versions.conf / python-versions.conf. No default on purpose.
ARG NODE_VERSION
ENV NODE_VERSION=${NODE_VERSION}

ARG EXTRA_NODE_VERSIONS=""

ARG PYTHON_VERSION

ARG EXTRA_PYTHON_VERSIONS=""

ARG ARTCRAFT_APPS=""

ARG CHROME_DEVTOOLS_MCP=""

RUN if [ -z "${NODE_VERSION}" ] || [ -z "${PYTHON_VERSION}" ]; then \
        echo "ERROR: NODE_VERSION and PYTHON_VERSION build args are required (node-versions.conf / python-versions.conf)" >&2; \
        exit 1; \
    fi

# Chromium is only needed by the Chrome DevTools MCP.
RUN if [ "${CHROME_DEVTOOLS_MCP}" = "yes" ]; then \
        dnf install -y chromium && dnf clean all; \
    fi

# Install latest nvm release (resolved at build time)
RUN mkdir -p $NVM_DIR && \
    nvm_version="$(curl -fsSL -o /dev/null -w '%{url_effective}' https://github.com/nvm-sh/nvm/releases/latest)" && \
    nvm_version="${nvm_version##*/}" && \
    curl -o- "https://raw.githubusercontent.com/nvm-sh/nvm/${nvm_version}/install.sh" | bash

RUN bash -c 'source $NVM_DIR/nvm.sh && \
    for v in $EXTRA_NODE_VERSIONS; do \
        nvm install "$v"; \
    done && \
    nvm install $NODE_VERSION && \
    nvm alias default $NODE_VERSION && \
    curl -fsSL https://opencode.ai/v2/install | bash -s -- --no-modify-path'

RUN bash -c 'source $NVM_DIR/nvm.sh && nvm use default && \
    npm install -g @openchamber/web && \
    if [ "$CHROME_DEVTOOLS_MCP" = "yes" ]; then \
        cache="$(mktemp -d)" && \
        trap "rm -rf -- \"\$cache\"" EXIT && \
        npm install -g --cache "$cache" chrome-devtools-mcp && \
        ln -sf "$(npm prefix -g)/bin/chrome-devtools-mcp" /usr/local/bin/chrome-devtools-mcp && \
        test -x /usr/local/bin/chrome-devtools-mcp; \
    fi'

RUN bash -c 'source $NVM_DIR/nvm.sh && \
    ln -sf "$(nvm which default)" /usr/local/bin/node && \
    ln -sf "$(dirname "$(nvm which default)")/npm" /usr/local/bin/npm && \
    ln -sf "$(dirname "$(nvm which default)")/npx" /usr/local/bin/npx'

RUN printf '#!/usr/bin/env bash\nexport NVM_DIR="/usr/local/nvm"\n. "$NVM_DIR/nvm.sh" --no-use\nnvm "$@"\n' > /usr/local/bin/nvm && \
    chmod +x /usr/local/bin/nvm

ENV UV_PYTHON_INSTALL_DIR="/usr/local/share/uv/python"
ENV UV_PYTHON=${PYTHON_VERSION}

RUN curl -LsSf https://astral.sh/uv/install.sh | env UV_INSTALL_DIR=/usr/local/bin UV_NO_MODIFY_PATH=1 sh && \
    if [ -n "${PYTHON_VERSION}${EXTRA_PYTHON_VERSIONS}" ]; then \
        uv python install ${PYTHON_VERSION} ${EXTRA_PYTHON_VERSIONS}; \
    fi && \
    if [ -n "${PYTHON_VERSION}" ]; then \
        py="$(uv python find "${PYTHON_VERSION}")" && \
        ln -sf "${py}" /usr/local/bin/python3 && \
        ln -sf "${py}" /usr/local/bin/python; \
    fi

ENV PATH="/root/.local/bin:/root/.opencode/bin:$PATH"
ENV OPENCODE_BINARY="/root/.opencode/bin/opencode"
ENV OPENCHAMBER_HOST=0.0.0.0

ENV BASH_ENV=/root/.bashrc

ENV ENV=/etc/profile.d/nvm.sh

RUN printf 'export NVM_DIR="/usr/local/nvm"\n[ -s "$NVM_DIR/nvm.sh" ] && \\. "$NVM_DIR/nvm.sh"\n\nnvm_use_cd() {\n    if [ -f "$PWD/.nvmrc" ]; then\n        nvm use --silent "$(cat "$PWD/.nvmrc")" >/dev/null 2>&1\n    else\n        nvm use --silent default >/dev/null 2>&1\n    fi\n}\ncd() { builtin cd "$@" && nvm_use_cd; }\nnvm_use_cd\n' > /etc/profile.d/nvm.sh && \
    chmod +x /etc/profile.d/nvm.sh && \
    cat /etc/profile.d/nvm.sh >> /root/.bashrc

COPY entrypoint.sh /usr/local/bin/entrypoint.sh
RUN chmod +x /usr/local/bin/entrypoint.sh

COPY artcraft_mcp_templates/ /usr/local/share/artcraft_mcp_templates/
COPY extra_mcp_templates/ /usr/local/share/extra_mcp_templates/

COPY install-artcraft-apps.sh /usr/local/bin/install-artcraft-apps.sh
RUN chmod +x /usr/local/bin/install-artcraft-apps.sh

RUN /usr/local/bin/install-artcraft-apps.sh && rm /usr/local/bin/install-artcraft-apps.sh

COPY register-chrome-devtools-mcp.sh /usr/local/bin/register-chrome-devtools-mcp.sh
RUN if [ "${CHROME_DEVTOOLS_MCP}" = "yes" ]; then \
        parser_dir="$(mktemp -d)" && \
        trap 'rm -rf "$parser_dir"' EXIT && \
        npm install --prefix "$parser_dir" --cache "$parser_dir/.npm-cache" \
            --ignore-scripts --no-package-lock --no-audit --no-fund jsonc-parser && \
        NODE_PATH="$parser_dir/node_modules" bash /usr/local/bin/register-chrome-devtools-mcp.sh; \
    fi && \
    rm /usr/local/bin/register-chrome-devtools-mcp.sh

WORKDIR /root/projects
EXPOSE 3000

CMD ["/usr/local/bin/entrypoint.sh"]
