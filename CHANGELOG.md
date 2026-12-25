# Changelog

## [Unreleased]

### Fixed
- `convert_text` no longer crashes the server when a shorter Taiwanese term replaces a word in front of a term that was already replaced near the end of the text (for example `计算机和人工智能`). `position` in the change list is now always the position in the returned text.
- `swift build` and `swift test` work again: the manifest named a test folder that was not in the repository.

### Added
- Tests for conversion, lookup, custom terms and storage, run by GitHub Actions on Linux.

## [0.1.0] - 2026-02-22

### Added
- Initial release
- Text conversion: `convert_text` (longest-match-first algorithm)
- Term lookup: `lookup_term`, `search_terms`
- Dictionary info: `list_categories`, `get_stats`
- Custom terms: `add_term`, `remove_term`
- Online update: `update_dictionary` (g0v JSON/CSV + Wikipedia)
- Data sources: g0v/moedict-data-csld, Wikipedia cross-strait term lists
