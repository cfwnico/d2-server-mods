const std = @import("std");
const win = std.os.windows;
const logger = @import("logger.zig");

pub const DWORD = u32;
pub const BOOL = i32;

extern "kernel32" fn VirtualProtect(
    lpAddress: ?*anyopaque,
    dwSize: usize,
    flNewProtect: u32,
    lpflOldProtect: *u32,
) callconv(.winapi) win.BOOL;

pub const PAGE_EXECUTE_READWRITE: u32 = 0x40;

// 1.14d Game.exe memory addresses
// Blizzard's 256-byte command line assert: 0x00405755 (2 bytes: 7C 1F -> EB 1F)
pub const ADDR_CMDLINE_ASSERT: usize = 0x00405755;

// MONSTERUNIQUE_UMod25_ManaSteal (in 1.14d Game.exe, function starts at 0x005A1F90)
// Buggy SHL instructions that multiply min/max mana drain by 256 prematurely:
// 0x005A20BF: C1 E6 08 (shl esi, 8)
// 0x005A20D7: C1 E7 08 (shl edi, 8)
pub const ADDR_MANA_BURN_SHL_MIN: usize = 0x005A20BF;
pub const ADDR_MANA_BURN_SHL_MAX: usize = 0x005A20D7;

pub const ORIG_SHL_MIN_BYTES: [3]u8 = [_]u8{ 0xC1, 0xE6, 0x08 };
pub const ORIG_SHL_MAX_BYTES: [3]u8 = [_]u8{ 0xC1, 0xE7, 0x08 };
pub const NOP_BYTES: [3]u8 = [_]u8{ 0x90, 0x90, 0x90 };

/// Bypass Blizzard's 256-byte command line assertion at 0x00405755
pub fn patchCommandLineAssert() bool {
    var old_protect: u32 = 0;
    const target: [*]u8 = @ptrFromInt(ADDR_CMDLINE_ASSERT);

    if (VirtualProtect(target, 2, PAGE_EXECUTE_READWRITE, &old_protect) == .FALSE) {
        return false;
    }

    target[0] = 0xEB; // JMP rel8
    target[1] = 0x1F;

    var dummy: u32 = 0;
    _ = VirtualProtect(target, 2, old_protect, &dummy);
    return true;
}

/// Applies the 6-byte NOP patch to remove the redundant 256x bit-shifts
pub fn applyManaBurnFix() bool {
    const ptr_min: [*]u8 = @ptrFromInt(ADDR_MANA_BURN_SHL_MIN);
    const ptr_max: [*]u8 = @ptrFromInt(ADDR_MANA_BURN_SHL_MAX);

    // Verify original bytes before touching memory
    if (!std.mem.eql(u8, ptr_min[0..3], &ORIG_SHL_MIN_BYTES)) {
        logger.logMsg("ERROR: Byte mismatch at 0x{X:08}! Expected C1 E6 08, found {X:02} {X:02} {X:02}\n", .{
            ADDR_MANA_BURN_SHL_MIN,
            ptr_min[0],
            ptr_min[1],
            ptr_min[2],
        });
        return false;
    }

    if (!std.mem.eql(u8, ptr_max[0..3], &ORIG_SHL_MAX_BYTES)) {
        logger.logMsg("ERROR: Byte mismatch at 0x{X:08}! Expected C1 E7 08, found {X:02} {X:02} {X:02}\n", .{
            ADDR_MANA_BURN_SHL_MAX,
            ptr_max[0],
            ptr_max[1],
            ptr_max[2],
        });
        return false;
    }

    // Patch 1: NOP out shl esi, 8 at 0x005A20BF
    var old_protect: u32 = 0;
    if (VirtualProtect(ptr_min, 3, PAGE_EXECUTE_READWRITE, &old_protect) == .FALSE) {
        logger.logMsg("ERROR: VirtualProtect failed for 0x{X:08}\n", .{ADDR_MANA_BURN_SHL_MIN});
        return false;
    }
    @memcpy(ptr_min[0..3], &NOP_BYTES);
    var dummy: u32 = 0;
    _ = VirtualProtect(ptr_min, 3, old_protect, &dummy);

    // Patch 2: NOP out shl edi, 8 at 0x005A20D7
    if (VirtualProtect(ptr_max, 3, PAGE_EXECUTE_READWRITE, &old_protect) == .FALSE) {
        logger.logMsg("ERROR: VirtualProtect failed for 0x{X:08}\n", .{ADDR_MANA_BURN_SHL_MAX});
        return false;
    }
    @memcpy(ptr_max[0..3], &NOP_BYTES);
    _ = VirtualProtect(ptr_max, 3, old_protect, &dummy);

    logger.logMsg("Successfully patched Mana Burn shl instructions at 0x{X:08} and 0x{X:08} to NOPs!\n", .{
        ADDR_MANA_BURN_SHL_MIN,
        ADDR_MANA_BURN_SHL_MAX,
    });
    return true;
}

/// Restores original 6 bytes on DLL detachment
pub fn restoreManaBurnFix() bool {
    const ptr_min: [*]u8 = @ptrFromInt(ADDR_MANA_BURN_SHL_MIN);
    const ptr_max: [*]u8 = @ptrFromInt(ADDR_MANA_BURN_SHL_MAX);

    var old_protect: u32 = 0;
    if (VirtualProtect(ptr_min, 3, PAGE_EXECUTE_READWRITE, &old_protect) != .FALSE) {
        @memcpy(ptr_min[0..3], &ORIG_SHL_MIN_BYTES);
        var dummy: u32 = 0;
        _ = VirtualProtect(ptr_min, 3, old_protect, &dummy);
    }

    if (VirtualProtect(ptr_max, 3, PAGE_EXECUTE_READWRITE, &old_protect) != .FALSE) {
        @memcpy(ptr_max[0..3], &ORIG_SHL_MAX_BYTES);
        var dummy: u32 = 0;
        _ = VirtualProtect(ptr_max, 3, old_protect, &dummy);
    }

    logger.logMsg("Restored original Mana Burn instructions (C1 E6 08 / C1 E7 08).\n", .{});
    return true;
}
