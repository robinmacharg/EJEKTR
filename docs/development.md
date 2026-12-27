# Building, testing and releasing

You need Xcode and [XcodeGen](https://github.com/yonaskolb/XcodeGen) (`brew install xcodegen`). The Xcode project is
generated from `project.yml` and isn't checked in.

## Build

```sh
xcodegen generate
xcodebuild -project EJEKTR.xcodeproj -scheme EJEKTR -configuration Release -derivedDataPath build build
cp -R build/Build/Products/Release/EJEKTR.app /Applications/
open /Applications/EJEKTR.app
```

To work on it in Xcode, open `EJEKTR.xcodeproj` after generating it.

### Signing

Builds are ad-hoc signed by default. macOS treats each one as a new app, so it asks again for permission to control
other apps. To avoid that, create `Config/Signing.local.xcconfig`, which Git ignores:

```
CODE_SIGN_IDENTITY = Apple Development
DEVELOPMENT_TEAM = XXXXXXXXXX
```

## Test

```sh
cd Core
swift test --parallel
```

- `EjektrCoreTests` covers the logic and touches nothing outside itself.
- `EjektrIntegrationTests` creates small temporary disk images and keeps them busy with a helper program,
  `EjektrFixture`. It then checks finding, closing and ejecting. Disk images may appear briefly in Finder.

The tests never ask for permission, so they don't cover sending the save request from EJEKTR to a different app. Check
that by hand: open a document from an external disk, edit it, and click **Save & Close**.

## App icon

The icon is drawn in code. Edit `tools/make-icon.swift`, then run:

```sh
swift tools/make-icon.swift
```

## Release

1. Set `MARKETING_VERSION` in `project.yml`, and commit.
2. Run `tools/make-release.sh`. It writes a universal build and its checksum to `build/release`.
3. Publish it, replacing `x.y.z`:

   ```sh
   gh release create vx.y.z build/release/EJEKTR-x.y.z.zip build/release/EJEKTR-x.y.z.zip.sha256 --title "EJEKTR x.y.z"
   ```

Release builds are ad-hoc signed and not notarized, which is why the README explains how to get past the macOS warning.
Notarizing needs a Developer ID certificate.
