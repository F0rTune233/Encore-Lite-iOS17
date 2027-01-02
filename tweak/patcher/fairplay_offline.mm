// Native C++/CommonCrypto port of EthanArbuckle/fairplay-decrypt (GPL-3.0, see docs/licenses/fairplay-decrypt.txt).
// Offline FairPlay App Store IPA & .app bundle decryption supporting v3 and v5 SUPF.
#import "fairplay_offline.h"
#include "bytes.h"
#include "ipa.h"

#include <CommonCrypto/CommonCryptor.h>
#include <CommonCrypto/CommonDigest.h>
#include <cerrno>
#include <fcntl.h>
#include <sys/mount.h>
#include <sys/stat.h>
#include <unistd.h>
#include <zlib.h>

#include <algorithm>
#include <cstring>
#include <exception>
#include <map>
#include <set>
#include <string>
#include <vector>

namespace {

static constexpr uint32_t kArm64 = 0x0100000Cu;
static constexpr uint32_t kPageSize = 4096u;

static inline uint16_t rd_le16(const uint8_t *p) {
    return (uint16_t)p[0] | ((uint16_t)p[1] << 8);
}
static inline uint32_t rd_le32(const uint8_t *p) {
    return (uint32_t)p[0] | ((uint32_t)p[1] << 8) | ((uint32_t)p[2] << 16) | ((uint32_t)p[3] << 24);
}
static inline uint64_t rd_le64(const uint8_t *p) {
    return (uint64_t)rd_le32(p) | ((uint64_t)rd_le32(p + 4) << 32);
}
static inline uint16_t rd_be16(const uint8_t *p) {
    return ((uint16_t)p[0] << 8) | (uint16_t)p[1];
}
static inline uint32_t rd_be32(const uint8_t *p) {
    return ((uint32_t)p[0] << 24) | ((uint32_t)p[1] << 16) | ((uint32_t)p[2] << 8) | (uint32_t)p[3];
}
static inline uint64_t rd_be64(const uint8_t *p) {
    return ((uint64_t)rd_be32(p) << 32) | (uint64_t)rd_be32(p + 4);
}
static inline void wr_be16(uint8_t *p, uint16_t v) {
    p[0] = (uint8_t)(v >> 8);
    p[1] = (uint8_t)(v & 0xFFu);
}
static inline void wr_be64(uint8_t *p, uint64_t v) {
    for (int i = 7; i >= 0; --i) { p[i] = (uint8_t)(v & 0xFFu); v >>= 8; }
}
static inline void wr_le32(uint8_t *p, uint32_t v) {
    p[0] = (uint8_t)(v & 0xFFu);
    p[1] = (uint8_t)((v >> 8) & 0xFFu);
    p[2] = (uint8_t)((v >> 16) & 0xFFu);
    p[3] = (uint8_t)((v >> 24) & 0xFFu);
}

struct MachoEncInfo {
    uint64_t base;
    uint32_t cryptoff;
    uint32_t cryptsize;
    uint64_t cryptid_offset;
    uint32_t subtype;
};

static bool parse_arm64_slice(const uint8_t *data, size_t len, uint64_t base, uint64_t sliceSize,
                              uint32_t subtype, std::vector<MachoEncInfo> &out, std::string &err) {
    if (base > len || sliceSize > len - base || sliceSize < 32) {
        err = "arm64 slice exceeds file";
        return false;
    }
    uint32_t magic = rd_le32(data + base);
    uint32_t cpu = rd_le32(data + base + 4);
    uint32_t ncmds = rd_le32(data + base + 16);
    uint32_t sizeofcmds = rd_le32(data + base + 20);
    if (magic != 0xFEEDFACFu || cpu != kArm64 || ncmds > 1000) {
        err = "invalid arm64 Mach-O header";
        return false;
    }
    uint64_t pos = base + 32;
    uint64_t end = pos + sizeofcmds;
    if (end > base + sliceSize) {
        err = "load commands exceed arm64 slice";
        return false;
    }
    std::vector<MachoEncInfo> found;
    for (uint32_t i = 0; i < ncmds; ++i) {
        if (pos + 8 > end) { err = "truncated load command"; return false; }
        uint32_t cmd = rd_le32(data + pos);
        uint32_t cmdsize = rd_le32(data + pos + 4);
        if (cmdsize < 8 || pos + cmdsize > end) { err = "invalid load command"; return false; }
        if (cmd == 0x2Cu) { // LC_ENCRYPTION_INFO_64
            if (cmdsize < 24) { err = "short encryption info command"; return false; }
            uint32_t cryptoff = rd_le32(data + pos + 8);
            uint32_t cryptsize = rd_le32(data + pos + 12);
            uint32_t cryptid = rd_le32(data + pos + 16);
            if (cryptid != 0) {
                if (cryptid != 1 || cryptsize == 0 || (cryptsize % kPageSize) != 0) {
                    err = "unsupported cryptid/size";
                    return false;
                }
                if ((uint64_t)cryptoff + cryptsize > sliceSize || (pos + 16) >= base + cryptoff) {
                    err = "invalid encrypted region bounds";
                    return false;
                }
                found.push_back({base, cryptoff, cryptsize, pos + 16, subtype});
            }
        }
        pos += cmdsize;
    }
    if (pos != end) { err = "load command sizes mismatch"; return false; }
    if (found.size() > 1) { err = "multiple encryption commands"; return false; }
    if (found.size() == 1) out.push_back(found[0]);
    return true;
}

static bool arm64_encryption_infos(const uint8_t *data, size_t len,
                                   std::vector<MachoEncInfo> &out, std::string &err) {
    if (len < 32) { err = "file too small"; return false; }
    uint32_t beMagic = rd_be32(data);
    uint32_t leMagic = rd_le32(data);
    struct SliceSpec { uint64_t base, size; uint32_t subtype; };
    std::vector<SliceSpec> slices;
    if (beMagic == 0xCAFEBABEu) {
        uint32_t count = rd_be32(data + 4);
        if (count == 0 || count > 16 || 8 + (size_t)count * 20 > len) {
            err = "invalid FAT32 header";
            return false;
        }
        for (uint32_t i = 0; i < count; ++i) {
            const uint8_t *e = data + 8 + (size_t)i * 20;
            uint32_t cpu = rd_be32(e), sub = rd_be32(e + 4), off = rd_be32(e + 8), sz = rd_be32(e + 12);
            if (cpu == kArm64) slices.push_back({off, sz, sub});
        }
    } else if (beMagic == 0xCAFEBABFu) {
        uint32_t count = rd_be32(data + 4);
        if (count == 0 || count > 16 || 8 + (size_t)count * 32 > len) {
            err = "invalid FAT64 header";
            return false;
        }
        for (uint32_t i = 0; i < count; ++i) {
            const uint8_t *e = data + 8 + (size_t)i * 32;
            uint32_t cpu = rd_be32(e), sub = rd_be32(e + 4);
            uint64_t off = rd_be64(e + 8), sz = rd_be64(e + 16);
            if (cpu == kArm64) slices.push_back({off, sz, sub});
        }
    } else if (leMagic == 0xFEEDFACFu) {
        slices.push_back({0, len, rd_le32(data + 8)});
    } else {
        err = "not an arm64 Mach-O";
        return false;
    }
    if (slices.empty()) { err = "no arm64 slices"; return false; }
    for (const auto &s : slices) {
        if (!parse_arm64_slice(data, len, s.base, s.size, s.subtype, out, err)) return false;
    }
    return true;
}

struct AtomSpan { const uint8_t *ptr; size_t len; };

// derive_work16 uses this exact error only after AES succeeded and the decrypted record did not carry the expected
// "itun", "key " and "iviv" markers; the credential preflight below relies on it to tell a credential mismatch from
// a SINF it cannot parse. Keep both uses in sync through this constant.
static const char kFairplayCredentialMismatchError[] = "credential does not match this app's Apple ID";

static bool find_child_atom(const uint8_t *data, size_t start, size_t end,
                            const char tag[4], AtomSpan &out, std::string &err) {
    size_t off = start;
    int hits = 0;
    while (off < end) {
        if (off + 8 > end) { err = "truncated SINF atom"; return false; }
        uint32_t sz = rd_be32(data + off);
        if (sz < 8 || off + sz > end) { err = "invalid SINF atom size"; return false; }
        if (std::memcmp(data + off + 4, tag, 4) == 0) {
            out = {data + off + 8, (size_t)sz - 8};
            hits++;
        }
        off += sz;
    }
    if (hits != 1) { err = std::string("expected one SINF atom: ") + std::string(tag, 4); return false; }
    return true;
}

static bool derive_work16(const uint8_t credential[16], const uint8_t *sinf, size_t sinfLen,
                          uint8_t outWork[16], std::string &err) {
    AtomSpan root{}, schi{}, name{}, iviv{}, priv{};
    if (!find_child_atom(sinf, 0, sinfLen, "sinf", root, err)) return false;
    if (!find_child_atom(root.ptr, 0, root.len, "schi", schi, err)) return false;
    if (!find_child_atom(schi.ptr, 0, schi.len, "name", name, err)) return false;
    if (!find_child_atom(schi.ptr, 0, schi.len, "iviv", iviv, err)) return false;
    if (!find_child_atom(schi.ptr, 0, schi.len, "priv", priv, err)) return false;

    if (iviv.len != 16) { err = "invalid SINF iviv length"; return false; }
    size_t privLen = priv.len;
    if (privLen == 440) {
        for (size_t i = 432; i < 440; ++i) {
            if (priv.ptr[i] != 0) { err = "invalid SINF 440-byte priv trailer"; return false; }
        }
        privLen = 432;
    } else if (privLen != 448) {
        err = "unsupported SINF priv length";
        return false;
    }

    // name up to first NUL
    size_t nameLen = 0;
    while (nameLen < name.len && name.ptr[nameLen] != 0) nameLen++;

    uint8_t iv[CC_MD5_DIGEST_LENGTH];
    CC_MD5_CTX md5;
#pragma clang diagnostic push
#pragma clang diagnostic ignored "-Wdeprecated-declarations"
    CC_MD5_Init(&md5);
    CC_MD5_Update(&md5, name.ptr, (CC_LONG)nameLen);
    CC_MD5_Update(&md5, iviv.ptr, 16);
    CC_MD5_Final(iv, &md5);
#pragma clang diagnostic pop

    uint8_t key[16];
    for (int i = 0; i < 16; ++i) key[i] = credential[i] ^ 0x30u;

    uint8_t clear[448];
    size_t outMoved = 0;
    CCCryptorStatus st = CCCrypt(
        kCCDecrypt, kCCAlgorithmAES128, 0 /* CBC, no padding */,
        key, 16, iv, priv.ptr, privLen, clear, sizeof(clear), &outMoved);
    if (st != kCCSuccess || outMoved != privLen) {
        err = "AES-CBC decrypt of SINF priv failed";
        return false;
    }
    if (std::memcmp(clear, "itun", 4) != 0 ||
        std::memcmp(clear + 20, "key ", 4) != 0 ||
        std::memcmp(clear + 44, "iviv", 4) != 0) {
        err = kFairplayCredentialMismatchError;
        return false;
    }
    std::memcpy(outWork, clear + 24, 16);
    return true;
}

static bool arm64_supf_record_offset(const uint8_t *supf, size_t supfLen,
                                     uint32_t requiredPages, uint32_t wantedSubtype,
                                     size_t &outOffset, std::string &err) {
    if (supfLen < 12 || (supf[0] != 3 && supf[0] != 5) ||
        (std::memcmp(supf + 1, "507", 3) != 0 &&
         std::memcmp(supf + 1, "510", 3) != 0 &&
         std::memcmp(supf + 1, "612", 3) != 0)) {
        err = "unsupported SUPF format";
        return false;
    }
    size_t headerSize = (supf[0] == 3) ? 32 : 12;
    uint32_t count = rd_be32(supf + 8);
    if (count == 0 || count > 16) { err = "invalid SUPF arch count"; return false; }
    size_t pos = 12;
    for (uint32_t i = 0; i < count; ++i) {
        if (pos + 4 + headerSize > supfLen) { err = "truncated SUPF header"; return false; }
        uint32_t length = rd_be32(supf + pos);
        uint32_t cpu = rd_be32(supf + pos + 4);
        uint32_t subtype = rd_be32(supf + pos + 8);
        if (length < headerSize || pos + 4 + (size_t)length > supfLen) {
            err = "invalid SUPF arch length";
            return false;
        }
        uint32_t pages = rd_be32(supf + pos + headerSize);
        if (cpu == kArm64 && subtype == wantedSubtype) {
            if (pages < requiredPages || (size_t)length < headerSize + (size_t)pages * 32) {
                err = "SUPF arm64 page records incomplete";
                return false;
            }
            outOffset = pos + 4 + headerSize;
            return true;
        }
        pos += (size_t)length + 4;
    }
    err = "arm64 SUPF record missing";
    return false;
}

static void finish_state(const uint16_t state[8], uint16_t out[8]) {
    static const uint8_t kRoundSel[4][4][2] = {
        {{0, 1}, {2, 3}, {4, 5}, {6, 7}},
        {{2, 1}, {0, 3}, {4, 7}, {6, 5}},
        {{2, 0}, {4, 1}, {6, 3}, {7, 5}},
        {{1, 2}, {4, 0}, {7, 3}, {5, 6}},
    };
    static const uint32_t kRoundConst[4] = {0x68547C2Eu, 0x7E05E1DEu, 0xD495038Bu, 0x0AB24ADDu};
    static const uint8_t kFinalSel[4][4] = {
        {0, 1, 2, 3}, {0, 2, 4, 6}, {0, 3, 5, 7}, {4, 5, 6, 7},
    };
    static const uint32_t kFinalConst[4] = {0x5B7198C7u, 0xEB5DE22Cu, 0x0F8AA8FAu, 0xF6E1BB3Fu};

    uint16_t src[8], dst[8];
    std::memcpy(src, state, sizeof(src));

    for (int r = 0; r < 4; ++r) {
        for (int j = 0; j < 4; ++j) {
            uint32_t mixed = (uint32_t)src[kRoundSel[r][j][0]] + (uint32_t)src[kRoundSel[r][j][1]];
            uint64_t sq = (uint64_t)mixed * (uint64_t)mixed;
            uint32_t x = (uint32_t)(sq & 0xFFFFFFFFu) ^ (mixed >> 16) ^ kRoundConst[j];
            dst[2 * j] = (uint16_t)(x & 0xFFFFu);
            dst[2 * j + 1] = (uint16_t)(x >> 16);
        }
        std::memcpy(src, dst, sizeof(src));
    }

    for (int j = 0; j < 4; ++j) {
        uint32_t a = ((uint32_t)src[kFinalSel[j][1]] << 16) | (uint32_t)src[kFinalSel[j][0]];
        uint32_t b = ((uint32_t)src[kFinalSel[j][3]] << 16) | (uint32_t)src[kFinalSel[j][2]];
        uint32_t mixed = a + b; // mod 2^32
        uint64_t sq = (uint64_t)mixed * (uint64_t)mixed;
        uint32_t x = (uint32_t)(sq & 0xFFFFFFFFu) ^ (uint32_t)(sq >> 32) ^ kFinalConst[j];
        dst[2 * j] = (uint16_t)(x & 0xFFFFu);
        dst[2 * j + 1] = (uint16_t)(x >> 16);
    }

    for (int i = 0; i < 8; ++i) out[i] = state[i] ^ dst[i];
}

static bool derive_page_key(CCCryptorRef ecbCryptor, const uint8_t wrapped[16],
                            uint32_t absoluteIndex, uint8_t outKey[16]) {
    uint8_t pageOff[8];
    wr_be64(pageOff, ((uint64_t)absoluteIndex) << 12);

    uint8_t inBlocks[48], encBlocks[48];
    // block 0: wrapped[8..16] || pageOff
    std::memcpy(inBlocks, wrapped + 8, 8);
    std::memcpy(inBlocks + 8, pageOff, 8);
    // block 1: wrapped[0..16]
    std::memcpy(inBlocks + 16, wrapped, 16);
    // block 2: pageOff || wrapped[0..8]
    std::memcpy(inBlocks + 32, pageOff, 8);
    std::memcpy(inBlocks + 40, wrapped, 8);

    size_t moved = 0;
    if (CCCryptorUpdate(ecbCryptor, inBlocks, 48, encBlocks, 48, &moved) != kCCSuccess || moved != 48) {
        return false;
    }

    uint16_t a[8], b[8], c[8], t1[8], t2[8], t3[8];
    for (int i = 0; i < 8; ++i) {
        a[i] = rd_be16(encBlocks + 2 * i);
        b[i] = rd_be16(encBlocks + 16 + 2 * i);
        c[i] = rd_be16(encBlocks + 32 + 2 * i);
    }
    finish_state(a, t1);
    for (int i = 0; i < 8; ++i) t1[i] ^= b[i];
    finish_state(t1, t2);
    for (int i = 0; i < 8; ++i) t2[i] ^= c[i];
    finish_state(t2, t3);

    for (int i = 0; i < 8; ++i) wr_be16(outKey + 2 * i, t3[i]);
    return true;
}

static bool write_atomic_like(NSString *dstPath, const uint8_t *data, size_t len, const struct stat &like) {
    NSString *tmpPath = [dstPath stringByAppendingString:@".fp.tmp"];
    unlink(tmpPath.fileSystemRepresentation);
    int fd = open(tmpPath.fileSystemRepresentation, O_WRONLY | O_CREAT | O_TRUNC | O_CLOEXEC, like.st_mode & 07777);
    if (fd < 0) return false;
    size_t at = 0;
    while (at < len) {
        size_t chunk = std::min<size_t>(len - at, 64u << 20);
        ssize_t n = write(fd, data + at, chunk);
        if (n < 0 && errno == EINTR) continue;
        if (n <= 0) { close(fd); unlink(tmpPath.fileSystemRepresentation); return false; }
        at += (size_t)n;
    }
    (void)fchown(fd, like.st_uid, like.st_gid);
    (void)fchmod(fd, like.st_mode & 07777);
    if (close(fd) != 0) { unlink(tmpPath.fileSystemRepresentation); return false; }
    if (rename(tmpPath.fileSystemRepresentation, dstPath.fileSystemRepresentation) != 0) {
        unlink(tmpPath.fileSystemRepresentation);
        return false;
    }
    return true;
}

static bool zip_safe_relative(NSString *rel) {
    if (!rel.length || [rel hasPrefix:@"/"]) return false;
    for (NSString *part in [rel componentsSeparatedByString:@"/"]) if ([part isEqualToString:@".."]) return false;
    return true;
}

// A symlink target is tiny; inflate or read it into memory and validate its size and CRC.
static bool read_link_target(int fd, uint64_t dataOff, uint64_t compSz, uint64_t uncompSz, uint16_t method,
                             std::vector<uint8_t> &out) {
    if (uncompSz > 4096u) return false;
    out.assign((size_t)uncompSz, 0);
    if (method == 0) {
        return uncompSz == compSz && (!uncompSz || pread(fd, out.data(), (size_t)uncompSz, (off_t)dataOff) == (ssize_t)uncompSz);
    }
    if (method != 8) return false;
    out.clear(); out.reserve((size_t)uncompSz);
    std::vector<uint8_t> in(1 << 16), tmp(1 << 16);
    z_stream zs{}; if (inflateInit2(&zs, -15) != Z_OK) return false;
    uint64_t left = compSz, cur = dataOff; int zrc = Z_OK; bool ok = true;
    while (left > 0 && ok && zrc != Z_STREAM_END) {
        size_t chunk = (size_t)std::min<uint64_t>(left, in.size());
        if (pread(fd, in.data(), chunk, (off_t)cur) != (ssize_t)chunk) { ok = false; break; }
        cur += chunk; left -= chunk; zs.next_in = in.data(); zs.avail_in = (uInt)chunk;
        while (zs.avail_in > 0 && ok) {
            zs.next_out = tmp.data(); zs.avail_out = (uInt)tmp.size();
            zrc = inflate(&zs, Z_NO_FLUSH);
            if (zrc != Z_OK && zrc != Z_STREAM_END && zrc != Z_BUF_ERROR) { ok = false; break; }
            size_t have = tmp.size() - zs.avail_out;
            if (out.size() + have > 4096u) { ok = false; break; }
            out.insert(out.end(), tmp.data(), tmp.data() + have);
            if (zrc == Z_STREAM_END) break;
        }
    }
    inflateEnd(&zs);
    return ok && zrc == Z_STREAM_END && out.size() == uncompSz;
}

// Streaming ZIP extractor using zlib for local IPA decryption (zero external unzip dependency).
static bool extract_ipa_to_dir(NSString *ipaPath, NSString *destDir, NSString *__strong *outError) {
    int fd = open(ipaPath.fileSystemRepresentation, O_RDONLY | O_CLOEXEC);
    if (fd < 0) {
        if (outError) *outError = @"cannot open IPA file";
        return false;
    }
    struct stat st{};
    if (fstat(fd, &st) != 0 || st.st_size < 22) {
        close(fd);
        if (outError) *outError = @"invalid IPA file";
        return false;
    }
    uint64_t fileLen = (uint64_t)st.st_size;
    size_t tailSz = (size_t)std::min<uint64_t>(fileLen, 65536 + 22 + 20);
    std::vector<uint8_t> tail(tailSz);
    if (pread(fd, tail.data(), tailSz, (off_t)(fileLen - tailSz)) != (ssize_t)tailSz) {
        close(fd);
        if (outError) *outError = @"failed to read IPA trailer";
        return false;
    }
    uint64_t cdOffset = 0, cdSize = 0;
    bool foundEOCD = false;
    for (ssize_t i = (ssize_t)tailSz - 22; i >= 0; --i) {
        if (rd_le32(tail.data() + i) != 0x06054b50u) continue;
        if (rd_le16(tail.data() + i + 4) != 0 || rd_le16(tail.data() + i + 6) != 0) continue;   // multi-disk archives are not IPAs
        if (i + 22 + rd_le16(tail.data() + i + 20) != (ssize_t)tailSz) continue;               // a comment ends at the file end
        cdSize = rd_le32(tail.data() + i + 12);
        cdOffset = rd_le32(tail.data() + i + 16);
        if ((cdOffset == 0xFFFFFFFFu || cdSize == 0xFFFFFFFFu) && i >= 20 && rd_le32(tail.data() + i - 20) == 0x07064b50u) {
            uint64_t z64Off = rd_le64(tail.data() + i - 12);
            uint8_t z64[56];
            if (pread(fd, z64, 56, (off_t)z64Off) == 56 && rd_le32(z64) == 0x06064b50u) {
                cdSize = rd_le64(z64 + 40);
                cdOffset = rd_le64(z64 + 48);
            }
        }
        foundEOCD = true;
        break;
    }
    if (!foundEOCD || cdSize == 0 || cdSize > (128u << 20) || cdOffset + cdSize > fileLen) {
        close(fd);
        if (outError) *outError = @"cannot parse IPA ZIP central directory";
        return false;
    }
    std::vector<uint8_t> cd((size_t)cdSize);
    if (pread(fd, cd.data(), (size_t)cdSize, (off_t)cdOffset) != (ssize_t)cdSize) {
        close(fd);
        if (outError) *outError = @"failed to read IPA ZIP central directory";
        return false;
    }

    NSFileManager *fm = NSFileManager.defaultManager;
    std::vector<uint8_t> inBuf(1 << 20), outBuf(1 << 20);
    struct PendingLink { std::string dst; std::string target; };
    std::vector<PendingLink> links;                 // made after all regular files, so nothing can be written through one
    std::set<std::string> seen;
    static constexpr uint64_t kMaxEntry = 8ULL << 30, kMaxTotal = 24ULL << 30;
    uint64_t totalOut = 0;
    size_t at = 0;
    while (at < cd.size()) {
        if (at + 46 > cd.size() || rd_le32(cd.data() + at) != 0x02014b50u) {
            close(fd);
            if (outError) *outError = @"corrupted ZIP central directory";
            return false;
        }
        const uint8_t *e = cd.data() + at;
        uint32_t expectedCrc = rd_le32(e + 16);
        uint16_t method = rd_le16(e + 10);
        uint64_t compSz = rd_le32(e + 20);
        uint64_t uncompSz = rd_le32(e + 24);
        uint16_t nameLen = rd_le16(e + 28);
        uint16_t extraLen = rd_le16(e + 30);
        uint16_t commLen = rd_le16(e + 32);
        uint32_t extAttr = rd_le32(e + 38);
        uint64_t localOff = rd_le32(e + 42);
        size_t next = at + 46 + (size_t)nameLen + extraLen + commLen;
        if (next > cd.size()) {
            close(fd);
            if (outError) *outError = @"corrupted ZIP central directory";
            return false;
        }

        // Parse ZIP64 extra field if needed
        if (compSz == 0xFFFFFFFFu || uncompSz == 0xFFFFFFFFu || localOff == 0xFFFFFFFFu) {
            const uint8_t *ex = e + 46 + nameLen, *exEnd = ex + extraLen;
            while (ex + 4 <= exEnd) {
                uint16_t eid = rd_le16(ex), esz = rd_le16(ex + 2);
                if (ex + 4 + esz > exEnd) break;
                if (eid == 1) {
                    const uint8_t *p = ex + 4, *pe = p + esz;
                    if (uncompSz == 0xFFFFFFFFu && p + 8 <= pe) { uncompSz = rd_le64(p); p += 8; }
                    if (compSz == 0xFFFFFFFFu && p + 8 <= pe) { compSz = rd_le64(p); p += 8; }
                    if (localOff == 0xFFFFFFFFu && p + 8 <= pe) { localOff = rd_le64(p); p += 8; }
                    break;
                }
                ex += 4 + esz;
            }
        }

        at = next;
        NSString *rel = [[NSString alloc] initWithBytes:e + 46 length:nameLen encoding:NSUTF8StringEncoding];
        if (!rel.length) rel = [[NSString alloc] initWithBytes:e + 46 length:nameLen encoding:NSISOLatin1StringEncoding];   // old ZIP tools
        if (!rel.length || !zip_safe_relative(rel)) {
            close(fd);
            if (outError) *outError = @"IPA contains an unsafe file path";
            return false;
        }
        if (!seen.insert(rel.UTF8String).second) {
            close(fd);
            if (outError) *outError = @"IPA contains duplicate file names";
            return false;
        }
        if (uncompSz > kMaxEntry || totalOut > kMaxTotal - uncompSz) {
            close(fd);
            if (outError) *outError = @"extracted IPA exceeds size limit";
            return false;
        }
        totalOut += uncompSz;
        struct statfs fs;
        if (!statfs(destDir.fileSystemRepresentation, &fs) && (unsigned long long)fs.f_bavail * fs.f_bsize < uncompSz + (64ULL << 20)) {
            close(fd);
            if (outError) *outError = @"not enough free space";
            return false;
        }
        NSString *dst = [destDir stringByAppendingPathComponent:rel];
        uint32_t unixMode = (extAttr >> 16) & 0xFFFFu;
        bool isDir = [rel hasSuffix:@"/"] || S_ISDIR(unixMode);
        bool isLink = !isDir && S_ISLNK(unixMode);

        if (isDir) {
            [fm createDirectoryAtPath:dst withIntermediateDirectories:YES attributes:nil error:nil];
            continue;
        }
        [fm createDirectoryAtPath:dst.stringByDeletingLastPathComponent withIntermediateDirectories:YES attributes:nil error:nil];

        uint8_t lhdr[30];
        if (pread(fd, lhdr, 30, (off_t)localOff) != 30 || rd_le32(lhdr) != 0x04034b50u) {
            close(fd);
            if (outError) *outError = @"corrupted ZIP local file header";
            return false;
        }
        uint64_t dataOff = localOff + 30 + rd_le16(lhdr + 26) + rd_le16(lhdr + 28);

        if (isLink) {
            std::vector<uint8_t> target;
            bool ok = read_link_target(fd, dataOff, compSz, uncompSz, method, target);
            uint32_t crc = (uint32_t)crc32(0, target.data(), (uInt)target.size());
            // A link with an absolute target could point anywhere; a relative one is kept as it was (and never followed here).
            if (!ok || target.size() != uncompSz || crc != expectedCrc || target.empty() || target[0] == '/') {
                close(fd);
                if (outError) *outError = [NSString stringWithFormat:@"invalid symlink: %@", rel];
                return false;
            }
            links.push_back({dst.fileSystemRepresentation, std::string((const char *)target.data(), target.size())});
            continue;
        }

        mode_t perm = (unixMode & 0777u) ? (mode_t)(unixMode & 0777u) : 0644;
        int outFd = open(dst.fileSystemRepresentation, O_WRONLY | O_CREAT | O_TRUNC | O_CLOEXEC, perm);
        if (outFd < 0) {
            close(fd);
            if (outError) *outError = [NSString stringWithFormat:@"cannot create extracted file: %@", rel];
            return false;
        }

        bool ok = true;
        uint32_t crc = 0; uint64_t written = 0;
        if (method == 0) {
            if (compSz != uncompSz) ok = false;
            uint64_t left = compSz, cur = dataOff;
            while (left > 0 && ok) {
                size_t chunk = (size_t)std::min<uint64_t>(left, inBuf.size());
                if (pread(fd, inBuf.data(), chunk, (off_t)cur) != (ssize_t)chunk) { ok = false; break; }
                crc = (uint32_t)crc32(crc, inBuf.data(), (uInt)chunk); written += chunk;
                size_t w = 0;
                while (w < chunk) {
                    ssize_t n = write(outFd, inBuf.data() + w, chunk - w);
                    if (n <= 0) { ok = false; break; }
                    w += (size_t)n;
                }
                cur += chunk; left -= chunk;
            }
        } else if (method == 8) {
            z_stream zs{};
            if (inflateInit2(&zs, -15) != Z_OK) { ok = false; }
            else {
                uint64_t left = compSz, cur = dataOff;
                int zrc = Z_OK;
                while (left > 0 && ok && zrc != Z_STREAM_END) {
                    size_t chunk = (size_t)std::min<uint64_t>(left, inBuf.size());
                    if (pread(fd, inBuf.data(), chunk, (off_t)cur) != (ssize_t)chunk) { ok = false; break; }
                    cur += chunk; left -= chunk;
                    zs.next_in = inBuf.data();
                    zs.avail_in = (uInt)chunk;
                    while (zs.avail_in > 0 && ok) {
                        zs.next_out = outBuf.data();
                        zs.avail_out = (uInt)outBuf.size();
                        zrc = inflate(&zs, Z_NO_FLUSH);
                        if (zrc != Z_OK && zrc != Z_STREAM_END && zrc != Z_BUF_ERROR) { ok = false; break; }
                        size_t have = outBuf.size() - zs.avail_out;
                        crc = (uint32_t)crc32(crc, outBuf.data(), (uInt)have); written += have;
                        size_t w = 0;
                        while (w < have) {
                            ssize_t n = write(outFd, outBuf.data() + w, have - w);
                            if (n <= 0) { ok = false; break; }
                            w += (size_t)n;
                        }
                        if (zrc == Z_STREAM_END) break;
                    }
                }
                inflateEnd(&zs);
                if (zrc != Z_STREAM_END) ok = false;
            }
        } else {
            ok = false;
        }
        (void)fchmod(outFd, perm);
        if (close(outFd)) ok = false;
        if (!ok || written != uncompSz || crc != expectedCrc) {
            close(fd);
            if (outError) *outError = [NSString stringWithFormat:@"extraction verification failed: %@", rel];
            return false;
        }
    }
    for (auto &link : links) {
        unlink(link.dst.c_str());
        if (symlink(link.target.c_str(), link.dst.c_str())) {
            close(fd);
            if (outError) *outError = [NSString stringWithFormat:@"cannot create symlink: %s", link.dst.c_str()];
            return false;
        }
    }
    close(fd);
    return true;
}

// An IPA made by a tool that did not store Unix modes has no executable bits. The app, its extensions and its
// frameworks would be packed without them and the installed app would not start; mark every bundle's CFBundleExecutable.
static void ensure_executable_bits(NSString *root) {
    NSFileManager *fm = NSFileManager.defaultManager;
    for (NSString *rel in [fm enumeratorAtPath:root]) @autoreleasepool {
        NSString *ext = rel.pathExtension;
        if (![ext isEqualToString:@"app"] && ![ext isEqualToString:@"appex"] && ![ext isEqualToString:@"framework"]) continue;
        // A symlink anywhere on the way could point out of the extracted folder; such paths are never touched.
        NSString *walk = root; BOOL linked = NO;
        for (NSString *part in [rel componentsSeparatedByString:@"/"]) {
            walk = [walk stringByAppendingPathComponent:part]; struct stat lst;
            if (lstat(walk.fileSystemRepresentation, &lst) || S_ISLNK(lst.st_mode)) { linked = YES; break; }
        }
        if (linked) continue;
        NSString *bundle = [root stringByAppendingPathComponent:rel];
        struct stat bundleStat;
        if (lstat(bundle.fileSystemRepresentation, &bundleStat) || !S_ISDIR(bundleStat.st_mode)) continue;   // never through a link
        NSDictionary *info = [NSDictionary dictionaryWithContentsOfFile:[bundle stringByAppendingPathComponent:@"Info.plist"]];
        NSString *program = [info[@"CFBundleExecutable"] isKindOfClass:NSString.class] ? info[@"CFBundleExecutable"] : nil;
        if (!program.length || [program isEqualToString:@"."] || [program isEqualToString:@".."] || [program containsString:@"/"]) continue;
        NSString *path = [bundle stringByAppendingPathComponent:program]; struct stat st;
        if (!lstat(path.fileSystemRepresentation, &st) && S_ISREG(st.st_mode)) chmod(path.fileSystemRepresentation, st.st_mode | 0755);
    }
}

static bool binary_is_encrypted(NSString *path) {
    NSData *data = [NSData dataWithContentsOfFile:path options:NSDataReadingMappedIfSafe error:nil];
    if (!data.length) return false;
    std::vector<MachoEncInfo> infos; std::string err;
    if (!arm64_encryption_infos((const uint8_t *)data.bytes, data.length, infos, err)) return false;
    return !infos.empty();
}

template <class Buffer>
static bool decrypt_binary_impl(
    const uint8_t *source, size_t sourceLen,
    const uint8_t *sinf, size_t sinfLen,
    const uint8_t *supf, size_t supfLen,
    const uint8_t credential[16],
    Buffer &outPlain,
    int &outPages,
    std::string &outError) {

    outPages = 0;
    std::vector<MachoEncInfo> infos;
    if (!arm64_encryption_infos(source, sourceLen, infos, outError)) return false;
    if (infos.empty()) {
        try {
            outPlain.resize(sourceLen);
        } catch (const std::bad_alloc &) {
            outError = "not enough memory or disk space for binary buffer";
            return false;
        }
        if (sourceLen) std::memcpy(outPlain.data(), source, sourceLen);
        return true;
    }

    uint8_t work[16];
    if (!derive_work16(credential, sinf, sinfLen, work, outError)) return false;

    std::vector<size_t> recordStarts;
    recordStarts.reserve(infos.size());
    for (const auto &info : infos) {
        uint32_t pageCount = info.cryptsize / kPageSize;
        size_t recordStart = 0;
        if (!arm64_supf_record_offset(supf, supfLen, pageCount, info.subtype, recordStart, outError)) {
            return false;
        }
        recordStarts.push_back(recordStart);
    }

    CCCryptorRef ecb = nullptr;
    if (CCCryptorCreate(kCCEncrypt, kCCAlgorithmAES128, kCCOptionECBMode, work, 16, nullptr, &ecb) != kCCSuccess) {
        outError = "failed to create AES-ECB cryptor";
        return false;
    }

    try {
        outPlain.resize(sourceLen);
    } catch (const std::bad_alloc &) {
        CCCryptorRelease(ecb);
        outError = "not enough memory or disk space for decrypted binary";
        return false;
    }
    if (sourceLen) std::memcpy(outPlain.data(), source, sourceLen);
    int totalPages = 0;

    for (size_t idx = 0; idx < infos.size(); ++idx) {
        const auto &info = infos[idx];
        uint32_t pageCount = info.cryptsize / kPageSize;
        size_t recordStart = recordStarts[idx];
        for (uint32_t localPage = 0; localPage < pageCount; ++localPage) {
            size_t recOff = recordStart + (size_t)localPage * 32;
            if (recOff + 32 > supfLen) {
                CCCryptorRelease(ecb);
                outError = "truncated SUPF page record";
                return false;
            }
            const uint8_t *record = supf + recOff;
            uint32_t absIdx = (uint32_t)((info.base + info.cryptoff) / kPageSize) + localPage;
            uint8_t pageKey[16];
            if (!derive_page_key(ecb, record, absIdx, pageKey)) {
                CCCryptorRelease(ecb);
                outError = "page key derivation failed";
                return false;
            }
            size_t start = (size_t)(info.base + info.cryptoff) + (size_t)localPage * kPageSize;
            size_t moved = 0;
            CCCryptorStatus st = CCCrypt(
                kCCDecrypt, kCCAlgorithmAES128, 0 /* CBC no padding */,
                pageKey, 16, record + 16,
                source + start, kPageSize,
                outPlain.data() + start, kPageSize, &moved);
            if (st != kCCSuccess || moved != kPageSize) {
                CCCryptorRelease(ecb);
                outError = "AES-CBC page decrypt failed";
                return false;
            }
        }
        wr_le32(outPlain.data() + info.cryptid_offset, 0);
        totalPages += (int)pageCount;
    }

    CCCryptorRelease(ecb);
    outPages = totalPages;
    return true;
}

} // namespace

bool encore_fairplay_decrypt_binary(
    const uint8_t *source, size_t sourceLen,
    const uint8_t *sinf, size_t sinfLen,
    const uint8_t *supf, size_t supfLen,
    const uint8_t credential[16],
    std::vector<uint8_t> &outPlain,
    int &outPages,
    std::string &outError) {
    return decrypt_binary_impl(source, sourceLen, sinf, sinfLen, supf, supfLen, credential, outPlain, outPages, outError);
}

static NSString *find_enclosing_sinf(NSString *bundleRoot, NSString *subBundle) {
    NSFileManager *fm = NSFileManager.defaultManager;
    NSString *cur = subBundle;
    while (cur.length >= bundleRoot.length) {
        if ([cur.pathExtension isEqualToString:@"app"]) {
            NSString *scInfo = [cur stringByAppendingPathComponent:@"SC_Info"];
            NSArray<NSString *> *items = [fm contentsOfDirectoryAtPath:scInfo error:nil];
            NSMutableArray<NSString *> *sinfs = [NSMutableArray array];
            for (NSString *it in items) {
                if ([it hasSuffix:@".sinf"]) [sinfs addObject:it];
            }
            [sinfs sortUsingSelector:@selector(compare:)];
            if (sinfs.count) {
                NSString *stem = cur.lastPathComponent.stringByDeletingPathExtension;
                for (NSString *suf in @[@".sinf", @".v4.sinf"]) {
                    NSString *pref = [stem stringByAppendingString:suf];
                    if ([sinfs containsObject:pref]) return [scInfo stringByAppendingPathComponent:pref];
                }
                for (NSString *it in sinfs) {
                    if (![it hasSuffix:@".v4.sinf"]) return [scInfo stringByAppendingPathComponent:it];
                }
                return [scInfo stringByAppendingPathComponent:sinfs.firstObject];
            }
        }
        NSString *parent = cur.stringByDeletingLastPathComponent;
        if ([parent isEqualToString:cur]) break;
        cur = parent;
    }
    return nil;
}

int encore_fairplay_main_credential_state(NSString *bundlePath, NSData *credential) {
    // Read-only: only the main app's SINF is read. The app is never copied, its Mach-O files are never opened and no
    // binary is decrypted. Starting find_enclosing_sinf at bundlePath itself (rather than at an extension/framework
    // sub-bundle) and requiring an .app root means only <bundlePath>/SC_Info is ever considered, never an extension's.
    if (!bundlePath.length) return -1;
    NSString *sinfPath = find_enclosing_sinf(bundlePath, bundlePath);
    if (!sinfPath) return -1;
    NSData *sinfData = [NSData dataWithContentsOfFile:sinfPath];
    if (!sinfData.length) return -1;    // missing, empty or unreadable main SINF: do not report a mismatch
    // The main SINF is readable, so anything that cannot decode it gets 0. A nil or non-16-byte credential can never
    // decode it, hence 0 (not the indeterminate -1 used when no readable SINF was found).
    if (!credential || credential.length != 16) return 0;
    uint8_t work[16];
    std::string err;
    if (!derive_work16((const uint8_t *)credential.bytes, (const uint8_t *)sinfData.bytes, (size_t)sinfData.length,
                       work, err)) {
        // Only derive_work16's explicit credential mismatch means the credential itself cannot decode this SINF. A
        // SINF whose atoms/priv record the existing code cannot parse (a new/unknown profile) or an AES engine failure
        // is indeterminate: return -1 so the caller still tries (and does not report a credential mismatch).
        return err == kFairplayCredentialMismatchError ? 0 : -1;
    }
    return 1;
}

bool encore_fairplay_decrypt_bundle(
    NSString *bundlePath,
    NSData *credential,
    int *outBinaries,
    int *outPages,
    NSString *__strong *outError) {

    if (outBinaries) *outBinaries = 0;
    if (outPages) *outPages = 0;
    if (!credential || credential.length != 16) {
        if (outError) *outError = @"invalid 16-byte FairPlay credential";
        return false;
    }
    const uint8_t *credBytes = (const uint8_t *)credential.bytes;

    // Walk bundle and collect all SC_Info/*.supf and *.v5.supf (preferring .v5.supf)
    NSFileManager *fm = NSFileManager.defaultManager;
    NSDirectoryEnumerator<NSString *> *en = [fm enumeratorAtPath:bundlePath];
    std::map<std::string, std::string> supfByKey; // key: "subBundle/SC_Info/stem" -> rel supf path
    for (NSString *rel in en) {
        if ([rel hasPrefix:@"Watch/"] || [rel rangeOfString:@"/Watch/"].location != NSNotFound) continue;
        if ([rel rangeOfString:@"/SC_Info/"].location == NSNotFound && ![rel hasPrefix:@"SC_Info/"]) continue;
        if ([rel hasSuffix:@".v5.supf"]) {
            std::string r = rel.UTF8String;
            std::string key = r.substr(0, r.size() - 8);
            supfByKey[key] = r;
        } else if ([rel hasSuffix:@".supf"]) {
            std::string r = rel.UTF8String;
            std::string key = r.substr(0, r.size() - 5);
            if (supfByKey.find(key) == supfByKey.end()) supfByKey[key] = r;
        }
    }

    int decryptedCount = 0;
    int totalPages = 0;

    for (const auto &kv : supfByKey) @autoreleasepool {
        NSString *relSupf = @(kv.second.c_str());
        NSString *supfFull = [bundlePath stringByAppendingPathComponent:relSupf];
        NSString *scInfoDir = supfFull.stringByDeletingLastPathComponent;
        NSString *subBundle = scInfoDir.stringByDeletingLastPathComponent;
        NSString *fileName = relSupf.lastPathComponent;
        BOOL isV5 = [fileName hasSuffix:@".v5.supf"];
        NSString *stem = isV5
            ? [fileName substringToIndex:fileName.length - 8]
            : [fileName substringToIndex:fileName.length - 5];
        NSString *binaryFull = [subBundle stringByAppendingPathComponent:stem];
        struct stat st{};
        if (lstat(binaryFull.fileSystemRepresentation, &st) != 0 || !S_ISREG(st.st_mode)) {
            if (outError) *outError = [NSString stringWithFormat:@"SUPF lacks its program: %@", stem];
            return false;
        }
        NSData *binData = [NSData dataWithContentsOfFile:binaryFull options:NSDataReadingMappedIfSafe error:nil];
        if (!binData.length) {
            if (outError) *outError = [NSString stringWithFormat:@"cannot read %@", stem];
            return false;
        }
        // A plaintext binary can still have SC_Info beside it (the sample IPAs of already decrypted apps do). Only an
        // arm64 program that says it is encrypted needs a SINF and a SUPF; a non-arm64 one is left as it is.
        std::vector<MachoEncInfo> probe; std::string probeErr;
        if (!arm64_encryption_infos((const uint8_t *)binData.bytes, binData.length, probe, probeErr)) continue;
        if (probe.empty()) continue;

        // Locate matching .sinf
        NSString *sinfFull = [scInfoDir stringByAppendingPathComponent:[stem stringByAppendingString:(isV5 ? @".v4.sinf" : @".sinf")]];
        if (![fm fileExistsAtPath:sinfFull] && isV5) {
            sinfFull = [scInfoDir stringByAppendingPathComponent:[stem stringByAppendingString:@".sinf"]];
        }
        if (![fm fileExistsAtPath:sinfFull]) {
            sinfFull = find_enclosing_sinf(bundlePath, subBundle);
        }
        if (!sinfFull || ![fm fileExistsAtPath:sinfFull]) {
            if (outError) *outError = [NSString stringWithFormat:@"%@: no SINF for this encrypted program", stem];
            return false;
        }

        NSData *sinfData = [NSData dataWithContentsOfFile:sinfFull];
        NSData *supfData = [NSData dataWithContentsOfFile:supfFull];
        if (!sinfData.length || !supfData.length) {
            if (outError) *outError = [NSString stringWithFormat:@"%@: missing or empty SINF/SUPF", stem];
            return false;
        }

        Bytes plain;
        int pages = 0;
        std::string err;
        if (!decrypt_binary_impl(
                (const uint8_t *)binData.bytes, binData.length,
                (const uint8_t *)sinfData.bytes, sinfData.length,
                (const uint8_t *)supfData.bytes, supfData.length,
                credBytes, plain, pages, err)) {
            if (outError) *outError = [NSString stringWithFormat:@"%@: %s", stem, err.c_str()];
            return false;
        }
        if (pages > 0) {
            if (!write_atomic_like(binaryFull, plain.data(), plain.size(), st)) {
                if (outError) *outError = [NSString stringWithFormat:@"cannot write decrypted %@", stem];
                return false;
            }
            decryptedCount++;
            totalPages += pages;
        }
    }

    if (outBinaries) *outBinaries = decryptedCount;
    if (outPages) *outPages = totalPages;
    return true;
}

bool encore_fairplay_decrypt_ipa(
    NSString *inIpaPath,
    NSString *outIpaPath,
    NSString *workDir,
    NSData *credential,
    int *outBinaries,
    int *outPages,
    NSString *__strong *outError) {

    if (!outIpaPath.length || !access(outIpaPath.fileSystemRepresentation, F_OK)) {
        if (outError) *outError = @"the output IPA already exists";
        return false;
    }
    NSFileManager *fm = NSFileManager.defaultManager;
    NSString *extractDir = [workDir stringByAppendingPathComponent:@"ipa-extract"];
    // Written beside the destination and renamed on success, so a failed run leaves no partial IPA behind.
    NSString *tempOut = [outIpaPath stringByAppendingFormat:@".%d.partial", getpid()];
    unlink(tempOut.fileSystemRepresentation);
    [fm removeItemAtPath:extractDir error:nil];
    if (![fm createDirectoryAtPath:extractDir withIntermediateDirectories:YES attributes:nil error:nil]) {
        if (outError) *outError = @"cannot create temporary extraction directory";
        return false;
    }
    if (!extract_ipa_to_dir(inIpaPath, extractDir, outError)) {
        [fm removeItemAtPath:extractDir error:nil];
        unlink(tempOut.fileSystemRepresentation);
        return false;
    }
    NSString *payload = [extractDir stringByAppendingPathComponent:@"Payload"];
    NSString *appPath = nil;
    for (NSString *n in [fm contentsOfDirectoryAtPath:payload error:nil]) {
        if ([n.pathExtension isEqualToString:@"app"]) {
            appPath = [payload stringByAppendingPathComponent:n];
            break;
        }
    }
    if (!appPath) {
        [fm removeItemAtPath:extractDir error:nil];
        if (outError) *outError = @"Payload/*.app not found in IPA";
        return false;
    }
    ensure_executable_bits(payload);
    int bins = 0, pages = 0;
    if (!encore_fairplay_decrypt_bundle(appPath, credential, &bins, &pages, outError)) {
        [fm removeItemAtPath:extractDir error:nil];
        unlink(tempOut.fileSystemRepresentation);
        return false;
    }
    // A bundle with no usable SUPF/SINF would otherwise be packed and reported as success while still encrypted.
    NSDictionary *info = [NSDictionary dictionaryWithContentsOfFile:[appPath stringByAppendingPathComponent:@"Info.plist"]];
    NSString *program = [info[@"CFBundleExecutable"] isKindOfClass:NSString.class] ? info[@"CFBundleExecutable"] : nil;
    if (!program.length || [program isEqualToString:@"."] || [program isEqualToString:@".."] || [program containsString:@"/"]
        || binary_is_encrypted([appPath stringByAppendingPathComponent:program])) {
        [fm removeItemAtPath:extractDir error:nil];
        unlink(tempOut.fileSystemRepresentation);
        if (outError) *outError = @"main executable is still encrypted (credential mismatch or missing SUPF/SINF)";
        return false;
    }
    try {
        // Everything that was in the archive: Payload/, iTunesMetadata.plist, SwiftSupport/ and so on.
        encore_write_ipa_tree(extractDir.fileSystemRepresentation, tempOut.fileSystemRepresentation);
    } catch (const std::exception &e) {
        [fm removeItemAtPath:extractDir error:nil];
        unlink(tempOut.fileSystemRepresentation);
        if (outError) *outError = @(e.what());
        return false;
    }
    [fm removeItemAtPath:extractDir error:nil];
    if (rename(tempOut.fileSystemRepresentation, outIpaPath.fileSystemRepresentation)) {
        int code = errno; unlink(tempOut.fileSystemRepresentation);
        if (outError) *outError = [NSString stringWithFormat:@"cannot keep the IPA: %s", strerror(code)];
        return false;
    }
    if (outBinaries) *outBinaries = bins;
    if (outPages) *outPages = pages;
    return true;
}
