#!/usr/bin/env bash
set -euo pipefail

config_dir="${CONFIG_DIR:-/etc/opencode}"
config_path="${config_dir}/opencode.jsonc"
template="${CHROME_DEVTOOLS_MCP_TEMPLATE:-/usr/local/share/extra_mcp_templates/chrome-devtools.jsonc}"

mkdir -p "${config_dir}"

output="$(mktemp "${config_dir}/.opencode.jsonc.XXXXXX")"
trap 'rm -f "${output}"' EXIT

node - "${config_path}" "${template}" > "${output}" <<'JS'
const { readFileSync } = require('node:fs');
const { applyEdits, findNodeAtLocation, getNodeValue, modify, parseTree, printParseErrorCode } =
    require('jsonc-parser');

const [configPath, templatePath] = process.argv.slice(2);
const path = ['mcp', 'servers', 'chrome-devtools'];

function parseObject(text, filename) {
    const errors = [];
    const root = parseTree(text, errors, { allowTrailingComma: true });
    if (errors.length) {
        const { error, offset } = errors[0];
        throw new Error(`${filename}: ${printParseErrorCode(error)} at offset ${offset}`);
    }
    if (root?.type !== 'object') {
        throw new Error(`${filename}: expected a JSONC object`);
    }
    return root;
}

let config = '{}\n';
try {
    config = readFileSync(configPath, 'utf8');
} catch (error) {
    if (error.code !== 'ENOENT') throw error;
}

const root = parseObject(config, configPath);
for (const section of [['mcp'], ['mcp', 'servers']]) {
    const existing = findNodeAtLocation(root, section);
    if (existing && existing.type !== 'object') {
        throw new Error(`${configPath}: ${section.join('.')} must be an object`);
    }
}

if (!findNodeAtLocation(root, path)) {
    const entry = getNodeValue(parseObject(readFileSync(templatePath, 'utf8'), templatePath));
    const edits = modify(config, path, entry, {
        formattingOptions: { insertSpaces: true, tabSize: 2 },
    });
    process.stdout.write(applyEdits(config, edits));
}
JS

# Do not replace the file when the entry already exists.
[[ -s "${output}" ]] || exit 0

if [[ -f "${config_path}" ]]; then
    chmod --reference="${config_path}" "${output}"
else
    chmod 0644 "${output}"
fi

mv -f "${output}" "${config_path}"
