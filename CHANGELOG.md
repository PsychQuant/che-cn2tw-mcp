# Changelog

## [Unreleased]

## [0.2.0] - 2026-12-26

### Fixed
- Two requests can no longer touch the dictionary at the same moment. While an update waits for the network, others still run.
- `convert_text` no longer crashes the server when a shorter Taiwanese term replaces a word in front of a term that was already replaced near the end of the text (for example `计算机和人工智能`). `position` in the change list is now always the position in the returned text.
- `swift build` and `swift test` work again: the manifest named a test folder that was not in the repository.

### Added
- MCP 2026-07-28, next to the older versions.
- Tests for conversion, lookup, custom terms and storage, run by GitHub Actions on Linux.

### Changed

- **macOS 15 is required**, because swift-sdk 1.0 needs it. 0.1.0 is the last version for macOS 13 and 14.
- An idle server no longer wakes up. It used to look for input every 10 ms, once for each open client session.
- swift-sdk 1.x through [che-mcp-kit-swift](https://github.com/PsychQuant/che-mcp-kit-swift), and Swift 6 language mode. Building needs Swift 6.2.3.
- On Linux the server uses swift-sdk directly: the kit is for macOS.

## [0.1.0] - 2026-02-22

### Added
- Initial release
- Text conversion: `convert_text` (longest-match-first algorithm)
- Term lookup: `lookup_term`, `search_terms`
- Dictionary info: `list_categories`, `get_stats`
- Custom terms: `add_term`, `remove_term`
- Online update: `update_dictionary` (g0v JSON/CSV + Wikipedia)
- Data sources: g0v/moedict-data-csld, Wikipedia cross-strait term lists
