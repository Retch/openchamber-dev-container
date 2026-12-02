# openchamber-dev-container

A Fedora based container that runs [OpenChamber](https://getartcraft.com/apps/openchamber)
(the web UI for opencode) together with a configurable selection of the
ArtCraft suite apps.

## Usage

```sh
./run_openchamber_podman.sh
```

OpenChamber then runs in the background on [http://127.0.0.1:3000](http://127.0.0.1:3000)
by default. The port and the UI password come from `container.conf`; the
`OPENCHAMBER_UI_PASSWORD` environment variable overrides the password from the
file.

## Persisted data

The script recreates the container on every start, so only the bind-mounted
directories of this repository survive it: `projects` holds the project
files, `data_opencode` the opencode sessions (chats) and database,
`config_openchamber` the configuration, plus the read-only `config_ssh` and
`config_gitconfig`.

## Inside the image

`run_openchamber_podman.sh` rebuilds the image on every start, so everything in
it is decided at build time:

- **Base packages** (always): curl, git, tar, gzip, bzip2, procps-ng, libatomic
- **Node** via nvm: `NODE_VERSION` is the default version for opencode and
  openchamber, `EXTRA_NODE_VERSIONS` installs more. `nvm use <version>` switches,
  and a `.nvmrc` in a project directory is honored on `cd`.
- **Python** via uv: uv itself is always installed; `PYTHON_VERSION` is the
  default and also backs `UV_PYTHON` and the `python3`/`python` links,
  `EXTRA_PYTHON_VERSIONS` installs more.
- **opencode** and **@openchamber/web**
- **Chromium and Chrome DevTools MCP** for headless browser debugging
- **ArtCraft apps** from `artcraft-apps.conf`, registered as MCP servers

`node-versions.conf` and `python-versions.conf` are required: the script exits
when one is missing or leaves its version empty, and the `Dockerfile` has no
default version either, so the image cannot be built with a guessed version.

Anything else you want preinstalled — further dnf packages, other toolchains,
extra MCP servers — goes into the `Dockerfile` the same way and appears after
the next rebuild.

## Configuration

Five config files in this directory are read on startup:

| File                   | Purpose                                                             |
| ---------------------- | ------------------------------------------------------------------- |
| `container.conf`       | Port and UI password of the running container                       |
| `node-versions.conf`   | Node version for opencode and openchamber, plus additional versions |
| `python-versions.conf` | Default python version for uv, plus additional versions             |
| `artcraft-apps.conf`   | ArtCraft suite apps to install and register as MCP servers          |
| `chrome-devtools.conf` | Whether to install Chromium and the Chrome DevTools MCP             |

`container.conf`, `artcraft-apps.conf` and `chrome-devtools.conf` are optional,
the script supplies their defaults. The two version conf files are not: they
define the only place where the Node and Python versions are written down.

### Python (uv)

`python-versions.conf` selects the Python versions uv installs:

```sh
PYTHON_VERSION="3.13"
EXTRA_PYTHON_VERSIONS=""
```

`PYTHON_VERSION` is the default: it backs `UV_PYTHON`, `python3` and `python`.
uv works on the files in `/root/projects` right away (`uv run`, `uv sync`,
`uv pip`, `uv tool install`), and `uv python install <version>` fetches further
versions at runtime.

### ArtCraft apps

`artcraft-apps.conf` lists the apps to install. The newest release of each app is
downloaded from its GitHub releases page and installed as an RPM, which puts the
app and its `*-cli` into `/usr/bin`. Every app is then registered as an MCP
server for opencode in `/etc/opencode/opencode.jsonc`, so the tools are
available to agents right after the container starts.

The apps work on the files in `/root/projects`, which is the `projects`
directory of this repository; the container mounts it there.

```sh
ARTCRAFT_APPS="pdfcraft wordcraft gridcraft"
```

### MCP templates

The MCP entries are generated from `artcraft_mcp_templates/`, so they stay
adjustable instead of living in a script. A template is the JSON object of one
MCP server:

- `default.jsonc` is used for every app without a template of its own
- `<app>.jsonc` replaces the default for exactly this app

`__APP__` and `__APP_CLI__` are replaced with the app name and its CLI. A
template has to start with `{` and end with `}`; comments in between are fine.

`default.jsonc` confines every app to the mounted projects directory with the
suite's `--automation-read-root` / `--automation-write-root` flags. Each root
grants one direction of file access; a root left out grants none, and upcoming
app versions refuse to start without both flags, so they are not optional:

```jsonc
{
  "type": "local",
  "command": ["__APP_CLI__", "mcp", "--automation-read-root", "/root/projects", "--automation-write-root", "/root/projects"]
}
```

Apps whose CLI does not take those flags yet get a bare template of their own —
today `gridcraft.jsonc`, `lightcraft.jsonc` and `filmcraft.jsonc`, which run
unconfined instead:

```jsonc
{
  "type": "local",
  "command": ["__APP_CLI__", "mcp"]
}
```

Delete such a template once the app's CLI gains the flags; the default then
covers it.

The templates are read when the image is built, so rerun
`./run_openchamber_podman.sh` after changing one.

### Chrome DevTools MCP

`chrome-devtools.conf` decides whether the feature is installed. `CHROME_DEVTOOLS_MCP="yes"`
installs Chromium and `chrome-devtools-mcp`; an empty value installs neither.

The build installs `chrome-devtools-mcp` without a version pin. OpenCode starts
the installed executable directly, without `npx`.
`register-chrome-devtools-mcp.sh` adds the entry from
`extra_mcp_templates/chrome-devtools.jsonc` after the ArtCraft installer,
even when no ArtCraft apps are selected.

Chromium runs headless with a temporary profile. Heap analysis and experimental
WebMCP are enabled; MCP usage statistics, CrUX lookups, and MCP update checks
are disabled. The Chromium sandbox is disabled because the container runs as
root, so only use the browser with trusted pages.
