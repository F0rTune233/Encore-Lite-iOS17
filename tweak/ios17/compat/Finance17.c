// Bank data came to FinanceKit with iOS 17.4. On iOS 17.0 FinanceStore.DataType
// is a resilient 1-case no-payload enum (.orders only), so its value witness
// table reports size == 0: destructiveInjectEnumTag is a no-op and getEnumTag
// unconditionally returns 0 regardless of the FWC tag constant. Both .orders
// and .financialData therefore arrive as an empty 0-byte stack address in `type`
// (dereferencing `type` would read uninitialized stack memory) and are genuinely
// indistinguishable at runtime. Forwarding to native FinanceKit would treat
// .financialData as .orders and send callers into missing iOS 17.4 banking APIs.
// Instead, apps that import .financialData receive `false` here (while
// tweak/patcher/rewrite.cpp leaves apps that only use .orders on iOS 17.0's
// native FinanceStore.isDataAvailable(_:)).
#include <stdbool.h>
#include <stdint.h>
__attribute__((visibility("default"))) extern const uint32_t encoreFinancialData __asm__("_$s10FinanceKit0A5StoreC8DataTypeO09financialD0yA2EmFWC");
const uint32_t encoreFinancialData = 0;
__attribute__((visibility("default"))) bool encoreFinanceAvailable(const void *type) __asm__("_$s10FinanceKit0A5StoreC15isDataAvailableySbAC0E4TypeOFZ");
bool encoreFinanceAvailable(const void *type) {
    (void)type;
    return false;
}
