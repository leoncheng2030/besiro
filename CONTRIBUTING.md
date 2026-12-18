# Contributing to Besiro

Thanks for helping improve Besiro. The project is in early development, so
focused changes with clear validation are more useful than large speculative
rewrites.

## Before you start

- Open an issue before changing protocol messages, storage keys, signaling
  authentication, native media encoding, or platform application IDs.
- Keep pull requests focused on one problem.
- Never include credentials, private keys, local databases, device UDIDs,
  signing profiles, or private desktop screenshots in issues or commits.

## Development setup

Follow [docs/DEVELOPMENT.md](docs/DEVELOPMENT.md) to install the required
toolchains and run the app or server.

## Code guidelines

- Use `besiro` and `BESIRO_*` for new internal identifiers.
- Keep compatibility with persisted settings, device identity, and legacy
  `RC_*` environment variables when changing storage or configuration.
- Add a migration when changing a persisted key or schema.
- Prefer small, testable state and protocol types over UI-only logic.
- Avoid adding a new dependency when the platform SDK or existing packages
  already provide the required capability.
- Keep public documentation free of machine-specific paths and secrets.

## Validation

Run the checks relevant to your change:

```powershell
$env:WINDOWS_FLUTTER_SDK = 'C:\src\flutter'
Set-Location app
& "$env:WINDOWS_FLUTTER_SDK\bin\dart.bat" format --output=none --set-exit-if-changed lib test
& "$env:WINDOWS_FLUTTER_SDK\bin\flutter.bat" analyze
& "$env:WINDOWS_FLUTTER_SDK\bin\flutter.bat" test
```

For server changes:

```powershell
Set-Location server
.\.venv\Scripts\python.exe -m pytest -q
```

For native Windows media or input changes, rebuild the affected helper:

```powershell
.\app\tool\build_media_engine.ps1
.\app\tool\build_input_focus.ps1
```

Include the commands you ran and any platform limitations in the pull request.
UI changes should include a screenshot on a representative phone or desktop
viewport.

## Security

Do not disclose a vulnerability in a public issue. Follow
[SECURITY.md](SECURITY.md).

## License

By contributing, you agree that your contribution is licensed under the
repository's [MIT License](LICENSE).
