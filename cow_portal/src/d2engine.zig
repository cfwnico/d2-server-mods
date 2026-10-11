const std = @import("std");
const win = std.os.windows;

pub const DWORD = u32;
pub const WORD = u16;
pub const BYTE = u8;
pub const BOOL = i32;

pub const UnitAny = extern struct {
    dwType: DWORD, // 0x00 (0=player, 1=monster/npc, 4=item)
    dwTxtFileNo: DWORD, // 0x04 (class ID)
    pMemPool: ?*anyopaque, // 0x08
    dwUnitId: DWORD, // 0x0C (GUID)
    dwMode: DWORD, // 0x10
    pPlayerData: ?*PlayerData, // 0x14 (dwType == 0)
};

pub const PlayerData = extern struct {
    szName: [16]u8, // 0x00
    _10: [0x8C]u8, // 0x10 .. 0x9B
    pClient: ?*anyopaque, // 0x9C (Client handle)
};

pub const D2GameStrc = extern struct {
    _00: [0x6D]u8, // 0x00 .. 0x6C
    nDifficulty: u8, // 0x6D (0=Normal, 1=Nightmare, 2=Hell)
};

comptime {
    std.debug.assert(@offsetOf(UnitAny, "dwType") == 0x00);
    std.debug.assert(@offsetOf(UnitAny, "dwUnitId") == 0x0C);
    std.debug.assert(@offsetOf(UnitAny, "pPlayerData") == 0x14);
    std.debug.assert(@offsetOf(PlayerData, "pClient") == 0x9C);
    std.debug.assert(@offsetOf(D2GameStrc, "nDifficulty") == 0x6D);
}

extern "kernel32" fn VirtualProtect(
    lpAddress: ?*anyopaque,
    dwSize: usize,
    flNewProtect: u32,
    lpflOldProtect: *u32,
) callconv(.winapi) win.BOOL;

pub const PAGE_EXECUTE_READWRITE: u32 = 0x40;

// Memory addresses in 1.14d Game.exe
// Call site inside 0x00594140 (Cow Portal Handler): call 0x0065C310 (testQuestBit)
pub const ADDR_COW_PORTAL_CHECK_CALL: usize = 0x00594174; // 5 bytes: E8 97 81 0C 00
// Call site inside 0x00593E40 (Cow Level Party Notification): call 0x0065C360 (setQuestBit)
pub const ADDR_COW_KING_PARTY_SET_CALL: usize = 0x00593E5E; // 5 bytes: E8 FD 84 0C 00
// Call site inside 0x00593E70 (Cow King Killer Death Callback): call 0x0065C360 (setQuestBit)
pub const ADDR_COW_KING_KILLER_SET_CALL: usize = 0x00593EF6; // 5 bytes: E8 65 84 0C 00

pub const ADDR_TEST_QUEST_BIT: usize = 0x0065C310; // BOOL __stdcall(pQuestData, questId, bit)
pub const ADDR_SET_QUEST_BIT: usize = 0x0065C360; // void __stdcall(pQuestData, questId, bit)
pub const ADDR_CLEAR_QUEST_BIT: usize = 0x0065C3A0; // void __stdcall(pQuestData, questId, bit)
pub const ADDR_CMDLINE_ASSERT: usize = 0x00405755; // 2 bytes: 7c 1f

pub const testQuestBit: *const fn (?*anyopaque, DWORD, DWORD) callconv(.winapi) BOOL = @ptrFromInt(ADDR_TEST_QUEST_BIT);
pub const setQuestBit: *const fn (?*anyopaque, DWORD, DWORD) callconv(.winapi) void = @ptrFromInt(ADDR_SET_QUEST_BIT);
pub const clearQuestBit: *const fn (?*anyopaque, DWORD, DWORD) callconv(.winapi) void = @ptrFromInt(ADDR_CLEAR_QUEST_BIT);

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

/// Hook a 5-byte CALL site: replaces with CALL <rel32> to hook_fn
pub fn hookCallSite(addr: usize, hook_fn: *const anyopaque) bool {
    var old_protect: u32 = 0;
    const target: [*]u8 = @ptrFromInt(addr);

    if (VirtualProtect(target, 5, PAGE_EXECUTE_READWRITE, &old_protect) == .FALSE) {
        return false;
    }

    const rel: i32 = @as(i32, @intCast(@as(isize, @bitCast(@intFromPtr(hook_fn))) - @as(isize, @bitCast(addr)) - 5));
    const rb: [4]u8 = @bitCast(rel);

    target[0] = 0xE8; // CALL rel32
    target[1] = rb[0];
    target[2] = rb[1];
    target[3] = rb[2];
    target[4] = rb[3];

    var dummy: u32 = 0;
    _ = VirtualProtect(target, 5, old_protect, &dummy);
    return true;
}

/// Restore original 5 bytes of a call site
pub fn unhookCallSite(addr: usize, orig_bytes: *const [5]u8) bool {
    var old_protect: u32 = 0;
    const target: [*]u8 = @ptrFromInt(addr);

    if (VirtualProtect(target, 5, PAGE_EXECUTE_READWRITE, &old_protect) == .FALSE) {
        return false;
    }

    @memcpy(target[0..5], orig_bytes);

    var dummy: u32 = 0;
    _ = VirtualProtect(target, 5, old_protect, &dummy);
    return true;
}
