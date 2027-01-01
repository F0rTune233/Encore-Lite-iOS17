// See StringSpan.swift. A string is given by its address, in the register for `self`; a Span is a pointer and a count.
struct span { const void *start; long count; };
extern struct span encore_string_bytes(const void *) __attribute__((swiftcall));
extern struct span encore_substring_bytes(const void *) __attribute__((swiftcall));
#define GIVEN const void *text __attribute__((swift_context))
__attribute__((visibility("default"), swiftcall)) struct span encoreStringSpan(GIVEN) __asm__("_$sSS8UTF8ViewV4spans4SpanVys5UInt8VGvg");
__attribute__((swiftcall)) struct span encoreStringSpan(GIVEN) { return encore_string_bytes(text); }
__attribute__((visibility("default"), swiftcall)) struct span encoreSubstringSpan(GIVEN) __asm__("_$sSs8UTF8ViewV4spans4SpanVys5UInt8VGvg");
__attribute__((swiftcall)) struct span encoreSubstringSpan(GIVEN) { return encore_substring_bytes(text); }
