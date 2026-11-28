# GitHub Actions iPad build

The workflow is [`.github/workflows/ipad-build.yml`](../.github/workflows/ipad-build.yml).
It runs on a GitHub-hosted `macos-15` runner, installs the Flutter revision in
`.flutter-version`, downloads the pinned MDK SDK, builds the iOS app, and
uploads IPA artifacts.

## Unsigned build

Run **Actions -> Build iPad app -> Run workflow** with `sign_ipa` left off.

No repository secrets are needed. The artifact
`BiliSail-iPad-unsigned` contains:

- `BiliSail-<version>-unsigned.ipa`
- its SHA-256 file

An unsigned IPA cannot be installed directly on an iPad. Use Sideloadly,
AltStore or your usual local signing flow to sign it with your own Apple ID /
certificate.

## Signed build

Turn on `sign_ipa` in the workflow dispatch form. Add these repository secrets
under **Settings -> Secrets and variables -> Actions**:

| Secret | Required | Meaning |
| --- | --- | --- |
| `IOS_CERTIFICATE_P12_BASE64` | yes | Base64 of the `.p12` signing certificate |
| `IOS_CERTIFICATE_PASSWORD` | yes | Password for that `.p12` |
| `IOS_PROVISIONING_PROFILE_BASE64` | yes | Base64 of the `.mobileprovision` |
| `IOS_SIGNING_IDENTITY` | no | Exact codesign identity if the keychain has more than one |

Base64 examples on macOS:

```bash
base64 -i certificate.p12 | pbcopy
base64 -i profile.mobileprovision | pbcopy
```

On Linux:

```bash
base64 -w0 certificate.p12
base64 -w0 profile.mobileprovision
```

The provisioning profile must:

- use the same bundle identifier as the app, currently `dev.bilisail.bilisail`;
- contain the iPad UDID for a development/ad-hoc install;
- match the certificate and its development/distribution type.

For a free Apple ID, the development profile normally expires after 7 days and
must be renewed. A paid Apple Developer account gives longer-lived profiles and
distribution options. This workflow performs a local codesign; it does not
upload to App Store Connect or notarize.

The signed artifact is `BiliSail-iPad-signed`, containing the signed `.ipa` and
its SHA-256 file. The unsigned build remains available in the same run.

## Useful inputs

- `flutter_revision`: override the revision in `.flutter-version` for a test.
- `mdk_base_url`: mirror for the pinned `mdk-sdk-apple.tar.xz`; the default is
  `ghfast.top`. If the mirror fails, the workflow retries the official GitHub
  release URL.
- `xcode_version`: preferred Xcode name; the latest available `Xcode_*.app`
  is used if that exact version is not installed.

The runner still uses `flutter pub get` without `--enforce-lockfile` because
the checked-in lockfile predates the iPad-only FVP dependency set. Regenerate
and commit `pubspec.lock` on macOS after the first successful build.
