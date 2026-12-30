// Heavily modified version of: https://github.com/bazad/blanket/blob/master/amfidupe/cdhash.c

/*
 * Cdhash computation
 * ------------------
 *
 *  The amfid patch needs to be able to compute the cdhash of a binary.
 *  This code is heavily based on the implementation in Ian Beer's triple_fetch project [1] and on
 *  the source of XNU [2].
 *
 *  [1]: https://bugs.chromium.org/p/project-zero/issues/detail?id=1247
 *  [2]: https://opensource.apple.com/source/xnu/xnu-4570.41.2/bsd/kern/ubc_subr.c.auto.html
 *
 */
#include "cdhash.h"

#include <arpa/inet.h>
#include <fcntl.h>
#include <libkern/OSByteOrder.h>
#include <stddef.h>
#include <stdint.h>
#include <string.h>
#include <sys/mman.h>
#include <sys/stat.h>
#include <unistd.h>

#include <CommonCrypto/CommonDigest.h>
#include <mach-o/dyld.h>
#include <mach-o/fat.h>
#include <mach-o/loader.h>
#include <mach/machine.h>

#ifndef __LP64__
#define mach_header_host mach_header
#define MH_MAGIC_HOST    MH_MAGIC
#else
#define mach_header_host mach_header_64
#define MH_MAGIC_HOST    MH_MAGIC_64
#endif

#ifndef CPU_SUBTYPE_ARM64_ALL
#define CPU_SUBTYPE_ARM64_ALL ((cpu_subtype_t)0)
#endif
#ifndef CPU_SUBTYPE_ARM64_V8
#define CPU_SUBTYPE_ARM64_V8  ((cpu_subtype_t)1)
#endif
#ifndef CPU_SUBTYPE_ARM64E
#define CPU_SUBTYPE_ARM64E    ((cpu_subtype_t)2)
#endif

bool compute_cdhash_for_arch(const void *file, size_t size,
                             cpu_type_t hostCpuType, cpu_subtype_t hostCpuSubType,
                             void *cdhash);

// Check whether the buffer looks like a host-endian Mach-O slice.
static bool
macho_identify(const struct mach_header_host *mh, size_t size) {
	if (mh == NULL || size < sizeof(*mh)) {
		return false;
	}
	uint32_t magic = 0;
	memcpy(&magic, mh, sizeof(magic));
	return magic == MH_MAGIC_HOST;
}

// Validate the Mach-O header and every load command strictly within `size`.
static bool
macho_validate(const struct mach_header_host *mh, size_t size) {
	if (!macho_identify(mh, size)) {
		return false;
	}
	struct mach_header_host hdr;
	memcpy(&hdr, mh, sizeof(hdr));
	if (hdr.sizeofcmds > size - sizeof(hdr)) {
		return false;
	}
	const uint8_t *base = (const uint8_t *)mh + sizeof(hdr);
	size_t offset = 0;
	size_t limit = hdr.sizeofcmds;
	for (uint32_t i = 0; i < hdr.ncmds; i++) {
		if (limit - offset < sizeof(struct load_command)) {
			return false;
		}
		struct load_command lc;
		memcpy(&lc, base + offset, sizeof(lc));
		if (lc.cmdsize < sizeof(struct load_command) || lc.cmdsize > limit - offset) {
			return false;
		}
		offset += lc.cmdsize;
	}
	return true;
}

// Find the first load command in a validated Mach-O slice matching `command`.
static const uint8_t *
macho_find_load_command(const struct mach_header_host *mh, size_t size,
                        uint32_t command, uint32_t *outCmdSize) {
	if (!macho_identify(mh, size)) {
		return NULL;
	}
	struct mach_header_host hdr;
	memcpy(&hdr, mh, sizeof(hdr));
	if (hdr.sizeofcmds > size - sizeof(hdr)) {
		return NULL;
	}
	const uint8_t *base = (const uint8_t *)mh + sizeof(hdr);
	size_t offset = 0;
	size_t limit = hdr.sizeofcmds;
	for (uint32_t i = 0; i < hdr.ncmds; i++) {
		if (limit - offset < sizeof(struct load_command)) {
			return NULL;
		}
		struct load_command lc;
		memcpy(&lc, base + offset, sizeof(lc));
		if (lc.cmdsize < sizeof(struct load_command) || lc.cmdsize > limit - offset) {
			return NULL;
		}
		if (lc.cmd == command) {
			if (outCmdSize != NULL) {
				*outCmdSize = lc.cmdsize;
			}
			return base + offset;
		}
		offset += lc.cmdsize;
	}
	return NULL;
}

// Validate a CS_CodeDirectory and return its true length.
static size_t
cs_codedirectory_validate(const CS_CodeDirectory *cd, size_t size) {
	const size_t min_cd_size = offsetof(CS_CodeDirectory, end_earliest);
	if (cd == NULL || size < min_cd_size) {
		ERROR("CS_CodeDirectory is too small");
		return 0;
	}
	uint32_t magic = ntohl(cd->magic);
	if (magic != CSMAGIC_CODEDIRECTORY) {
		ERROR("CS_CodeDirectory has incorrect magic");
		return 0;
	}
	uint32_t length = ntohl(cd->length);
	if (length < min_cd_size || length > size) {
		ERROR("CS_CodeDirectory has invalid length");
		return 0;
	}
	return length;
}

// Validate a CS_SuperBlob and return its true length.
static size_t
cs_superblob_validate(const CS_SuperBlob *sb, size_t size) {
	if (sb == NULL || size < sizeof(*sb)) {
		ERROR("CS_SuperBlob is too small");
		return 0;
	}
	uint32_t magic = ntohl(sb->magic);
	if (magic != CSMAGIC_EMBEDDED_SIGNATURE) {
		ERROR("CS_SuperBlob has incorrect magic");
		return 0;
	}
	uint32_t length = ntohl(sb->length);
	if (length < sizeof(*sb) || length > size) {
		ERROR("CS_SuperBlob has invalid length");
		return 0;
	}
	uint32_t count = ntohl(sb->count);
	if (count >= 0x10000 || (size_t)count > (length - sizeof(*sb)) / sizeof(CS_BlobIndex)) {
		ERROR("CS_SuperBlob has invalid count");
		return 0;
	}
	return length;
}

// Compute the cdhash of a code directory using SHA1.
static void
cdhash_sha1(const CS_CodeDirectory *cd, size_t length, void *cdhash) {
	uint8_t digest[CC_SHA1_DIGEST_LENGTH];
#pragma clang diagnostic push
#pragma clang diagnostic ignored "-Wdeprecated-declarations"
	CC_SHA1(cd, (CC_LONG)length, digest);
#pragma clang diagnostic pop
	memcpy(cdhash, digest, CS_CDHASH_LEN);
}

// Compute the cdhash of a code directory using SHA256 (truncated to CS_CDHASH_LEN).
static void
cdhash_sha256(const CS_CodeDirectory *cd, size_t length, void *cdhash) {
	uint8_t digest[CC_SHA256_DIGEST_LENGTH];
	CC_SHA256(cd, (CC_LONG)length, digest);
	memcpy(cdhash, digest, CS_CDHASH_LEN);
}

// Compute the cdhash of a code directory using SHA384 (truncated to CS_CDHASH_LEN).
static void
cdhash_sha384(const CS_CodeDirectory *cd, size_t length, void *cdhash) {
	uint8_t digest[CC_SHA384_DIGEST_LENGTH];
	CC_SHA384(cd, (CC_LONG)length, digest);
	memcpy(cdhash, digest, CS_CDHASH_LEN);
}

// Compute the cdhash from a validated CS_CodeDirectory.
static bool
cs_codedirectory_cdhash(const CS_CodeDirectory *cd, size_t size, void *cdhash) {
	const size_t min_cd_size = offsetof(CS_CodeDirectory, end_earliest);
	if (cd == NULL || cdhash == NULL || size < min_cd_size) {
		return false;
	}
	size_t length = ntohl(cd->length);
	if (length < min_cd_size || length > size) {
		ERROR("CS_CodeDirectory has invalid length");
		return false;
	}
	switch (cd->hashType) {
		case CS_HASHTYPE_SHA1:
			DEBUG_TRACE(2, "Using SHA1");
			cdhash_sha1(cd, length, cdhash);
			return true;
		case CS_HASHTYPE_SHA256_TRUNCATED:
			DEBUG_TRACE(2, "Using SHA256_TRUNCATED");
			cdhash_sha256(cd, length, cdhash);
			return true;
		case CS_HASHTYPE_SHA256:
			DEBUG_TRACE(2, "Using SHA256");
			cdhash_sha256(cd, length, cdhash);
			return true;
		case CS_HASHTYPE_SHA384:
			DEBUG_TRACE(2, "Using SHA384");
			cdhash_sha384(cd, length, cdhash);
			return true;
	}
	ERROR("Unsupported hash type %u", cd->hashType);
	return false;
}

// Get the rank of a code directory. Every ranked hash type MUST be implemented
// by cs_codedirectory_cdhash() above.
static unsigned
cs_codedirectory_rank(const CS_CodeDirectory *cd) {
	// Supported hash types, ranked from least to most preferred (matching XNU ubc_subr.c).
	static const uint8_t ranked_hash_types[] = {
		CS_HASHTYPE_SHA1,
		CS_HASHTYPE_SHA256_TRUNCATED,
		CS_HASHTYPE_SHA256,
		CS_HASHTYPE_SHA384,
	};
	for (unsigned i = 0; i < sizeof(ranked_hash_types) / sizeof(ranked_hash_types[0]); i++) {
		if (ranked_hash_types[i] == cd->hashType) {
			return (i + 1);
		}
	}
	return 0;
}

// Compute the cdhash from a validated CS_SuperBlob.
static bool
cs_superblob_cdhash(const CS_SuperBlob *sb, size_t size, void *cdhash) {
	const CS_CodeDirectory *best_cd = NULL;
	unsigned best_cd_rank = 0;
	size_t best_cd_size = 0;
	uint32_t count = ntohl(sb->count);
	const size_t min_offset = sizeof(*sb) + (size_t)count * sizeof(CS_BlobIndex);
	for (uint32_t i = 0; i < count; i++) {
		const CS_BlobIndex *index = &sb->index[i];
		uint32_t type = ntohl(index->type);
		uint32_t offset = ntohl(index->offset);
		if (offset < min_offset || offset > size) {
			ERROR("CS_SuperBlob has out-of-bounds CS_BlobIndex");
			return false;
		}
		if (type == CSSLOT_CODEDIRECTORY ||
				(CSSLOT_ALTERNATE_CODEDIRECTORIES <= type && type < CSSLOT_ALTERNATE_CODEDIRECTORY_LIMIT)) {
			const CS_CodeDirectory *cd = (const CS_CodeDirectory *)((const uint8_t *)sb + offset);
			size_t cd_size = cs_codedirectory_validate(cd, size - offset);
			if (cd_size == 0) {
				return false;
			}
			DEBUG_TRACE(2, "CS_CodeDirectory { hashType = %u }", cd->hashType);
			unsigned cd_rank = cs_codedirectory_rank(cd);
			if (cd_rank > best_cd_rank) {
				best_cd = cd;
				best_cd_rank = cd_rank;
				best_cd_size = cd_size;
			}
		}
	}
	if (best_cd == NULL) {
		ERROR("CS_SuperBlob does not have a supported code directory");
		return false;
	}
	return cs_codedirectory_cdhash(best_cd, best_cd_size, cdhash);
}

// Compute the cdhash from a csblob.
static bool
csblob_cdhash(const CS_GenericBlob *blob, size_t size, void *cdhash) {
	if (blob == NULL || size < sizeof(*blob)) {
		ERROR("CSBlob is too small");
		return false;
	}
	uint32_t magic = ntohl(blob->magic);
	uint32_t length = ntohl(blob->length);
	DEBUG_TRACE(2, "CS_GenericBlob { %08x, %u }, size = %zu", magic, length, size);
	if (length < sizeof(*blob) || length > size) {
		ERROR("CSBlob has invalid length");
		return false;
	}
	switch (magic) {
		case CSMAGIC_EMBEDDED_SIGNATURE: {
			size_t sb_len = cs_superblob_validate((const CS_SuperBlob *)blob, length);
			if (sb_len == 0) {
				return false;
			}
			return cs_superblob_cdhash((const CS_SuperBlob *)blob, sb_len, cdhash);
		}
		case CSMAGIC_CODEDIRECTORY: {
			size_t cd_len = cs_codedirectory_validate((const CS_CodeDirectory *)blob, length);
			if (cd_len == 0) {
				return false;
			}
			return cs_codedirectory_cdhash((const CS_CodeDirectory *)blob, cd_len, cdhash);
		}
	}
	ERROR("Unrecognized CSBlob magic 0x%08x", magic);
	return false;
}

// Compute the cdhash for a validated Mach-O slice.
static bool
compute_cdhash_macho(const struct mach_header_host *mh, size_t size, void *cdhash) {
	uint32_t cmdSize = 0;
	const uint8_t *lc_raw = macho_find_load_command(mh, size, LC_CODE_SIGNATURE, &cmdSize);
	if (lc_raw == NULL) {
		ERROR("No code signature");
		return false;
	}
	struct linkedit_data_command cs_cmd;
	if (cmdSize < sizeof(cs_cmd)) {
		ERROR("LC_CODE_SIGNATURE command too small");
		return false;
	}
	memcpy(&cs_cmd, lc_raw, sizeof(cs_cmd));
	if (cs_cmd.dataoff < sizeof(*mh) || cs_cmd.dataoff > size ||
			cs_cmd.datasize == 0 || cs_cmd.datasize > size - cs_cmd.dataoff) {
		ERROR("Invalid code signature bounds");
		return false;
	}
	const uint8_t *cs_data = (const uint8_t *)mh + cs_cmd.dataoff;
	return csblob_cdhash((const CS_GenericBlob *)cs_data, cs_cmd.datasize, cdhash);
}

// Rank a fat slice against a target host (cpuType, cpuSubType).
// Higher rank is preferred; 0 means incompatible.
// Exact (cputype, cpusubtype & ~CPU_SUBTYPE_MASK) match wins; on arm64e/arm64 hosts,
// fall back cleanly to arm64_v8 / arm64_all slices.
static unsigned
fat_slice_rank(cpu_type_t hostType, cpu_subtype_t hostSub,
               cpu_type_t sliceType, cpu_subtype_t sliceSub) {
	cpu_subtype_t maskedHostSub = hostSub & ~CPU_SUBTYPE_MASK;
	cpu_subtype_t maskedSliceSub = sliceSub & ~CPU_SUBTYPE_MASK;
	if (sliceType == hostType && maskedSliceSub == maskedHostSub) {
		return 3;
	}
	if (hostType == CPU_TYPE_ARM64 && sliceType == CPU_TYPE_ARM64) {
		if (maskedSliceSub == CPU_SUBTYPE_ARM64_V8) {
			return 2;
		}
		if (maskedSliceSub == CPU_SUBTYPE_ARM64_ALL) {
			return 1;
		}
	}
	return 0;
}

bool
compute_cdhash_for_arch(const void *file, size_t size,
                        cpu_type_t hostCpuType, cpu_subtype_t hostCpuSubType,
                        void *cdhash) {
	if (file == NULL || cdhash == NULL || size < sizeof(uint32_t)) {
		return false;
	}

	const uint8_t *base = (const uint8_t *)file;
	const uint8_t *sliceBase = base;
	size_t sliceSize = size;

	uint32_t rawMagic = 0;
	memcpy(&rawMagic, base, sizeof(rawMagic));
	uint32_t beMagic = ntohl(rawMagic);

	if (beMagic == FAT_MAGIC) {
		INFO("Found a fat header!\n");
		if (size < sizeof(struct fat_header)) {
			ERROR("Truncated fat header");
			return false;
		}
		struct fat_header fatHeader;
		memcpy(&fatHeader, base, sizeof(fatHeader));
		uint32_t nfat = ntohl(fatHeader.nfat_arch);
		if (nfat == 0 || (size_t)nfat > (size - sizeof(struct fat_header)) / sizeof(struct fat_arch)) {
			ERROR("Invalid nfat_arch count %u", nfat);
			return false;
		}
		size_t headerBytes = sizeof(struct fat_header) + (size_t)nfat * sizeof(struct fat_arch);

		unsigned bestRank = 0;
		size_t bestOffset = 0;
		size_t bestSize = 0;
		for (uint32_t i = 0; i < nfat; i++) {
			struct fat_arch arch;
			memcpy(&arch, base + sizeof(struct fat_header) + (size_t)i * sizeof(struct fat_arch), sizeof(arch));
			uint32_t off = ntohl(arch.offset);
			uint32_t sz = ntohl(arch.size);
			if ((size_t)off < headerBytes || (size_t)off > size || sz == 0 || (size_t)sz > size - (size_t)off) {
				ERROR("Fat slice %u out of bounds", i);
				return false;
			}
			cpu_type_t cpuType = (cpu_type_t)ntohl((uint32_t)arch.cputype);
			cpu_subtype_t cpuSubType = (cpu_subtype_t)ntohl((uint32_t)arch.cpusubtype);
			unsigned rank = fat_slice_rank(hostCpuType, hostCpuSubType, cpuType, cpuSubType);
			if (rank > bestRank) {
				bestRank = rank;
				bestOffset = off;
				bestSize = sz;
			}
		}

		if (bestRank == 0) {
			ERROR("Arch not found in fat header");
			return false;
		}

		sliceBase = base + bestOffset;
		sliceSize = bestSize;
		INFO("Matched fat slice offset=%zu size=%zu rank=%u", bestOffset, sliceSize, bestRank);
	}
#ifdef FAT_MAGIC_64
	else if (beMagic == FAT_MAGIC_64) {
		INFO("Found a 64-bit fat header!\n");
		if (size < sizeof(struct fat_header)) {
			ERROR("Truncated fat64 header");
			return false;
		}
		struct fat_header fatHeader;
		memcpy(&fatHeader, base, sizeof(fatHeader));
		uint32_t nfat = ntohl(fatHeader.nfat_arch);
		if (nfat == 0 || (size_t)nfat > (size - sizeof(struct fat_header)) / sizeof(struct fat_arch_64)) {
			ERROR("Invalid fat64 nfat_arch count %u", nfat);
			return false;
		}
		size_t headerBytes = sizeof(struct fat_header) + (size_t)nfat * sizeof(struct fat_arch_64);

		unsigned bestRank = 0;
		size_t bestOffset = 0;
		size_t bestSize = 0;
		for (uint32_t i = 0; i < nfat; i++) {
			struct fat_arch_64 arch;
			memcpy(&arch, base + sizeof(struct fat_header) + (size_t)i * sizeof(struct fat_arch_64), sizeof(arch));
			uint64_t off = OSSwapBigToHostInt64(arch.offset);
			uint64_t sz = OSSwapBigToHostInt64(arch.size);
			if (off < headerBytes || off > size || sz == 0 || sz > size - off) {
				ERROR("Fat64 slice %u out of bounds", i);
				return false;
			}
			cpu_type_t cpuType = (cpu_type_t)ntohl((uint32_t)arch.cputype);
			cpu_subtype_t cpuSubType = (cpu_subtype_t)ntohl((uint32_t)arch.cpusubtype);
			unsigned rank = fat_slice_rank(hostCpuType, hostCpuSubType, cpuType, cpuSubType);
			if (rank > bestRank) {
				bestRank = rank;
				bestOffset = (size_t)off;
				bestSize = (size_t)sz;
			}
		}

		if (bestRank == 0) {
			ERROR("Arch not found in fat64 header");
			return false;
		}

		sliceBase = base + bestOffset;
		sliceSize = bestSize;
		INFO("Matched fat64 slice offset=%zu size=%zu rank=%u", bestOffset, sliceSize, bestRank);
	}
#endif

	const struct mach_header_host *mh = (const struct mach_header_host *)sliceBase;
	if (macho_identify(mh, sliceSize)) {
		if (!macho_validate(mh, sliceSize)) {
			ERROR("Bad Mach-O file");
			return false;
		}
		return compute_cdhash_macho(mh, sliceSize, cdhash);
	}
	ERROR("Unrecognized file format");
	return false;
}

bool
compute_cdhash(const void *file, size_t size, void *cdhash) {
	const struct mach_header_host *mainMachHeader =
		(const struct mach_header_host *)_dyld_get_image_header(0);
	if (mainMachHeader == NULL) {
		return false;
	}
	return compute_cdhash_for_arch(file, size,
		mainMachHeader->cputype, mainMachHeader->cpusubtype, cdhash);
}

bool
find_cdhash(const char *path, amfid_cdhash_t *cdhash) {
	if (path == NULL || cdhash == NULL) {
		return false;
	}

	bool success = false;
	int fd = open(path, O_RDONLY);
	if (fd < 0) {
		ERROR("Could not open \"%s\"", path);
		goto fail_0;
	}

	struct stat st;
	if (fstat(fd, &st) != 0) {
		ERROR("Could not get the size of \"%s\"", path);
		goto fail_1;
	}
	if (!S_ISREG(st.st_mode) || st.st_size <= 0) {
		ERROR("Not a non-empty regular file: \"%s\"", path);
		goto fail_1;
	}

	size_t size = (size_t)st.st_size;
	DEBUG_TRACE(2, "Mapping %s size %zu", path, size);
	void *file = mmap(NULL, size, PROT_READ, MAP_PRIVATE, fd, 0);
	if (file == MAP_FAILED) {
		ERROR("Could not map \"%s\"", path);
		goto fail_1;
	}

	success = compute_cdhash(file, size, cdhash);

	munmap(file, size);
fail_1:
	close(fd);
fail_0:
	return success;
}
