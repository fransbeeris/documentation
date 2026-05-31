# CLAUDE.md

This file provides guidance to Claude Code (claude.ai/code) when working with code in this repository.

## What This Repo Is

The official Odoo documentation site for Odoo 17.0, built with Sphinx and written in reStructuredText (RST). It supports 20+ languages (via Transifex) and multiple Odoo versions.

## Common Commands

```bash
make            # Build HTML docs to _build/
make fast       # Build with collapsed menu (faster)
make clean      # Delete _build/
make test       # Run sphinxlint + custom checkers
make review     # Extended checks with line length (interactive)
make gettext    # Generate .pot files for translation
```

Run a single test file or subset:
```bash
python tests/main.py content/path/to/file.rst
```

## Commit Message Format

Follow `commit_template.txt`. Tags: `[ADD]`, `[IMP]`, `[FIX]`, `[REM]`, `[REF]`, `[MOV]`

Format: `[TAG] module: short description`

Example: `[IMP] sales: compress images to save space`

## Architecture

- **`content/`** — RST source files organized by section (applications, administration, developer, contributing, legal)
- **`extensions/`** — Custom Sphinx extensions: `odoo_theme/` (Bootstrap-based HTML theme), `cards/`, `redirects/`, `custom_admonitions/`, `embedded_video/`, `spoilers/`, etc.
- **`tests/checkers/`** — Custom lint rules: RST style, resource file validation, redirect rule validation
- **`locale/`** — Translation files (.pot templates in `sources/`, .po files per language)
- **`redirects/`** — URL redirect mappings
- **`conf.py`** — Sphinx config: registers all custom extensions, sets version (`17.0`), configures multi-language/multi-version builds

## Custom RST Directives

These Odoo-specific directives are valid and supported by the custom extensions:

- `.. cards::` / `.. card::` — Bootstrap card layout
- `.. tabs::` / `.. tab::` / `.. group-tab::` / `.. code-tab::` — Tabbed content
- `.. example::` / `.. exercise::` — Custom admonitions
- `.. spoiler::` — Collapsible content
- `.. youtube::` / `.. vimeo::` — Embedded video

## Autodoc (Developer Docs)

API reference in `content/developer/` can auto-generate from Python docstrings when the Odoo source tree is available at `odoo/` (git-ignored). Without it, the existing RST content is used as-is.

## Python Version

Requires Python 3.6–3.8. Dependencies: `pip install -r requirements.txt`
