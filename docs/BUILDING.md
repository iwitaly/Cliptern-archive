# Building Cliptern

To install the public release, follow the [installation guide](../README.md#install). These instructions are for people who want to build from source or update an existing personally signed copy.

## Get the source

Use a Mac with Xcode 27.3 or later. For a new checkout, run

```sh
git clone https://github.com/iwitaly/Cliptern.git
cd Cliptern
```

If you already have a checkout of Maccy Extended, keep that directory. Run these commands from the checkout on the `master` branch to update the remote and pull the latest changes.

```sh
git remote set-url origin https://github.com/iwitaly/Cliptern.git
git pull --ff-only origin master
```

The Xcode project is still `Maccy.xcodeproj` and the scheme is `Maccy`. The product is **Cliptern.app**. The bundle identifier and installation directory have stayed the same since Maccy Extended so existing users keep their local history and preferences.

## Sign and update in place

Create an **Apple Development** certificate in Xcode if you don't already have one. To check which certificate the installer will use, run this command from the repository root. It does not sign, build or launch anything.

```sh
./build-local.sh --check-signing
```

For the first signed build, the installer can select a single valid Apple Development certificate automatically. If you have several, run `security find-identity -v -p codesigning` and put the **40-character fingerprint** of the one you want in `~/Downloads/MaccyExtended/Signing.local`. This local file is ignored by Git. Keep your private key in Keychain.

To build and install, run the following command.

```sh
./build-local.sh
```

The script migrates `Maccy Extended.app` to `~/Downloads/MaccyExtended/Cliptern.app` in place, launches it and checks that exactly one instance is running from that path. Use this script for updates. The first switch from ad hoc signing may prompt you to grant paste access again.

Later builds reuse the installed app's signing certificate. Before quitting the running app, the installer verifies that the update satisfies the previous version's [designated requirement](https://developer.apple.com/documentation/technotes/tn3127-inside-code-signing-requirements). If the certificate is missing, the installer stops without falling back to ad hoc signing. To try a renewed certificate, run `MACCY_SIGNING_IDENTITY=<fingerprint> ./build-local.sh` with its actual fingerprint. The update must still pass the same verification.

## Test keyboard shortcuts

Run the isolated shortcut and formatting tests without starting the app.

```sh
test_dir="$(mktemp -d)"
swiftc Maccy/ShelfCommands.swift Tests/ShelfCommandsTests.swift -o "$test_dir/test-shelf"
"$test_dir/test-shelf"
```

## Package a disk image

Run `./scripts/package-dmg.sh` or start [Test and package Cliptern](../.github/workflows/package.yml) manually in GitHub Actions. The script builds a universal app without using your personal signing identity, creates the disk image, verifies the mounted app and writes a SHA-256 file alongside it in `artifacts/`.
