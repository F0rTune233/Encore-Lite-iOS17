/* ldid - (Mach-O) Link-Loader Identity Editor
 * Copyright (C) 2007-2012 Jay Freeman (saurik)

 * This program is free software: you can redistribute it and/or modify
 * it under the terms of the GNU Affero General Public License as published by
 * the Free Software Foundation, either version 3 of the License, or
 * (at your option) any later version.

 * This program is distributed in the hope that it will be useful,
 * but WITHOUT ANY WARRANTY; without even the implied warranty of
 * MERCHANTABILITY or FITNESS FOR A PARTICULAR PURPOSE.  See the
 * GNU Affero General Public License for more details.

 * You should have received a copy of the GNU Affero General Public License
 * along with this program.  If not, see <http://www.gnu.org/licenses/>.
**/

#include "dump.h"

#include <arpa/inet.h>
#include <fcntl.h>
#include <libkern/OSByteOrder.h>
#include <mach/machine.h>
#include <stdint.h>
#include <string.h>
#include <sys/mman.h>
#include <sys/stat.h>
#include <unistd.h>

#ifdef DUMP_TEST
#include <stdio.h>
#endif

#include <vector>

#ifndef CPU_SUBTYPE_ARM64_ALL
#define CPU_SUBTYPE_ARM64_ALL ((cpu_subtype_t)0)
#endif
#ifndef CPU_SUBTYPE_ARM64_V8
#define CPU_SUBTYPE_ARM64_V8  ((cpu_subtype_t)1)
#endif
#ifndef CPU_SUBTYPE_ARM64E
#define CPU_SUBTYPE_ARM64E    ((cpu_subtype_t)2)
#endif

namespace {

constexpr uint32_t kFatMagic = 0xcafebabeU;
constexpr uint32_t kFatCigam = 0xbebafecaU;
constexpr uint32_t kFatMagic64 = 0xcafebabfU;
constexpr uint32_t kFatCigam64 = 0xbfbafecaU;
constexpr uint32_t kMhMagic = 0xfeedfaceU;
constexpr uint32_t kMhCigam = 0xcefaedfeU;
constexpr uint32_t kMhMagic64 = 0xfeedfacfU;
constexpr uint32_t kMhCigam64 = 0xcffaedfeU;
constexpr uint32_t kMhExecute = 0x2U;
constexpr uint32_t kMhDylib = 0x6U;
constexpr uint32_t kMhBundle = 0x8U;
constexpr uint32_t kLcCodeSignature = 0x1dU;

constexpr uint32_t kCsMagicEmbeddedSignature = 0xfade0cc0U;
constexpr uint32_t kCsMagicEmbeddedEntitlements = 0xfade7171U;
constexpr uint32_t kCsMagicEmbeddedDerEntitlements = 0xfade7172U;
constexpr uint32_t kCsSlotEntitlements = 5U;
constexpr uint32_t kCsSlotDerEntitlements = 7U;

constexpr uint32_t kMaxFatArches = 0x1000U;
constexpr uint32_t kMaxSuperBlobSlots = 0x10000U;

struct __attribute__((packed)) FatHeaderRaw {
	uint32_t magic;
	uint32_t nfat_arch;
};

struct __attribute__((packed)) FatArchRaw {
	uint32_t cputype;
	uint32_t cpusubtype;
	uint32_t offset;
	uint32_t size;
	uint32_t align;
};

struct __attribute__((packed)) FatArch64Raw {
	uint32_t cputype;
	uint32_t cpusubtype;
	uint64_t offset;
	uint64_t size;
	uint32_t align;
	uint32_t reserved;
};

struct __attribute__((packed)) MachHeaderRaw {
	uint32_t magic;
	uint32_t cputype;
	uint32_t cpusubtype;
	uint32_t filetype;
	uint32_t ncmds;
	uint32_t sizeofcmds;
	uint32_t flags;
};

struct __attribute__((packed)) LoadCommandRaw {
	uint32_t cmd;
	uint32_t cmdsize;
};

struct __attribute__((packed)) LinkeditDataCommandRaw {
	uint32_t cmd;
	uint32_t cmdsize;
	uint32_t dataoff;
	uint32_t datasize;
};

struct __attribute__((packed)) BlobRaw {
	uint32_t magic;
	uint32_t length;
};

struct __attribute__((packed)) BlobIndexRaw {
	uint32_t type;
	uint32_t offset;
};

struct __attribute__((packed)) SuperBlobRaw {
	BlobRaw blob;
	uint32_t count;
};

static uint32_t ReadBE32(uint32_t value) {
	return ntohl(value);
}

static unsigned RankSliceForIOS17(uint32_t cputype, uint32_t cpusubtype) {
	if (cputype == static_cast<uint32_t>(CPU_TYPE_ARM64)) {
		uint32_t sub = cpusubtype & ~static_cast<uint32_t>(CPU_SUBTYPE_MASK);
		if (sub == static_cast<uint32_t>(CPU_SUBTYPE_ARM64E)) {
			return 4;
		}
		if (sub == static_cast<uint32_t>(CPU_SUBTYPE_ARM64_V8)) {
			return 3;
		}
		if (sub == static_cast<uint32_t>(CPU_SUBTYPE_ARM64_ALL)) {
			return 2;
		}
		return 1;
	}
	return 0;
}

class Data {
  private:
	const uint8_t *base_;
	size_t size_;

  protected:
	bool swapped_;

  public:
	Data(const void *base, size_t size) :
		base_(static_cast<const uint8_t *>(base)),
		size_(size),
		swapped_(false)
	{
	}

	uint32_t Swap(uint32_t value) const {
		return swapped_ ? OSSwapInt32(value) : value;
	}

	uint64_t Swap64(uint64_t value) const {
		return swapped_ ? OSSwapInt64(value) : value;
	}

	const uint8_t *GetBase() const {
		return base_;
	}

	size_t GetSize() const {
		return size_;
	}
};

class MachHeader : public Data {
  private:
	bool bits64_;
	size_t header_size_;
	uint32_t ncmds_;
	uint32_t sizeofcmds_;

  public:
	MachHeader(const void *base, size_t size) :
		Data(base, size),
		bits64_(false),
		header_size_(0),
		ncmds_(0),
		sizeofcmds_(0)
	{
		if (base == NULL || size < sizeof(MachHeaderRaw)) {
			throw "truncated Mach-O header";
		}

		MachHeaderRaw hdr;
		memcpy(&hdr, base, sizeof(hdr));

		switch (hdr.magic) {
			case kMhCigam:
				swapped_ = true;
				bits64_ = false;
				break;
			case kMhMagic:
				swapped_ = false;
				bits64_ = false;
				break;
			case kMhCigam64:
				swapped_ = true;
				bits64_ = true;
				break;
			case kMhMagic64:
				swapped_ = false;
				bits64_ = true;
				break;
			default:
				throw "unknown Mach-O magic";
		}

		header_size_ = bits64_ ? (sizeof(MachHeaderRaw) + sizeof(uint32_t)) : sizeof(MachHeaderRaw);
		if (size < header_size_) {
			throw "truncated 64-bit Mach-O header";
		}

		uint32_t filetype = Swap(hdr.filetype);
		if (filetype != kMhExecute && filetype != kMhDylib && filetype != kMhBundle) {
			throw "bad Mach-O file type";
		}

		ncmds_ = Swap(hdr.ncmds);
		sizeofcmds_ = Swap(hdr.sizeofcmds);
		if (sizeofcmds_ > size - header_size_) {
			throw "Mach-O load commands exceed slice bounds";
		}
	}

	size_t GetHeaderSize() const {
		return header_size_;
	}

	std::vector<const LoadCommandRaw *> GetLoadCommands() const {
		std::vector<const LoadCommandRaw *> load_commands;
		const uint8_t *lc_base = GetBase() + header_size_;
		size_t offset = 0;
		size_t limit = sizeofcmds_;

		for (uint32_t cmd = 0; cmd < ncmds_; ++cmd) {
			if (limit - offset < sizeof(LoadCommandRaw)) {
				throw "truncated load command";
			}
			LoadCommandRaw lc;
			memcpy(&lc, lc_base + offset, sizeof(lc));
			uint32_t cmdsize = Swap(lc.cmdsize);
			if (cmdsize < sizeof(LoadCommandRaw) || cmdsize > limit - offset) {
				throw "invalid load command size";
			}
			load_commands.push_back(reinterpret_cast<const LoadCommandRaw *>(lc_base + offset));
			offset += cmdsize;
		}

		return load_commands;
	}
};

class FatHeader : public Data {
  private:
	std::vector<MachHeader> mach_headers_;

  public:
	FatHeader(const void *base, size_t size) :
		Data(base, size)
	{
		if (base == NULL || size < sizeof(uint32_t)) {
			throw "file too small";
		}

		uint32_t raw_magic = 0;
		memcpy(&raw_magic, base, sizeof(raw_magic));

		if (raw_magic == kFatMagic || raw_magic == kFatCigam) {
			swapped_ = (raw_magic == kFatCigam);
			if (size < sizeof(FatHeaderRaw)) {
				throw "truncated fat header";
			}
			FatHeaderRaw fh;
			memcpy(&fh, base, sizeof(fh));
			uint32_t nfat = Swap(fh.nfat_arch);
			if (nfat == 0 || nfat > kMaxFatArches ||
					static_cast<size_t>(nfat) > (size - sizeof(FatHeaderRaw)) / sizeof(FatArchRaw)) {
				throw "invalid fat arch count";
			}
			size_t header_bytes = sizeof(FatHeaderRaw) + static_cast<size_t>(nfat) * sizeof(FatArchRaw);

			bool found = false;
			unsigned best_rank = 0;
			size_t best_offset = 0;
			size_t best_size = 0;

			for (uint32_t i = 0; i < nfat; ++i) {
				FatArchRaw fa;
				memcpy(&fa, GetBase() + sizeof(FatHeaderRaw) + static_cast<size_t>(i) * sizeof(FatArchRaw), sizeof(fa));
				uint32_t arch_offset = Swap(fa.offset);
				uint32_t arch_size = Swap(fa.size);
				if (arch_offset < header_bytes || static_cast<size_t>(arch_offset) > size ||
						arch_size == 0 || static_cast<size_t>(arch_size) > size - static_cast<size_t>(arch_offset)) {
					throw "fat slice out of bounds";
				}
				unsigned rank = RankSliceForIOS17(Swap(fa.cputype), Swap(fa.cpusubtype));
				if (!found || rank > best_rank) {
					found = true;
					best_rank = rank;
					best_offset = arch_offset;
					best_size = arch_size;
				}
			}

			if (!found) {
				throw "no usable fat slice";
			}
			mach_headers_.push_back(MachHeader(GetBase() + best_offset, best_size));
		} else if (raw_magic == kFatMagic64 || raw_magic == kFatCigam64) {
			swapped_ = (raw_magic == kFatCigam64);
			if (size < sizeof(FatHeaderRaw)) {
				throw "truncated fat64 header";
			}
			FatHeaderRaw fh;
			memcpy(&fh, base, sizeof(fh));
			uint32_t nfat = Swap(fh.nfat_arch);
			if (nfat == 0 || nfat > kMaxFatArches ||
					static_cast<size_t>(nfat) > (size - sizeof(FatHeaderRaw)) / sizeof(FatArch64Raw)) {
				throw "invalid fat64 arch count";
			}
			size_t header_bytes = sizeof(FatHeaderRaw) + static_cast<size_t>(nfat) * sizeof(FatArch64Raw);

			bool found = false;
			unsigned best_rank = 0;
			size_t best_offset = 0;
			size_t best_size = 0;

			for (uint32_t i = 0; i < nfat; ++i) {
				FatArch64Raw fa;
				memcpy(&fa, GetBase() + sizeof(FatHeaderRaw) + static_cast<size_t>(i) * sizeof(FatArch64Raw), sizeof(fa));
				uint64_t arch_offset = Swap64(fa.offset);
				uint64_t arch_size = Swap64(fa.size);
				if (arch_offset < header_bytes || arch_offset > size ||
						arch_size == 0 || arch_size > size - arch_offset) {
					throw "fat64 slice out of bounds";
				}
				unsigned rank = RankSliceForIOS17(Swap(fa.cputype), Swap(fa.cpusubtype));
				if (!found || rank > best_rank) {
					found = true;
					best_rank = rank;
					best_offset = static_cast<size_t>(arch_offset);
					best_size = static_cast<size_t>(arch_size);
				}
			}

			if (!found) {
				throw "no usable fat64 slice";
			}
			mach_headers_.push_back(MachHeader(GetBase() + best_offset, best_size));
		} else {
			mach_headers_.push_back(MachHeader(base, size));
		}
	}

	const std::vector<MachHeader> &GetMachHeaders() const {
		return mach_headers_;
	}
};

static void *mapFile(const char *path, size_t *psize) {
	if (path == NULL || psize == NULL) {
		return NULL;
	}
	int fd = open(path, O_RDONLY);
	if (fd == -1) {
		return NULL;
	}

	void *base = NULL;
	struct stat st;
	if (fstat(fd, &st) == 0 && S_ISREG(st.st_mode) && st.st_size > 0) {
		size_t size = static_cast<size_t>(st.st_size);
		base = mmap(NULL, size, PROT_READ, MAP_PRIVATE, fd, 0);
		if (base == MAP_FAILED) {
			base = NULL;
		} else {
			*psize = size;
		}
	}

	close(fd);
	return base;
}

}  // namespace

#ifdef DEBUG
CFStringRef entErrorString(int code) {
	static CFStringRef strings[] = {
		CFSTR("success"),
		CFSTR("argument is null"),
		CFSTR("file read error"),
		CFSTR("malformed Mach-O file"),
		CFSTR("unknown error")
	};
	if (code >= kCopyEntSuccess && code < kCopyEntUnknown) {
		return strings[code];
	}
	return strings[kCopyEntUnknown];
}
#endif

int copyEntitlementDataFromFile(const char *path, CFMutableDataRef output) {
	if (path == NULL || output == NULL) {
		return kCopyEntArgumentNull;
	}

	size_t size = 0;
	void *base = mapFile(path, &size);
	if (base == NULL) {
		return kCopyEntMapFail;
	}

	int result = kCopyEntUnknown;
	try {
		FatHeader fat_header(base, size);

		for (const MachHeader &mach_header : fat_header.GetMachHeaders()) {
			for (const LoadCommandRaw *load_command : mach_header.GetLoadCommands()) {
				LoadCommandRaw lc;
				memcpy(&lc, load_command, sizeof(lc));
				if (mach_header.Swap(lc.cmd) != kLcCodeSignature) {
					continue;
				}
				uint32_t cmdsize = mach_header.Swap(lc.cmdsize);
				if (cmdsize < sizeof(LinkeditDataCommandRaw)) {
					throw "truncated LC_CODE_SIGNATURE";
				}

				LinkeditDataCommandRaw sig;
				memcpy(&sig, load_command, sizeof(sig));
				uint32_t dataoff = mach_header.Swap(sig.dataoff);
				uint32_t datasize = mach_header.Swap(sig.datasize);
				size_t slice_size = mach_header.GetSize();

				if (dataoff < mach_header.GetHeaderSize() ||
						static_cast<size_t>(dataoff) > slice_size ||
						static_cast<size_t>(datasize) > slice_size - static_cast<size_t>(dataoff)) {
					throw "code signature out of bounds";
				}
				if (datasize < sizeof(SuperBlobRaw)) {
					throw "truncated SuperBlob";
				}

				const uint8_t *blob = mach_header.GetBase() + dataoff;
				SuperBlobRaw super;
				memcpy(&super, blob, sizeof(super));
				if (ReadBE32(super.blob.magic) != kCsMagicEmbeddedSignature) {
					throw "bad SuperBlob magic";
				}
				uint32_t sb_length = ReadBE32(super.blob.length);
				if (sb_length < sizeof(SuperBlobRaw) || sb_length > datasize) {
					throw "invalid SuperBlob length";
				}
				uint32_t sb_count = ReadBE32(super.count);
				if (sb_count >= kMaxSuperBlobSlots ||
						static_cast<size_t>(sb_count) > (static_cast<size_t>(sb_length) - sizeof(SuperBlobRaw)) / sizeof(BlobIndexRaw)) {
					throw "invalid SuperBlob count";
				}

				size_t min_offset = sizeof(SuperBlobRaw) + static_cast<size_t>(sb_count) * sizeof(BlobIndexRaw);
				const uint8_t *xml_payload = NULL;
				size_t xml_payload_len = 0;

				for (uint32_t index = 0; index < sb_count; ++index) {
					BlobIndexRaw entry;
					memcpy(&entry, blob + sizeof(SuperBlobRaw) + static_cast<size_t>(index) * sizeof(BlobIndexRaw), sizeof(entry));
					uint32_t slot_type = ReadBE32(entry.type);
					uint32_t slot_offset = ReadBE32(entry.offset);

					if (static_cast<size_t>(slot_offset) < min_offset ||
							static_cast<size_t>(slot_offset) > static_cast<size_t>(sb_length)) {
						throw "SuperBlob index offset out of bounds";
					}

					if (slot_type == kCsSlotEntitlements) {
						if (static_cast<size_t>(sb_length) - static_cast<size_t>(slot_offset) < sizeof(BlobRaw)) {
							throw "truncated entitlements blob";
						}
						BlobRaw ent_hdr;
						memcpy(&ent_hdr, blob + slot_offset, sizeof(ent_hdr));
						if (ReadBE32(ent_hdr.magic) != kCsMagicEmbeddedEntitlements) {
							throw "bad entitlements blob magic";
						}
						uint32_t ent_len = ReadBE32(ent_hdr.length);
						if (ent_len < sizeof(BlobRaw) ||
								static_cast<size_t>(ent_len) > static_cast<size_t>(sb_length) - static_cast<size_t>(slot_offset)) {
							throw "invalid entitlements blob length";
						}
						if (xml_payload == NULL) {
							xml_payload = blob + slot_offset + sizeof(BlobRaw);
							xml_payload_len = static_cast<size_t>(ent_len) - sizeof(BlobRaw);
						}
					} else if (slot_type == kCsSlotDerEntitlements) {
						if (static_cast<size_t>(sb_length) - static_cast<size_t>(slot_offset) < sizeof(BlobRaw)) {
							throw "truncated DER entitlements blob";
						}
						BlobRaw der_hdr;
						memcpy(&der_hdr, blob + slot_offset, sizeof(der_hdr));
						if (ReadBE32(der_hdr.magic) != kCsMagicEmbeddedDerEntitlements) {
							throw "bad DER entitlements blob magic";
						}
						uint32_t der_len = ReadBE32(der_hdr.length);
						if (der_len < sizeof(BlobRaw) ||
								static_cast<size_t>(der_len) > static_cast<size_t>(sb_length) - static_cast<size_t>(slot_offset)) {
							throw "invalid DER entitlements blob length";
						}
					}
				}

				if (xml_payload != NULL && xml_payload_len > 0 && xml_payload_len <= static_cast<size_t>(INT32_MAX)) {
					CFDataAppendBytes(output, xml_payload, static_cast<CFIndex>(xml_payload_len));
				}

				result = kCopyEntSuccess;
				goto cleanup;
			}
		}
	} catch (const char *exception) {
#ifdef DEBUG
		if (exception != NULL) {
			CFLog(kCFLogLevelWarning, CFSTR("failed to process binary: %s"), exception);
		}
#else
		(void)exception;
#endif
		result = kCopyEntMachO;
	} catch (...) {
		result = kCopyEntUnknown;
	}

cleanup:
	munmap(base, size);
	return result;
}

#ifdef DUMP_TEST
int main(int argc, const char *argv[]) {
	if (argc < 2) {
		fprintf(stderr, "%s: missing arguments\n", argv[0]);
		return 1;
	}
	CFMutableDataRef data = CFDataCreateMutable(NULL, 0);
	int ret = copyEntitlementDataFromFile(argv[1], data);
	if (ret == kCopyEntSuccess) {
		CFStringRef str = CFStringCreateFromExternalRepresentation(NULL, data,
			kCFStringEncodingUTF8);
		if (str != NULL) {
			CFShow(str);
			CFRelease(str);
		}
	} else {
#ifdef DEBUG
		CFLog(kCFLogLevelError, CFSTR("failed to dump (%@)"), entErrorString(ret));
#else
		fprintf(stderr, "%s: failed to dump (error %d)\n", argv[0], ret);
#endif
	}
	CFRelease(data);
	return 0;
}
#endif
