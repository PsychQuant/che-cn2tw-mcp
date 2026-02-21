# Privacy Policy

## Data Collection

This MCP server:
- Runs entirely locally on your Mac
- Does not collect or transmit any personal data to third parties
- Does not require any API keys or authentication tokens

## Local Storage

Dictionary data is stored locally at `~/.che-cn2tw-mcp/`:
- `dictionary.json` — downloaded term pairs from public sources
- `custom.json` — user-defined custom term pairs

No personal data is stored in these files.

## Third-Party Services

When `update_dictionary` is called, this extension fetches data from:
- **GitHub** (raw.githubusercontent.com) — to download g0v/moedict-data-csld dictionary files
- **Wikipedia** (zh.wikipedia.org) — to parse cross-strait term difference pages via MediaWiki API

These requests are read-only and contain no personal information.

## Contact

For questions about this privacy policy, please open an issue at:
https://github.com/kiki830621/che-cn2tw-mcp/issues
