# Signed mobile releases

The default Duvi mobile distribution channels are a signed Android APK on
GitHub Releases and an App Store distribution build on TestFlight. Keep
private keys, profiles, IPA files and export logs off GitHub. CI artifacts
are unsigned inputs. Never offer those mobile files as installers.

## Prepare

- Use the release Mac with Xcode, a signed-in Apple Developer account,
  Flutter from CI, Pillow, and Android SDK build tools. Verify the bundle
  ID and application ID are both `ai.duvi.app`.
- Check the highest build actually uploaded in App Store Connect and the
  last distributed APK version code. Use a higher integer for both.
  Xcode may have renumbered an earlier archive during upload.
- Run `./scripts/verify.sh`, merge the reviewed change through a green PR,
  and tag the merged commit. Match staged sources to that commit. Use only
  the intended public client configuration. The default build is offline
  with direct BYOK access.

## Android

1. Build with `./scripts/build-release.sh --target android --version VERSION
   --build-number BUILD` or take the matching tag artifact and check its
   digest. Check package name, version code, Internet permission and ABIs
   with `aapt dump badging`.
2. On the release Mac, use the existing Duvi upload keystore under
   `~/Library/Application Support/Duvi/signing`. Pipe the password from
   Keychain service `Duvi-Android-Upload`, account `ai.duvi.app`, directly
   to `apksigner sign --ks-pass stdin --ks "$KEYSTORE" --out "$APK" "$INPUT"`.
   Keep shell tracing off. Never generate a replacement for an upgrade.
3. Run `apksigner verify --verbose --print-certs` and `zipalign -c -P 16 4`.
   Check v2 and v3 and compare the signer SHA-256 with the preceding APK.
   On an isolated emulator, test an upgrade with `adb install -r`, a clean
   install, cold launch, a visible learning plan, and the crash buffer.
4. Publish the signed APK with SHA256SUMS.txt. Verify the public URL, byte
   size and GitHub digest against the local signed file.

## iOS

1. Check `security find-identity -v -p codesigning` and the expiration and
   app ID of the Duvi iOS App Store profile. Use an isolated Flutter stage,
   locked dependencies and the same runner configuration and icons as
   `scripts/build_release.py`. Require Pillow for opaque iOS icons.
2. Set the Runner target to manual signing with Apple Distribution and
   the matching team and profile. Use `flutter build ipa --release` with
   app-store-connect export options, a profile mapping for the bundle ID,
   and `manageAppVersionAndBuildNumber=false`. Retain the archive and
   symbols in Xcode Archives. Verify the app with
   `codesign --verify --deep --strict` and inspect its embedded version.
3. Use `xcodebuild -exportArchive` with that archive, the same export options
   with destination upload, an export directory and `-allowProvisioningUpdates`.
   Require the final upload receipt. A progress meter at 100% is insufficient.
4. Check [Duvi TestFlight](https://appstoreconnect.apple.com/apps/6846919033/testflight/ios)
   for processing, compliance questions and the intended existing groups.
   Confirm internal availability or submit for external beta review as needed.
   Record build, group and actual status. Only report distribution when the
   build is available to testers. Public App Store release is separate.
