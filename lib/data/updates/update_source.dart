// Where this app asks whether there is a newer version.
//
// Each release made by .github/workflows/android-release.yml carries latest.json and latest.json.sig
// next to its APKs. GitHub always serves the newest release's files at the address below, so
// installed copies follow every new release without being told where it is. The address can be
// public: nothing in latest.json is believed unless the release key signed it
// (update_signature.dart), and no APK is used unless its SHA-256 matches the signed file.

/// The repository the releases are published in (it must be public: the app has no sign-in).
const releaseRepository = 'didi-build/dijo-theater';

/// Where the signed `latest.json` is asked for, in order. Its signature sits next to it, at the
/// same address plus ".sig".
const updateListAddresses = <String>['https://github.com/$releaseRepository/releases/latest/download/latest.json'];
