/* SPDX-License-Identifier: GPL-2.0-or-later
 * An inline constant buffer: the shader builds its V# from the program counter and ORs the stride
 * into dword 1. The binding must keep that stride, or an indexed load reads record 0 for every
 * index (the depth of field weights of The Last of Us Remastered, wrong colours while aiming). */
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include "gcn_recompiler.h"

#define CODE_ADDR 0x10000ull
#define TABLE_OFFSET 0x100u
#define RECORDS 16u
#define WORD3 (4 | (5 << 3) | (6 << 6) | (7 << 9) | (7 << 12) | (14 << 15)) /* xyzw, float, 32_32_32_32 */

static gcn_shader* Compile(uint32_t dw1_bits) {
    const uint32_t or_dw1[] = {0x880101FFu, dw1_bits}; /* s_or_b32 s1, dw1_bits, s1 */
    const uint32_t nops[] = {0xBF800000u, 0xBF800000u};
    const uint32_t* mid = dw1_bits ? or_dw1 : nops;
    const uint32_t code[] = {
        0xBE801F00u,                /* s_getpc_b64 s[0:1]                                  */
        0x800000FFu, TABLE_OFFSET,  /* s_add_u32 s0, TABLE_OFFSET, s0                      */
        0x82010180u,                /* s_addc_u32 s1, 0, s1                                */
        mid[0], mid[1],
        0xBE8203FFu, RECORDS,       /* s_mov_b32 s2, RECORDS                               */
        0xBE8303FFu, WORD3,         /* s_mov_b32 s3, WORD3                                 */
        0x340A0082u,                /* v_lshlrev_b32 v5, 2, v0                             */
        0xE00C2000u, 0x80000100u,   /* buffer_load_format_xyzw v[1:4], v0, s[0:3], 0 idxen */
        0xBF8C0F70u,                /* s_waitcnt vmcnt(0)                                  */
        0xE0701000u, 0x80010105u,   /* buffer_store_dword v1, v5, s[4:7], 0 offen          */
        0xBF810000u,                /* s_endpgm                                            */
    };
    gcn_runtime_info rt;
    gcn_compile_desc d;
    gcn_shader* sh = NULL;
    char err[256];
    memset(&rt, 0, sizeof(rt));
    memset(&d, 0, sizeof(d));
    rt.hw_stage = GCN_HW_CS;
    rt.sw_stage = GCN_SW_COMPUTE;
    rt.num_allocated_vgprs = 8;
    rt.num_user_data = 8;
    rt.cs.workgroup_size[0] = 64;
    rt.cs.workgroup_size[1] = rt.cs.workgroup_size[2] = 1;
    d.hw_stage = GCN_HW_CS;
    d.sw_stage = GCN_SW_COMPUTE;
    d.code = code;
    d.code_size = sizeof(code);
    d.code_addr = CODE_ADDR;
    d.user_data[4] = 0x600000;
    d.user_data[6] = 4096;
    d.user_data[7] = 4 | (5 << 3) | (6 << 6) | (7 << 9) | (4 << 12) | (4 << 15);
    d.runtime = &rt;
    d.flags = GCN_COMPILE_EMIT_MSL | GCN_COMPILE_ALLOW_NO_FOOTER;
    if (gcn_compile(&d, &sh, err, sizeof(err)) != GCN_OK) {
        fprintf(stderr, "FAIL: compile: %s\n", err);
        exit(1);
    }
    return sh;
}

static int Check(uint32_t dw1_bits, uint32_t stride) {
    gcn_shader* sh = Compile(dw1_bits);
    const uint32_t flat[256] = {0};
    int found = 0, bad = 0;
    gcn_buffer_binding b;
    for (uint32_t i = 0; gcn_shader_get_buffer(sh, i, &b); i++) {
        if (b.post_op != GCN_POSTOP_OFFSET_BY_PROGRAM_BASE) continue;
        uint32_t v[4] = {0};
        found = 1;
        const bool ok = gcn_shader_fetch_buffer_sharp(sh, i, flat, CODE_ADDR, v);
        const uint64_t base = v[0] | (uint64_t)(v[1] & 0xFFFu) << 32;
        const uint32_t got = (v[1] >> 16) & 0x3FFFu;
        if (!ok || got != stride || base != CODE_ADDR + 4 + TABLE_OFFSET || v[2] != RECORDS || v[3] != WORD3) {
            fprintf(stderr, "FAIL: OR'd bits 0x%x: ok %d stride %u (expected %u) base 0x%llx records %u word3 0x%x\n",
                    dw1_bits, ok, got, stride, (unsigned long long)base, v[2], v[3]);
            bad = 1;
        }
    }
    if (!found) fprintf(stderr, "FAIL: no inline constant buffer was recognised\n");
    gcn_shader_destroy(sh);
    return found && !bad;
}

int main(void) {
    const int with = Check(16u << 16, 16);   /* the game's table: 16-byte records */
    const int without = Check(0, 0);         /* no OR: as before */
    if (!with || !without) return 1;
    puts("inline V#: the OR'd stride is kept");
    return 0;
}
