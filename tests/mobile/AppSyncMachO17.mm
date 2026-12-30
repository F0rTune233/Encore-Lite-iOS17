// Host unit tests for AppSync Unified Mach-O cdhash and entitlement parsing.
//
// Compile & run on macOS (Intel or Apple Silicon):
//   xcrun clang -fno-objc-arc -Wall -Werror -Iappsync-ios17-roothide \
//       -c appsync-ios17-roothide/cdhash.m -o /tmp/cdhash.o
//   xcrun clang++ -std=c++17 -Wall -Werror -Iappsync-ios17-roothide \
//       -c appsync-ios17-roothide/dump.cpp -o /tmp/dump.o
//   xcrun clang++ -std=c++17 -ObjC++ -fobjc-arc -Wall -Werror -Iappsync-ios17-roothide \
//       tests/mobile/AppSyncMachO17.mm /tmp/cdhash.o /tmp/dump.o \
//       -framework Foundation -framework CoreFoundation -o /tmp/check-appsync-macho
//   /tmp/check-appsync-macho

#import <Foundation/Foundation.h>
#import <CoreFoundation/CoreFoundation.h>

#include <CommonCrypto/CommonDigest.h>
#include <arpa/inet.h>
#include <mach-o/fat.h>
#include <mach-o/loader.h>
#include <mach/machine.h>
#include <stdint.h>
#include <stdio.h>
#include <string.h>

#include <string>
#include <utility>
#include <vector>

#include "cs_blobs.h"
#include "dump.h"

extern "C" {
typedef uint8_t amfid_cdhash_t[CS_CDHASH_LEN];
bool compute_cdhash(const void *file, size_t size, void *cdhash);
bool compute_cdhash_for_arch(const void *file, size_t size,
                             cpu_type_t hostCpuType, cpu_subtype_t hostCpuSubType,
                             void *cdhash);
bool find_cdhash(const char *path, amfid_cdhash_t *cdhash);
}

#ifndef CPU_SUBTYPE_ARM64_ALL
#define CPU_SUBTYPE_ARM64_ALL ((cpu_subtype_t)0)
#endif
#ifndef CPU_SUBTYPE_ARM64_V8
#define CPU_SUBTYPE_ARM64_V8 ((cpu_subtype_t)1)
#endif
#ifndef CPU_SUBTYPE_ARM64E
#define CPU_SUBTYPE_ARM64E ((cpu_subtype_t)2)
#endif
#ifndef CPU_SUBTYPE_PTRAUTH_ABI
#define CPU_SUBTYPE_PTRAUTH_ABI ((cpu_subtype_t)0x80000000U)
#endif
#ifndef CPU_SUBTYPE_ARM_V7
#define CPU_SUBTYPE_ARM_V7 ((cpu_subtype_t)9)
#endif

namespace {

constexpr uint32_t kSlotDerEntitlements = 7U;
constexpr uint32_t kMagicDerEntitlements = 0xfade7172U;

static int gFailures = 0;

static void check(bool ok, const char *what) {
	if (!ok) {
		gFailures++;
		printf("FAIL  %s\n", what);
	} else {
		printf("ok    %s\n", what);
	}
}

static void appendBytes(std::vector<uint8_t> &buf, const void *data, size_t len) {
	const uint8_t *p = static_cast<const uint8_t *>(data);
	buf.insert(buf.end(), p, p + len);
}

static void appendBE32(std::vector<uint8_t> &buf, uint32_t v) {
	uint32_t be = htonl(v);
	appendBytes(buf, &be, sizeof(be));
}

static std::vector<uint8_t> computeExpectedCdHash(const std::vector<uint8_t> &cdBlob, uint8_t hashType) {
	std::vector<uint8_t> out(CS_CDHASH_LEN, 0);
	if (hashType == CS_HASHTYPE_SHA1) {
		uint8_t digest[CC_SHA1_DIGEST_LENGTH];
#pragma clang diagnostic push
#pragma clang diagnostic ignored "-Wdeprecated-declarations"
		CC_SHA1(cdBlob.data(), static_cast<CC_LONG>(cdBlob.size()), digest);
#pragma clang diagnostic pop
		memcpy(out.data(), digest, CS_CDHASH_LEN);
	} else if (hashType == CS_HASHTYPE_SHA256 || hashType == CS_HASHTYPE_SHA256_TRUNCATED) {
		uint8_t digest[CC_SHA256_DIGEST_LENGTH];
		CC_SHA256(cdBlob.data(), static_cast<CC_LONG>(cdBlob.size()), digest);
		memcpy(out.data(), digest, CS_CDHASH_LEN);
	} else if (hashType == CS_HASHTYPE_SHA384) {
		uint8_t digest[CC_SHA384_DIGEST_LENGTH];
		CC_SHA384(cdBlob.data(), static_cast<CC_LONG>(cdBlob.size()), digest);
		memcpy(out.data(), digest, CS_CDHASH_LEN);
	}
	return out;
}

static std::vector<uint8_t> buildCodeDirectory(uint8_t hashType, const std::string &ident) {
	uint8_t hashSize = 20;
	if (hashType == CS_HASHTYPE_SHA256) hashSize = 32;
	else if (hashType == CS_HASHTYPE_SHA384) hashSize = 48;

	const size_t headerLen = sizeof(CS_CodeDirectory);
	const size_t identLen = ident.size() + 1;
	const uint32_t totalLen = static_cast<uint32_t>(headerLen + identLen + hashSize);

	CS_CodeDirectory cd;
	memset(&cd, 0, sizeof(cd));
	cd.magic = htonl(CSMAGIC_CODEDIRECTORY);
	cd.length = htonl(totalLen);
	cd.version = htonl(0x20400);
	cd.flags = htonl(CS_ADHOC);
	cd.hashOffset = htonl(static_cast<uint32_t>(headerLen + identLen));
	cd.identOffset = htonl(static_cast<uint32_t>(headerLen));
	cd.nSpecialSlots = htonl(0);
	cd.nCodeSlots = htonl(1);
	cd.codeLimit = htonl(0x1000);
	cd.hashSize = hashSize;
	cd.hashType = hashType;
	cd.platform = 0;
	cd.pageSize = 12;

	std::vector<uint8_t> blob;
	appendBytes(blob, &cd, sizeof(cd));
	appendBytes(blob, ident.c_str(), identLen);
	for (uint8_t i = 0; i < hashSize; ++i) {
		blob.push_back(static_cast<uint8_t>(0xA0 + i));
	}
	return blob;
}

static std::vector<uint8_t> buildXmlEntitlementsBlob(const std::string &xml) {
	std::vector<uint8_t> blob;
	appendBE32(blob, CSMAGIC_EMBEDDED_ENTITLEMENTS);
	appendBE32(blob, static_cast<uint32_t>(8 + xml.size()));
	appendBytes(blob, xml.data(), xml.size());
	return blob;
}

static std::vector<uint8_t> buildDerEntitlementsBlob(const std::vector<uint8_t> &der) {
	std::vector<uint8_t> blob;
	appendBE32(blob, kMagicDerEntitlements);
	appendBE32(blob, static_cast<uint32_t>(8 + der.size()));
	appendBytes(blob, der.data(), der.size());
	return blob;
}

static std::vector<uint8_t> buildSuperBlob(
		const std::vector<std::pair<uint32_t, std::vector<uint8_t>>> &slots) {
	const uint32_t count = static_cast<uint32_t>(slots.size());
	const uint32_t headerSize = static_cast<uint32_t>(sizeof(CS_SuperBlob) + count * sizeof(CS_BlobIndex));
	uint32_t cursor = headerSize;

	std::vector<uint32_t> offsets;
	offsets.reserve(count);
	for (const auto &slot : slots) {
		offsets.push_back(cursor);
		cursor += static_cast<uint32_t>(slot.second.size());
	}

	std::vector<uint8_t> out;
	appendBE32(out, CSMAGIC_EMBEDDED_SIGNATURE);
	appendBE32(out, cursor);
	appendBE32(out, count);
	for (size_t i = 0; i < slots.size(); ++i) {
		appendBE32(out, slots[i].first);
		appendBE32(out, offsets[i]);
	}
	for (const auto &slot : slots) {
		appendBytes(out, slot.second.data(), slot.second.size());
	}
	return out;
}

static std::vector<uint8_t> buildThinMachO64(cpu_type_t cputype,
                                             cpu_subtype_t cpusubtype,
                                             const std::vector<uint8_t> &csBlob,
                                             size_t minSize = 0x1000) {
	const uint32_t dataoff = 0x200;
	struct mach_header_64 mh;
	memset(&mh, 0, sizeof(mh));
	mh.magic = MH_MAGIC_64;
	mh.cputype = cputype;
	mh.cpusubtype = cpusubtype;
	mh.filetype = MH_EXECUTE;
	mh.ncmds = 1;
	mh.sizeofcmds = sizeof(struct linkedit_data_command);
	mh.flags = 0;

	struct linkedit_data_command cs;
	memset(&cs, 0, sizeof(cs));
	cs.cmd = LC_CODE_SIGNATURE;
	cs.cmdsize = sizeof(cs);
	cs.dataoff = dataoff;
	cs.datasize = static_cast<uint32_t>(csBlob.size());

	std::vector<uint8_t> img;
	appendBytes(img, &mh, sizeof(mh));
	appendBytes(img, &cs, sizeof(cs));
	if (img.size() < dataoff) {
		img.resize(dataoff, 0);
	}
	appendBytes(img, csBlob.data(), csBlob.size());
	if (img.size() < minSize) {
		img.resize(minSize, 0);
	}
	return img;
}

static std::vector<uint8_t> buildThinMachO32(cpu_type_t cputype,
                                             cpu_subtype_t cpusubtype,
                                             const std::vector<uint8_t> &csBlob,
                                             size_t minSize = 0x1000) {
	const uint32_t dataoff = 0x200;
	struct mach_header mh;
	memset(&mh, 0, sizeof(mh));
	mh.magic = MH_MAGIC;
	mh.cputype = cputype;
	mh.cpusubtype = cpusubtype;
	mh.filetype = MH_EXECUTE;
	mh.ncmds = 1;
	mh.sizeofcmds = sizeof(struct linkedit_data_command);
	mh.flags = 0;

	struct linkedit_data_command cs;
	memset(&cs, 0, sizeof(cs));
	cs.cmd = LC_CODE_SIGNATURE;
	cs.cmdsize = sizeof(cs);
	cs.dataoff = dataoff;
	cs.datasize = static_cast<uint32_t>(csBlob.size());

	std::vector<uint8_t> img;
	appendBytes(img, &mh, sizeof(mh));
	appendBytes(img, &cs, sizeof(cs));
	if (img.size() < dataoff) {
		img.resize(dataoff, 0);
	}
	appendBytes(img, csBlob.data(), csBlob.size());
	if (img.size() < minSize) {
		img.resize(minSize, 0);
	}
	return img;
}

struct FatSlice {
	cpu_type_t cputype;
	cpu_subtype_t cpusubtype;
	std::vector<uint8_t> data;
};

static std::vector<uint8_t> buildFatBinary(const std::vector<FatSlice> &slices) {
	const uint32_t align = 12;
	const uint32_t pageSize = 1U << align;

	std::vector<uint32_t> offsets;
	offsets.reserve(slices.size());
	uint32_t cursor = pageSize;
	for (const auto &s : slices) {
		offsets.push_back(cursor);
		uint32_t end = cursor + static_cast<uint32_t>(s.data.size());
		cursor = (end + pageSize - 1) & ~(pageSize - 1);
	}

	std::vector<uint8_t> out;
	appendBE32(out, FAT_MAGIC);
	appendBE32(out, static_cast<uint32_t>(slices.size()));
	for (size_t i = 0; i < slices.size(); ++i) {
		appendBE32(out, static_cast<uint32_t>(slices[i].cputype));
		appendBE32(out, static_cast<uint32_t>(slices[i].cpusubtype));
		appendBE32(out, offsets[i]);
		appendBE32(out, static_cast<uint32_t>(slices[i].data.size()));
		appendBE32(out, align);
	}
	for (size_t i = 0; i < slices.size(); ++i) {
		if (out.size() < offsets[i]) {
			out.resize(offsets[i], 0);
		}
		appendBytes(out, slices[i].data.data(), slices[i].data.size());
	}
	return out;
}

static NSString *writeTempFile(NSString *dir, NSString *name, const std::vector<uint8_t> &bytes) {
	NSString *path = [dir stringByAppendingPathComponent:name];
	NSData *data = [NSData dataWithBytes:bytes.data() length:bytes.size()];
	BOOL ok = [data writeToFile:path atomically:YES];
	check(ok, [[NSString stringWithFormat:@"write temp file %@", name] UTF8String]);
	return path;
}

static std::string runDump(const char *path, int *outRet) {
	CFMutableDataRef out = CFDataCreateMutable(kCFAllocatorDefault, 0);
	int ret = copyEntitlementDataFromFile(path, out);
	if (outRet != NULL) *outRet = ret;
	std::string result;
	CFIndex len = CFDataGetLength(out);
	if (len > 0) {
		result.assign(reinterpret_cast<const char *>(CFDataGetBytePtr(out)), static_cast<size_t>(len));
	}
	CFRelease(out);
	return result;
}

static void testCdHashHashTypesAndRanking(void) {
	const std::vector<uint8_t> cdSha1 = buildCodeDirectory(CS_HASHTYPE_SHA1, "com.test.sha1");
	const std::vector<uint8_t> cdSha256Trunc = buildCodeDirectory(CS_HASHTYPE_SHA256_TRUNCATED, "com.test.sha256trunc");
	const std::vector<uint8_t> cdSha256 = buildCodeDirectory(CS_HASHTYPE_SHA256, "com.test.sha256");
	const std::vector<uint8_t> cdSha384 = buildCodeDirectory(CS_HASHTYPE_SHA384, "com.test.sha384");
	const std::vector<uint8_t> cdUnknown = buildCodeDirectory(99, "com.test.unknown");

	const auto expSha1 = computeExpectedCdHash(cdSha1, CS_HASHTYPE_SHA1);
	const auto expSha256Trunc = computeExpectedCdHash(cdSha256Trunc, CS_HASHTYPE_SHA256_TRUNCATED);
	const auto expSha256 = computeExpectedCdHash(cdSha256, CS_HASHTYPE_SHA256);
	const auto expSha384 = computeExpectedCdHash(cdSha384, CS_HASHTYPE_SHA384);

	auto verifyThin = [](const std::vector<uint8_t> &sb, const std::vector<uint8_t> &expected, const char *label) {
		auto macho = buildThinMachO64(CPU_TYPE_ARM64, CPU_SUBTYPE_ARM64_ALL, sb);
		amfid_cdhash_t got = {};
		bool ok = compute_cdhash_for_arch(macho.data(), macho.size(),
		                                  CPU_TYPE_ARM64, CPU_SUBTYPE_ARM64E | CPU_SUBTYPE_PTRAUTH_ABI,
		                                  got);
		check(ok && memcmp(got, expected.data(), CS_CDHASH_LEN) == 0, label);
	};

	verifyThin(buildSuperBlob({{CSSLOT_CODEDIRECTORY, cdSha1}}), expSha1,
	           "thin arm64 SHA-1 CodeDirectory cdhash");
	verifyThin(buildSuperBlob({{CSSLOT_CODEDIRECTORY, cdSha256Trunc}}), expSha256Trunc,
	           "thin arm64 SHA-256-truncated CodeDirectory cdhash");
	verifyThin(buildSuperBlob({{CSSLOT_CODEDIRECTORY, cdSha256}}), expSha256,
	           "thin arm64 SHA-256 CodeDirectory cdhash");
	verifyThin(buildSuperBlob({{CSSLOT_CODEDIRECTORY, cdSha384}}), expSha384,
	           "thin arm64 SHA-384 CodeDirectory cdhash (20-byte truncated)");

	// Ranking preference: SHA384 > SHA256 > SHA256_TRUNCATED > SHA1; unknown is unranked.
	verifyThin(buildSuperBlob({
	               {CSSLOT_CODEDIRECTORY, cdSha1},
	               {CSSLOT_ALTERNATE_CODEDIRECTORIES, cdSha256Trunc},
	           }),
	           expSha256Trunc, "ranking selects SHA-256-truncated over SHA-1");
	verifyThin(buildSuperBlob({
	               {CSSLOT_CODEDIRECTORY, cdSha1},
	               {CSSLOT_ALTERNATE_CODEDIRECTORIES, cdSha256Trunc},
	               {CSSLOT_ALTERNATE_CODEDIRECTORIES + 1, cdSha256},
	           }),
	           expSha256, "ranking selects SHA-256 over SHA-256-truncated and SHA-1");
	verifyThin(buildSuperBlob({
	               {CSSLOT_CODEDIRECTORY, cdSha256},
	               {CSSLOT_ALTERNATE_CODEDIRECTORIES, cdSha384},
	           }),
	           expSha384, "ranking selects SHA-384 over SHA-256");
	verifyThin(buildSuperBlob({
	               {CSSLOT_CODEDIRECTORY, cdSha256},
	               {CSSLOT_ALTERNATE_CODEDIRECTORIES, cdUnknown},
	           }),
	           expSha256, "ranking ignores unknown hashType and keeps SHA-256");

	auto onlyUnknown = buildThinMachO64(CPU_TYPE_ARM64, CPU_SUBTYPE_ARM64_ALL,
	                                    buildSuperBlob({{CSSLOT_CODEDIRECTORY, cdUnknown}}));
	amfid_cdhash_t got = {};
	check(!compute_cdhash_for_arch(onlyUnknown.data(), onlyUnknown.size(),
	                               CPU_TYPE_ARM64, CPU_SUBTYPE_ARM64E, got),
	      "rejects CodeDirectory with only unsupported hashType");
}

static void testFatSliceMatchingOnArm64e(void) {
	const auto cdArmv7 = buildCodeDirectory(CS_HASHTYPE_SHA256, "com.test.armv7");
	const auto cdArm64All = buildCodeDirectory(CS_HASHTYPE_SHA256, "com.test.arm64all");
	const auto cdArm64V8 = buildCodeDirectory(CS_HASHTYPE_SHA256, "com.test.arm64v8");
	const auto cdArm64e = buildCodeDirectory(CS_HASHTYPE_SHA256, "com.test.arm64e");

	const auto expArm64All = computeExpectedCdHash(cdArm64All, CS_HASHTYPE_SHA256);
	const auto expArm64V8 = computeExpectedCdHash(cdArm64V8, CS_HASHTYPE_SHA256);
	const auto expArm64e = computeExpectedCdHash(cdArm64e, CS_HASHTYPE_SHA256);

	const auto sliceArmv7 = buildThinMachO32(CPU_TYPE_ARM, CPU_SUBTYPE_ARM_V7,
	                                         buildSuperBlob({{CSSLOT_CODEDIRECTORY, cdArmv7}}));
	const auto sliceArm64All = buildThinMachO64(CPU_TYPE_ARM64, CPU_SUBTYPE_ARM64_ALL,
	                                            buildSuperBlob({{CSSLOT_CODEDIRECTORY, cdArm64All}}));
	const auto sliceArm64V8 = buildThinMachO64(CPU_TYPE_ARM64, CPU_SUBTYPE_ARM64_V8,
	                                           buildSuperBlob({{CSSLOT_CODEDIRECTORY, cdArm64V8}}));
	const auto sliceArm64e = buildThinMachO64(CPU_TYPE_ARM64, CPU_SUBTYPE_ARM64E | CPU_SUBTYPE_PTRAUTH_ABI,
	                                          buildSuperBlob({{CSSLOT_CODEDIRECTORY, cdArm64e}}));

	const cpu_subtype_t arm64eHostSub = CPU_SUBTYPE_ARM64E | CPU_SUBTYPE_PTRAUTH_ABI;

	// 1. Fat armv7 + arm64 (ARM64_ALL) on arm64e host must fall back to arm64 slice!
	{
		auto fat = buildFatBinary({
			{CPU_TYPE_ARM, CPU_SUBTYPE_ARM_V7, sliceArmv7},
			{CPU_TYPE_ARM64, CPU_SUBTYPE_ARM64_ALL, sliceArm64All},
		});
		amfid_cdhash_t got = {};
		bool ok = compute_cdhash_for_arch(fat.data(), fat.size(), CPU_TYPE_ARM64, arm64eHostSub, got);
		check(ok && memcmp(got, expArm64All.data(), CS_CDHASH_LEN) == 0,
		      "arm64e host matches arm64 (ARM64_ALL) slice inside armv7+arm64 fat binary");
	}

	// 2. Fat armv7 + arm64 (ARM64_V8) on arm64e host matches ARM64_V8 slice.
	{
		auto fat = buildFatBinary({
			{CPU_TYPE_ARM, CPU_SUBTYPE_ARM_V7, sliceArmv7},
			{CPU_TYPE_ARM64, CPU_SUBTYPE_ARM64_V8, sliceArm64V8},
		});
		amfid_cdhash_t got = {};
		bool ok = compute_cdhash_for_arch(fat.data(), fat.size(), CPU_TYPE_ARM64, arm64eHostSub, got);
		check(ok && memcmp(got, expArm64V8.data(), CS_CDHASH_LEN) == 0,
		      "arm64e host matches arm64 (ARM64_V8) slice inside armv7+arm64v8 fat binary");
	}

	// 3. Fat armv7 + arm64 + arm64e on arm64e host prefers exact arm64e match.
	{
		auto fat = buildFatBinary({
			{CPU_TYPE_ARM, CPU_SUBTYPE_ARM_V7, sliceArmv7},
			{CPU_TYPE_ARM64, CPU_SUBTYPE_ARM64_ALL, sliceArm64All},
			{CPU_TYPE_ARM64, CPU_SUBTYPE_ARM64E | CPU_SUBTYPE_PTRAUTH_ABI, sliceArm64e},
		});
		amfid_cdhash_t got = {};
		bool ok = compute_cdhash_for_arch(fat.data(), fat.size(), CPU_TYPE_ARM64, arm64eHostSub, got);
		check(ok && memcmp(got, expArm64e.data(), CS_CDHASH_LEN) == 0,
		      "arm64e host prefers exact arm64e slice over arm64 fallback");
	}

	// 4. Non-arm64e arm64 host selects arm64, never arm64e.
	{
		auto fat = buildFatBinary({
			{CPU_TYPE_ARM64, CPU_SUBTYPE_ARM64E | CPU_SUBTYPE_PTRAUTH_ABI, sliceArm64e},
			{CPU_TYPE_ARM64, CPU_SUBTYPE_ARM64_ALL, sliceArm64All},
		});
		amfid_cdhash_t got = {};
		bool ok = compute_cdhash_for_arch(fat.data(), fat.size(), CPU_TYPE_ARM64, CPU_SUBTYPE_ARM64_ALL, got);
		check(ok && memcmp(got, expArm64All.data(), CS_CDHASH_LEN) == 0,
		      "arm64 (non-e) host prefers arm64 slice over arm64e");
	}

	// 5. armv7-only fat binary MUST NOT match arm64/arm64e host (CPU_ARCH_MASK preserved).
	{
		auto fat = buildFatBinary({
			{CPU_TYPE_ARM, CPU_SUBTYPE_ARM_V7, sliceArmv7},
		});
		amfid_cdhash_t got = {};
		bool ok = compute_cdhash_for_arch(fat.data(), fat.size(), CPU_TYPE_ARM64, arm64eHostSub, got);
		check(!ok, "arm64e host rejects armv7-only fat binary");
	}

	// 6. Slice-size boundary check: LC_CODE_SIGNATURE pointing past slice end into next slice must fail!
	{
		auto badSlice = sliceArm64All;
		struct linkedit_data_command cs;
		memcpy(&cs, badSlice.data() + sizeof(struct mach_header_64), sizeof(cs));
		cs.dataoff = static_cast<uint32_t>(badSlice.size());  // outside slice 0, inside total fat file
		memcpy(badSlice.data() + sizeof(struct mach_header_64), &cs, sizeof(cs));

		auto fat = buildFatBinary({
			{CPU_TYPE_ARM64, CPU_SUBTYPE_ARM64_ALL, badSlice},
			{CPU_TYPE_ARM64, CPU_SUBTYPE_ARM64E | CPU_SUBTYPE_PTRAUTH_ABI, sliceArm64e},
		});
		amfid_cdhash_t got = {};
		bool ok = compute_cdhash_for_arch(fat.data(), fat.size(), CPU_TYPE_ARM64, CPU_SUBTYPE_ARM64_ALL, got);
		check(!ok, "fat slice enforces sliceSize (rejects LC_CODE_SIGNATURE bleeding into next slice)");
	}
}

static void testCdHashMalformedInputs(NSString *tmpDir) {
	amfid_cdhash_t got = {};

	check(!compute_cdhash_for_arch(NULL, 100, CPU_TYPE_ARM64, CPU_SUBTYPE_ARM64E, got),
	      "cdhash rejects NULL buffer");
	uint8_t tiny[3] = {0xca, 0xfe, 0xba};
	check(!compute_cdhash_for_arch(tiny, 0, CPU_TYPE_ARM64, CPU_SUBTYPE_ARM64E, got),
	      "cdhash rejects 0-byte buffer");
	check(!compute_cdhash_for_arch(tiny, 3, CPU_TYPE_ARM64, CPU_SUBTYPE_ARM64E, got),
	      "cdhash rejects 3-byte truncated buffer");

	// Truncated fat header (only magic, no nfat_arch).
	std::vector<uint8_t> truncFat;
	appendBE32(truncFat, FAT_MAGIC);
	check(!compute_cdhash_for_arch(truncFat.data(), truncFat.size(), CPU_TYPE_ARM64, CPU_SUBTYPE_ARM64E, got),
	      "cdhash rejects 4-byte truncated fat header");

	// Huge nfat_arch (integer overflow check).
	std::vector<uint8_t> hugeFat;
	appendBE32(hugeFat, FAT_MAGIC);
	appendBE32(hugeFat, 0xFFFFFFFFU);
	hugeFat.resize(128, 0);
	check(!compute_cdhash_for_arch(hugeFat.data(), hugeFat.size(), CPU_TYPE_ARM64, CPU_SUBTYPE_ARM64E, got),
	      "cdhash rejects huge nfat_arch = 0xFFFFFFFF");

	std::vector<uint8_t> overflowFat;
	appendBE32(overflowFat, FAT_MAGIC);
	appendBE32(overflowFat, 0x10000000U);
	overflowFat.resize(128, 0);
	check(!compute_cdhash_for_arch(overflowFat.data(), overflowFat.size(), CPU_TYPE_ARM64, CPU_SUBTYPE_ARM64E, got),
	      "cdhash rejects overflowing nfat_arch = 0x10000000");

	// Fat slice with OOB offset + size.
	std::vector<uint8_t> oobFat;
	appendBE32(oobFat, FAT_MAGIC);
	appendBE32(oobFat, 1);
	appendBE32(oobFat, static_cast<uint32_t>(CPU_TYPE_ARM64));
	appendBE32(oobFat, static_cast<uint32_t>(CPU_SUBTYPE_ARM64_ALL));
	appendBE32(oobFat, 0xFFFF0000U);
	appendBE32(oobFat, 0x00020000U);
	appendBE32(oobFat, 12);
	oobFat.resize(256, 0);
	check(!compute_cdhash_for_arch(oobFat.data(), oobFat.size(), CPU_TYPE_ARM64, CPU_SUBTYPE_ARM64E, got),
	      "cdhash rejects wrapping fat slice offset+size");

	// Truncated thin Mach-O header.
	std::vector<uint8_t> truncMh(16, 0);
	uint32_t mhMagic = MH_MAGIC_64;
	memcpy(truncMh.data(), &mhMagic, sizeof(mhMagic));
	check(!compute_cdhash_for_arch(truncMh.data(), truncMh.size(), CPU_TYPE_ARM64, CPU_SUBTYPE_ARM64E, got),
	      "cdhash rejects truncated Mach-O header");

	// sizeofcmds == size (off-by-header-size bug in old macho_validate).
	{
		std::vector<uint8_t> bad(0x1000, 0);
		struct mach_header_64 mh;
		memset(&mh, 0, sizeof(mh));
		mh.magic = MH_MAGIC_64;
		mh.ncmds = 1;
		mh.sizeofcmds = static_cast<uint32_t>(bad.size());
		memcpy(bad.data(), &mh, sizeof(mh));
		check(!compute_cdhash_for_arch(bad.data(), bad.size(), CPU_TYPE_ARM64, CPU_SUBTYPE_ARM64E, got),
		      "cdhash rejects sizeofcmds == file size");
	}

	// Huge ncmds.
	{
		std::vector<uint8_t> bad(0x1000, 0);
		struct mach_header_64 mh;
		memset(&mh, 0, sizeof(mh));
		mh.magic = MH_MAGIC_64;
		mh.ncmds = 0xFFFFFFFFU;
		mh.sizeofcmds = 64;
		memcpy(bad.data(), &mh, sizeof(mh));
		check(!compute_cdhash_for_arch(bad.data(), bad.size(), CPU_TYPE_ARM64, CPU_SUBTYPE_ARM64E, got),
		      "cdhash rejects huge ncmds = 0xFFFFFFFF");
	}

	// Zero cmdsize (infinite loop regression test).
	{
		std::vector<uint8_t> bad(0x1000, 0);
		struct mach_header_64 mh;
		memset(&mh, 0, sizeof(mh));
		mh.magic = MH_MAGIC_64;
		mh.ncmds = 1;
		mh.sizeofcmds = 16;
		memcpy(bad.data(), &mh, sizeof(mh));
		struct load_command lc = {LC_CODE_SIGNATURE, 0};
		memcpy(bad.data() + sizeof(mh), &lc, sizeof(lc));
		check(!compute_cdhash_for_arch(bad.data(), bad.size(), CPU_TYPE_ARM64, CPU_SUBTYPE_ARM64E, got),
		      "cdhash rejects load_command cmdsize == 0 without hanging");
	}

	// Undersized LC_CODE_SIGNATURE (cmdsize == 8 < sizeof(linkedit_data_command)).
	{
		std::vector<uint8_t> bad(0x1000, 0);
		struct mach_header_64 mh;
		memset(&mh, 0, sizeof(mh));
		mh.magic = MH_MAGIC_64;
		mh.ncmds = 1;
		mh.sizeofcmds = 8;
		memcpy(bad.data(), &mh, sizeof(mh));
		struct load_command lc = {LC_CODE_SIGNATURE, 8};
		memcpy(bad.data() + sizeof(mh), &lc, sizeof(lc));
		check(!compute_cdhash_for_arch(bad.data(), bad.size(), CPU_TYPE_ARM64, CPU_SUBTYPE_ARM64E, got),
		      "cdhash rejects undersized LC_CODE_SIGNATURE cmdsize == 8");
	}

	// SuperBlob with OOB index offset.
	{
		std::vector<uint8_t> badSb;
		appendBE32(badSb, CSMAGIC_EMBEDDED_SIGNATURE);
		appendBE32(badSb, 20);
		appendBE32(badSb, 1);
		appendBE32(badSb, CSSLOT_CODEDIRECTORY);
		appendBE32(badSb, 0x80000000U);
		auto badMacho = buildThinMachO64(CPU_TYPE_ARM64, CPU_SUBTYPE_ARM64_ALL, badSb);
		check(!compute_cdhash_for_arch(badMacho.data(), badMacho.size(), CPU_TYPE_ARM64, CPU_SUBTYPE_ARM64E, got),
		      "cdhash rejects OOB SuperBlob index offset");
	}

	// CodeDirectory with length = 4 (< offsetof(CS_CodeDirectory, end_earliest)).
	{
		auto cd = buildCodeDirectory(CS_HASHTYPE_SHA256, "com.test.badlen");
		uint32_t badLen = htonl(4);
		memcpy(cd.data() + 4, &badLen, sizeof(badLen));
		auto badMacho = buildThinMachO64(CPU_TYPE_ARM64, CPU_SUBTYPE_ARM64_ALL,
		                                 buildSuperBlob({{CSSLOT_CODEDIRECTORY, cd}}));
		check(!compute_cdhash_for_arch(badMacho.data(), badMacho.size(), CPU_TYPE_ARM64, CPU_SUBTYPE_ARM64E, got),
		      "cdhash rejects CodeDirectory with length = 4");
	}

	// find_cdhash edge cases on filesystem: NULL, missing, empty file, directory, valid thin file.
	check(!find_cdhash(NULL, &got), "find_cdhash rejects NULL path");
	check(!find_cdhash("/nonexistent/appsync-macho-test-file", &got), "find_cdhash rejects missing file");
	check(!find_cdhash(tmpDir.UTF8String, &got), "find_cdhash rejects directory path");

	NSString *emptyPath = writeTempFile(tmpDir, @"empty.bin", {});
	check(!find_cdhash(emptyPath.UTF8String, &got), "find_cdhash rejects 0-byte empty file without crashing");

	NSString *tinyPath = writeTempFile(tmpDir, @"tiny.bin", {0x01, 0x02, 0x03});
	check(!find_cdhash(tinyPath.UTF8String, &got), "find_cdhash rejects 3-byte file without crashing");

	auto cdGood = buildCodeDirectory(CS_HASHTYPE_SHA256, "com.test.findfile");
	auto expGood = computeExpectedCdHash(cdGood, CS_HASHTYPE_SHA256);
	auto goodMacho = buildThinMachO64(CPU_TYPE_ARM64, CPU_SUBTYPE_ARM64_ALL,
	                                  buildSuperBlob({{CSSLOT_CODEDIRECTORY, cdGood}}));
	NSString *goodPath = writeTempFile(tmpDir, @"good_thin.bin", goodMacho);
	check(find_cdhash(goodPath.UTF8String, &got) && memcmp(got, expGood.data(), CS_CDHASH_LEN) == 0,
	      "find_cdhash computes exact cdhash for valid thin Mach-O file");
}

static void testDumpEntitlementsAndMalformed(NSString *tmpDir) {
	const std::string xmlArmv7 =
		"<?xml version=\"1.0\" encoding=\"UTF-8\"?>\n"
		"<plist version=\"1.0\"><dict><key>slice</key><string>armv7</string></dict></plist>";
	const std::string xmlArm64 =
		"<?xml version=\"1.0\" encoding=\"UTF-8\"?>\n"
		"<plist version=\"1.0\"><dict><key>application-identifier</key><string>TEAM.com.test.arm64</string></dict></plist>";
	const std::string xmlArm64e =
		"<?xml version=\"1.0\" encoding=\"UTF-8\"?>\n"
		"<plist version=\"1.0\"><dict><key>application-identifier</key><string>TEAM.com.test.arm64e</string></dict></plist>";
	const std::vector<uint8_t> dummyDer = {0x30, 0x03, 0x02, 0x01, 0x00};

	const auto cd = buildCodeDirectory(CS_HASHTYPE_SHA256, "com.test.ent");

	// 1. Thin arm64 Mach-O with XML entitlements (slot 5) + DER entitlements (slot 7).
	{
		auto sb = buildSuperBlob({
			{CSSLOT_CODEDIRECTORY, cd},
			{CSSLOT_ENTITLEMENTS, buildXmlEntitlementsBlob(xmlArm64)},
			{kSlotDerEntitlements, buildDerEntitlementsBlob(dummyDer)},
		});
		auto macho = buildThinMachO64(CPU_TYPE_ARM64, CPU_SUBTYPE_ARM64_ALL, sb);
		NSString *p = writeTempFile(tmpDir, @"thin_ent.bin", macho);
		int ret = -1;
		std::string got = runDump(p.UTF8String, &ret);
		check(ret == kCopyEntSuccess && got == xmlArm64,
		      "dump extracts exact XML entitlements (slot 5) alongside DER slot 7");
	}

	// 2. Thin arm64 Mach-O with CodeDirectory only (no entitlements).
	{
		auto sb = buildSuperBlob({{CSSLOT_CODEDIRECTORY, cd}});
		auto macho = buildThinMachO64(CPU_TYPE_ARM64, CPU_SUBTYPE_ARM64_ALL, sb);
		NSString *p = writeTempFile(tmpDir, @"thin_no_ent.bin", macho);
		int ret = -1;
		std::string got = runDump(p.UTF8String, &ret);
		check(ret == kCopyEntSuccess && got.empty(),
		      "dump returns kCopyEntSuccess with empty output when no entitlements slot present");
	}

	// 3. Fat binary armv7 (slice 0) + arm64 (slice 1) must select arm64 slice, NOT slice 0!
	{
		auto sliceArmv7 = buildThinMachO32(CPU_TYPE_ARM, CPU_SUBTYPE_ARM_V7,
		                                   buildSuperBlob({
		                                       {CSSLOT_CODEDIRECTORY, cd},
		                                       {CSSLOT_ENTITLEMENTS, buildXmlEntitlementsBlob(xmlArmv7)},
		                                   }));
		auto sliceArm64 = buildThinMachO64(CPU_TYPE_ARM64, CPU_SUBTYPE_ARM64_ALL,
		                                   buildSuperBlob({
		                                       {CSSLOT_CODEDIRECTORY, cd},
		                                       {CSSLOT_ENTITLEMENTS, buildXmlEntitlementsBlob(xmlArm64)},
		                                   }));
		auto fat = buildFatBinary({
			{CPU_TYPE_ARM, CPU_SUBTYPE_ARM_V7, sliceArmv7},
			{CPU_TYPE_ARM64, CPU_SUBTYPE_ARM64_ALL, sliceArm64},
		});
		NSString *p = writeTempFile(tmpDir, @"fat_armv7_arm64.bin", fat);
		int ret = -1;
		std::string got = runDump(p.UTF8String, &ret);
		check(ret == kCopyEntSuccess && got == xmlArm64,
		      "dump selects arm64 slice over slice 0 armv7 in fat binary");
	}

	// 4. Fat binary armv7 + arm64 + arm64e prefers arm64e slice.
	{
		auto sliceArmv7 = buildThinMachO32(CPU_TYPE_ARM, CPU_SUBTYPE_ARM_V7,
		                                   buildSuperBlob({
		                                       {CSSLOT_CODEDIRECTORY, cd},
		                                       {CSSLOT_ENTITLEMENTS, buildXmlEntitlementsBlob(xmlArmv7)},
		                                   }));
		auto sliceArm64 = buildThinMachO64(CPU_TYPE_ARM64, CPU_SUBTYPE_ARM64_ALL,
		                                   buildSuperBlob({
		                                       {CSSLOT_CODEDIRECTORY, cd},
		                                       {CSSLOT_ENTITLEMENTS, buildXmlEntitlementsBlob(xmlArm64)},
		                                   }));
		auto sliceArm64e = buildThinMachO64(CPU_TYPE_ARM64, CPU_SUBTYPE_ARM64E | CPU_SUBTYPE_PTRAUTH_ABI,
		                                    buildSuperBlob({
		                                        {CSSLOT_CODEDIRECTORY, cd},
		                                        {CSSLOT_ENTITLEMENTS, buildXmlEntitlementsBlob(xmlArm64e)},
		                                    }));
		auto fat = buildFatBinary({
			{CPU_TYPE_ARM, CPU_SUBTYPE_ARM_V7, sliceArmv7},
			{CPU_TYPE_ARM64, CPU_SUBTYPE_ARM64_ALL, sliceArm64},
			{CPU_TYPE_ARM64, CPU_SUBTYPE_ARM64E | CPU_SUBTYPE_PTRAUTH_ABI, sliceArm64e},
		});
		NSString *p = writeTempFile(tmpDir, @"fat_armv7_arm64_arm64e.bin", fat);
		int ret = -1;
		std::string got = runDump(p.UTF8String, &ret);
		check(ret == kCopyEntSuccess && got == xmlArm64e,
		      "dump prefers arm64e slice over arm64 and armv7 in fat binary");
	}

	// 5. Malformed / hostile inputs (must NEVER crash and must NOT return kCopyEntSuccess).
	{
		CFMutableDataRef dummy = CFDataCreateMutable(kCFAllocatorDefault, 0);
		check(copyEntitlementDataFromFile(NULL, dummy) == kCopyEntArgumentNull,
		      "dump rejects NULL path");
		check(copyEntitlementDataFromFile("/tmp/x", NULL) == kCopyEntArgumentNull,
		      "dump rejects NULL output");
		CFRelease(dummy);

		int ret = -1;
		runDump(tmpDir.UTF8String, &ret);
		check(ret == kCopyEntMapFail, "dump rejects directory path");

		NSString *emptyPath = writeTempFile(tmpDir, @"dump_empty.bin", {});
		runDump(emptyPath.UTF8String, &ret);
		check(ret == kCopyEntMapFail, "dump rejects 0-byte empty file");

		NSString *trunc3 = writeTempFile(tmpDir, @"dump_trunc3.bin", {0xca, 0xfe, 0xba});
		runDump(trunc3.UTF8String, &ret);
		check(ret == kCopyEntMachO, "dump rejects 3-byte truncated file");

		// Huge nfat_arch.
		std::vector<uint8_t> hugeFat;
		appendBE32(hugeFat, FAT_MAGIC);
		appendBE32(hugeFat, 0xFFFFFFFFU);
		hugeFat.resize(128, 0);
		NSString *hugeFatPath = writeTempFile(tmpDir, @"dump_huge_nfat.bin", hugeFat);
		runDump(hugeFatPath.UTF8String, &ret);
		check(ret == kCopyEntMachO, "dump rejects huge nfat_arch = 0xFFFFFFFF");

		// Huge ncmds.
		std::vector<uint8_t> hugeNcmds(0x1000, 0);
		struct mach_header_64 mh;
		memset(&mh, 0, sizeof(mh));
		mh.magic = MH_MAGIC_64;
		mh.cputype = CPU_TYPE_ARM64;
		mh.filetype = MH_EXECUTE;
		mh.ncmds = 0xFFFFFFFFU;
		mh.sizeofcmds = 64;
		memcpy(hugeNcmds.data(), &mh, sizeof(mh));
		NSString *hugeNcmdsPath = writeTempFile(tmpDir, @"dump_huge_ncmds.bin", hugeNcmds);
		runDump(hugeNcmdsPath.UTF8String, &ret);
		check(ret == kCopyEntMachO, "dump rejects huge ncmds = 0xFFFFFFFF");

		// entitlements->length = 4 (< sizeof(struct Blob) == 8): unsigned underflow regression test!
		{
			std::vector<uint8_t> badEnt;
			appendBE32(badEnt, CSMAGIC_EMBEDDED_ENTITLEMENTS);
			appendBE32(badEnt, 4);  // underflows 4 - 8!
			auto badSb = buildSuperBlob({
				{CSSLOT_CODEDIRECTORY, cd},
				{CSSLOT_ENTITLEMENTS, badEnt},
			});
			auto badMacho = buildThinMachO64(CPU_TYPE_ARM64, CPU_SUBTYPE_ARM64_ALL, badSb);
			NSString *p = writeTempFile(tmpDir, @"dump_underflow_ent.bin", badMacho);
			std::string got = runDump(p.UTF8String, &ret);
			check(ret == kCopyEntMachO && got.empty(),
			      "dump rejects underflowing entitlements->length = 4 without crashing");
		}

		// entitlements->length exceeding datasize / SuperBlob length.
		{
			std::vector<uint8_t> overEnt;
			appendBE32(overEnt, CSMAGIC_EMBEDDED_ENTITLEMENTS);
			appendBE32(overEnt, 0x00100000U);
			auto badSb = buildSuperBlob({
				{CSSLOT_CODEDIRECTORY, cd},
				{CSSLOT_ENTITLEMENTS, overEnt},
			});
			auto badMacho = buildThinMachO64(CPU_TYPE_ARM64, CPU_SUBTYPE_ARM64_ALL, badSb);
			NSString *p = writeTempFile(tmpDir, @"dump_oob_ent_len.bin", badMacho);
			std::string got = runDump(p.UTF8String, &ret);
			check(ret == kCopyEntMachO && got.empty(),
			      "dump rejects OOB entitlements->length exceeding SuperBlob");
		}

		// SuperBlob with OOB index offset.
		{
			std::vector<uint8_t> badSb;
			appendBE32(badSb, CSMAGIC_EMBEDDED_SIGNATURE);
			appendBE32(badSb, 20);
			appendBE32(badSb, 1);
			appendBE32(badSb, CSSLOT_ENTITLEMENTS);
			appendBE32(badSb, 0x7FFFFFFFU);
			auto badMacho = buildThinMachO64(CPU_TYPE_ARM64, CPU_SUBTYPE_ARM64_ALL, badSb);
			NSString *p = writeTempFile(tmpDir, @"dump_oob_sb_off.bin", badMacho);
			std::string got = runDump(p.UTF8String, &ret);
			check(ret == kCopyEntMachO && got.empty(),
			      "dump rejects OOB SuperBlob index offset");
		}

		// SuperBlob with huge count.
		{
			std::vector<uint8_t> badSb;
			appendBE32(badSb, CSMAGIC_EMBEDDED_SIGNATURE);
			appendBE32(badSb, 20);
			appendBE32(badSb, 0xFFFFFFFFU);
			appendBE32(badSb, 0);
			appendBE32(badSb, 0);
			auto badMacho = buildThinMachO64(CPU_TYPE_ARM64, CPU_SUBTYPE_ARM64_ALL, badSb);
			NSString *p = writeTempFile(tmpDir, @"dump_huge_sb_count.bin", badMacho);
			std::string got = runDump(p.UTF8String, &ret);
			check(ret == kCopyEntMachO && got.empty(),
			      "dump rejects huge SuperBlob count = 0xFFFFFFFF");
		}
	}
}

}  // namespace

int main(void) {
	@autoreleasepool {
		NSFileManager *fm = NSFileManager.defaultManager;
		NSString *tmpDir = [NSTemporaryDirectory()
		    stringByAppendingPathComponent:[NSString stringWithFormat:@"appsync-macho-test-%@",
		                                    NSUUID.UUID.UUIDString]];
		NSError *err = nil;
		check([fm createDirectoryAtPath:tmpDir
		    withIntermediateDirectories:YES
		                     attributes:nil
		                          error:&err],
		      "create temporary test directory");

		testCdHashHashTypesAndRanking();
		testFatSliceMatchingOnArm64e();
		testCdHashMalformedInputs(tmpDir);
		testDumpEntitlementsAndMalformed(tmpDir);

		[fm removeItemAtPath:tmpDir error:nil];

		printf("%d failure%s\n", gFailures, gFailures == 1 ? "" : "s");
		return gFailures ? 1 : 0;
	}
}
