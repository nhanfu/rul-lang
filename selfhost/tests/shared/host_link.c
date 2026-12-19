#include <stdio.h>
#include "rul_v11_test.h"

int main(void) {
    rul_abi_result_t r = rul_add_i64(200, 22);
    if (r.status != RUL_ABI_OK || r.reserved != 0 || r.bits != 222ULL) {
        fprintf(stderr, "direct -l link call failed: status=%d bits=%llu\n", r.status, (unsigned long long)r.bits);
        return 1;
    }
    rul_abi_result_t t = rul_trap_div72(10, 0);
    if (t.status != RUL_TRAP_INT_DIV_ERR || t.reserved != 0 || t.bits != 0ULL) {
        fprintf(stderr, "direct -l trap failed: status=%d\n", t.status);
        return 2;
    }
    printf("DIRECT_LINK_OK\n");
    return 0;
}
