#pragma once
#import <Foundation/Foundation.h>
#include <cstdint>
#include <string>
#include <vector>

// Native C++/CommonCrypto port of EthanArbuckle/fairplay-decrypt (GPL-3.0, see docs/licenses/fairplay-decrypt.txt).
// Supports FairPlay v3 & v5 SUPF and 440/448-byte SINF priv records using a
// 16-byte reusable account credential.

// Decrypts a single arm64 (thin or FAT) Mach-O binary buffer in memory.
// Returns true on success (setting outPages to decrypted 4KB pages, 0 if already plaintext).
bool encore_fairplay_decrypt_binary(
    const uint8_t *source, size_t sourceLen,
    const uint8_t *sinf, size_t sinfLen,
    const uint8_t *supf, size_t supfLen,
    const uint8_t credential[16],
    std::vector<uint8_t> &outPlain,
    int &outPages,
    std::string &outError);

// Decrypts all encrypted arm64 binaries inside an extracted/staged .app bundle
// using its SC_Info/*.v5.supf / *.supf and *.sinf files.
// Always writes atomically via temp file + rename so cloned/hardlinked originals are untouched.
// outError is __strong, not __autoreleasing: errors are written inside the per-binary @autoreleasepool, and an
// autoreleased string would be freed before the caller could retain it (this crashed encore-patch on Gmail).
bool encore_fairplay_decrypt_bundle(
    NSString *bundlePath,
    NSData *credential,
    int *outBinaries,
    int *outPages,
    NSString *__strong *outError);

// Read-only preflight for a saved 16-byte credential: tries to derive the working key from the bundle's main app
// SINF (bundlePath/SC_Info/<app-stem>.sinf or .v4.sinf) without copying or decrypting the app. Extension SC_Info
// directories are never consulted. This is for deciding whether copying the app for a credential is worthwhile.
// 1: credential decodes the bundle's main SINF; 0: main SINF found but credential does not decode it;
// -1: no readable main SINF (caller should not use this as a mismatch).
// Missing/nil bundlePath, a non-.app/unreadable bundle, an absent/empty/unreadable main SINF and a malformed or
// unsupported SINF (unknown atom/priv format, AES failure) all return -1. Once the main SINF is readable, a nil or
// non-16-byte credential returns 0, as does a SINF whose priv record does not decode with the credential.
int encore_fairplay_main_credential_state(NSString *bundlePath, NSData *credential);

// Extracts an .ipa into a temporary directory, decrypts Payload/*.app offline,
// and writes the decrypted IPA to outIpaPath via encore_write_ipa.
bool encore_fairplay_decrypt_ipa(
    NSString *inIpaPath,
    NSString *outIpaPath,
    NSString *workDir,
    NSData *credential,
    int *outBinaries,
    int *outPages,
    NSString *__strong *outError);
