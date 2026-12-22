# SyntaxHighlightKit maintenance

These instructions apply to this repository. Paths are relative to its root.

## Library boundaries

- Keep the SwiftPM product self-contained. Node.js, npm, Python, XcodeGen and comparison engines belong to development tools and benchmarks.
- Keep UIKit code behind `canImport(UIKit)`. Preserve the Foundation token API on macOS.
- Accept language names and aliases as strings so Markdown fences can carry arbitrary identifiers. Preserve both typed palettes and existing string theme names.
- Keep UTF-16 offsets relative to the input. Preserve the original text, nested scope ordering and strict-mode behavior. For streaming changes, test chunk boundaries, finalization, session reuse and full-scan fallback.

## Generated files and tests

- Change grammar generation in `Tools/`, then regenerate the affected resources. Keep theme data and its notices in sync. Review upstream version changes separately from palette changes.
- Follow [the tools guide](Tools/README.md) for generation and verification. Use Release builds for comparisons. State which tests ran and which required fixtures or a simulator.
- Benchmark reports describe the builds that produced their data. Preserve raw samples and labels when editing a report. Identify the device, compiler, grammar and theme configuration for new measurements.
- Keep installation and usage in the public READMEs. Update both languages for API changes. Keep script arguments and setup in the tools or benchmark guides.
- Exclude credentials, personal paths, signing details, device identifiers and generated build directories from commits. Do not add GitHub Actions workflows without an explicit request.
