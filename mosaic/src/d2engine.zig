const std = @import("std");
const policy = @import("policy.zig");

// ============================================================================
// Diablo II 1.14d Game.exe Verified Data Tables, Structs, and FFI Wrappers
// Every address and calling convention below was verified by disassembling Game.exe.
// ============================================================================

pub const MIN_VALID_PTR: usize = 0x0001_0000;

// Unit type constants
pub const UNIT_TYPE_PLAYER: u32 = 0;
pub const UNIT_TYPE_ITEM: u32 = 4;
pub const UNIT_TYPE_NONE: u8 = 0xFF;

// Global data table addresses
pub const ADDR_SGPT_DATATABLES: usize = 0x00744304; // D2DataTablesStrc**
pub const ADDR_RUNES_TABLE_COUNT: usize = 0x0096CA98; // i32 (170 in vanilla 1.14d)
pub const ADDR_RUNES_TABLE_PTR: usize = 0x0096CA9C; // *D2RunesTxt

// Offsets inside sgptDataTables (verified at 0x0065FD8E, 0x005ADB16)
pub const OFFSET_DATATABLES_PROPERTIES_PTR: usize = 0x00A4;
pub const OFFSET_DATATABLES_PROPERTIES_COUNT: usize = 0x00AC;
pub const OFFSET_DATATABLES_MISSILES_PTR: usize = 0x0B64;
pub const OFFSET_DATATABLES_MISSILES_COUNT: usize = 0x0B6C;

// D2MissilesTxt layout (verified at 0x005ADB1E..0x005ADB43)
pub const MISSILES_TXT_STRIDE: usize = 0x1A4;
pub const OFFSET_MISSILES_TXT_NEXT_HIT: usize = 0x188;
pub const OFFSET_MISSILES_TXT_NEXT_DELAY: usize = 0x189;

// D2GameStrc offset (verified at 0x005D336B, 0x005ADB4D)
pub const OFFSET_GAME_FRAME: usize = 0xA8;

// UnitAny offsets (verified at 0x00554033, 0x00552FDE..0x00552FF9, 0x005D35D9)
pub const OFFSET_UNIT_TYPE: usize = 0x00;
pub const OFFSET_UNIT_CLASS_ID: usize = 0x04;
pub const OFFSET_UNIT_MEM_POOL: usize = 0x08;
pub const OFFSET_UNIT_ID: usize = 0x0C;
pub const OFFSET_UNIT_DATA: usize = 0x14;
pub const OFFSET_UNIT_INVENTORY: usize = 0x60;
pub const OFFSET_UNIT_GAME: usize = 0x80; // Missile -> pGame (0x00554033)
pub const OFFSET_UNIT_OWNER_TYPE: usize = 0x94; // Missile -> dwOwnerType (0x00552FF2)
pub const OFFSET_UNIT_OWNER_ID: usize = 0x98; // Missile -> dwOwnerId (0x00552FEC)
pub const OFFSET_UNIT_FLAGS_EX: usize = 0xC8; // bit 10 = UNITFLAGEX_HAS_OWNER (0x00552FDE)
pub const UNITFLAGEX_HAS_OWNER: u32 = 1 << 10;

// ItemData offsets (verified at 0x006280EF, 0x00628389)
pub const OFFSET_ITEMDATA_QUALITY: usize = 0x00;
pub const OFFSET_ITEMDATA_FLAGS: usize = 0x18;

// D2DamageStrc offset (verified at 0x005D5237)
pub const OFFSET_DAMAGE_RESULT_FLAGS: usize = 0x04;

// StatList & Event constants
pub const STATLIST_FLAG_BASE_ITEM: u32 = 0x40;
pub const STATE_RUNEWORD: u32 = 0xAB;
pub const EVENTTYPE_STATREGEN_EXPIRE: u32 = 0x0C;

pub const D2PropertyStrc = extern struct {
    nProperty: i32,
    nLayer: i32,
    nMin: i32,
    nMax: i32,

    comptime {
        std.debug.assert(@sizeOf(D2PropertyStrc) == 0x10);
    }
};

/// Verified 1.14d `D2RunesTxt` layout (0x120 bytes; verified at 0x0062BF90..0x0062C038 & 0x006600DD).
pub const D2RunesTxt = extern struct {
    szName: [64]u8, // +0x00
    szRuneName: [64]u8, // +0x40
    nComplete: u8, // +0x80
    nServer: u8, // +0x81
    wStringId: u16, // +0x82
    _pad84: u16, // +0x84
    wIType: [6]u16, // +0x86
    wEType: [3]u16, // +0x92
    nRune: [6]i32, // +0x98
    pProperties: [7]D2PropertyStrc, // +0xB0

    comptime {
        std.debug.assert(@sizeOf(D2RunesTxt) == 0x120);
        std.debug.assert(@offsetOf(D2RunesTxt, "nComplete") == 0x80);
        std.debug.assert(@offsetOf(D2RunesTxt, "nServer") == 0x81);
        std.debug.assert(@offsetOf(D2RunesTxt, "wStringId") == 0x82);
        std.debug.assert(@offsetOf(D2RunesTxt, "wIType") == 0x86);
        std.debug.assert(@offsetOf(D2RunesTxt, "wEType") == 0x92);
        std.debug.assert(@offsetOf(D2RunesTxt, "nRune") == 0x98);
        std.debug.assert(@offsetOf(D2RunesTxt, "pProperties") == 0xB0);
    }
};

// ============================================================================
// Verified __stdcall Engine Function Pointers
// ============================================================================

pub const fnFindRunewordTxtRecord: *const fn (pItem: usize) callconv(.winapi) usize = @ptrFromInt(0x0062BED0);
pub const fnCreateRuneword: *const fn (pItem: usize, pSocketItem: usize, arg3: u32) callconv(.winapi) i32 = @ptrFromInt(0x006600A0);
pub const fnGetItemFlags: *const fn (pItem: usize) callconv(.winapi) u32 = @ptrFromInt(0x00628110);
pub const fnSetItemFlag: *const fn (pItem: usize, flag: u32, set: i32) callconv(.winapi) void = @ptrFromInt(0x006280D0);
pub const fnSetEarName: *const fn (pItem: usize, szName: [*:0]const u8) callconv(.winapi) void = @ptrFromInt(0x00628370);
pub const fnCheckItemTypeId: *const fn (pItem: usize, itemType: i32) callconv(.winapi) i32 = @ptrFromInt(0x00629BB0);
pub const fnGetNumSockets: *const fn (pItem: usize) callconv(.winapi) u8 = @ptrFromInt(0x006299B0);
pub const fnIsItemUsable: *const fn (pItem: usize) callconv(.winapi) i32 = @ptrFromInt(0x0062A4E0);
pub const fnGetItemClassIdByCode: *const fn (packedCode: u32) callconv(.winapi) i32 = @ptrFromInt(0x00633680);

pub const fnInvGetItemFromBodyLoc: *const fn (pInventory: usize, bodyLoc: u32) callconv(.winapi) usize = @ptrFromInt(0x0063BDE0);
pub const fnInvGetFirstItem: *const fn (pInventory: usize) callconv(.winapi) usize = @ptrFromInt(0x0063B2C0);
pub const fnInvGetUnitFromNode: *const fn (pNode: usize) callconv(.winapi) usize = @ptrFromInt(0x0063DFD0);
pub const fnInvGetNextItem: *const fn (pNode: usize) callconv(.winapi) usize = @ptrFromInt(0x0063DFA0);

pub const fnStatListGetOwner: *const fn (pUnit: usize, pOutActive: ?*i32) callconv(.winapi) usize = @ptrFromInt(0x00625820);
pub const fnStatListGetByStateOrFlag: *const fn (pUnit: usize, nState: u32, dwFlags: u32) callconv(.winapi) usize = @ptrFromInt(0x00625790);
pub const fnStatListGetByStateAndFlag: *const fn (pUnit: usize, nState: u32, dwFlags: u32) callconv(.winapi) usize = @ptrFromInt(0x006257D0);
pub const fnStatListCopyStats: *const fn (pStatList: usize, pOut: [*]policy.StatEntry, maxCount: i32) callconv(.winapi) i32 = @ptrFromInt(0x00625C90);
pub const fnStatListAlloc: *const fn (pMemPool: usize, dwFlags: u32, nExpireFrame: u32, dwUnitType: u32, dwUnitId: u32) callconv(.winapi) usize = @ptrFromInt(0x006251F0);
pub const fnStatListAttach: *const fn (pUnit: usize, pStatList: usize, bUpdate: i32) callconv(.winapi) void = @ptrFromInt(0x00626E10);
pub const fnStatListAddStat: *const fn (pStatList: usize, statId: i32, value: i32, param: u32) callconv(.winapi) i32 = @ptrFromInt(0x00627030);
pub const fnRemoveStatListFromUnit: *const fn (pUnit: usize, pStatList: usize) callconv(.winapi) void = @ptrFromInt(0x006277E0);
pub const fnFreeStatList: *const fn (pStatList: usize) callconv(.winapi) void = @ptrFromInt(0x00626CD0);
pub const fnStatListSetExpireFrame: *const fn (pStatList: usize, dwExpireFrame: u32) callconv(.winapi) void = @ptrFromInt(0x006260B0);
pub const fnStatesCheckState: *const fn (pUnit: usize, nState: u32) callconv(.winapi) i32 = @ptrFromInt(0x00639DF0);
pub const fnStatesClearProgressive: *const fn (pUnit: usize) callconv(.winapi) void = @ptrFromInt(0x0063A2D0);

// ============================================================================
// Verified __fastcall Engine Function Wrappers
// ============================================================================

/// Invokes 1.14d `EVENT_SetEvent` (`0x005417D0`):
/// `__fastcall(ECX=pGame, EDX=pUnit, stack: nEvent, nExpireFrame, nSkillId, nSkillLevel)` (`ret 0x10`).
pub fn eventSetEvent(
    p_game: usize,
    p_unit: usize,
    event_type: u32,
    expire_frame: u32,
    skill_id: u32,
    skill_level: u32,
) void {
    var args = [5]u32{
        event_type,
        expire_frame,
        skill_id,
        skill_level,
        0x005417D0,
    };
    asm volatile (
        \\pushl 12(%[args])
        \\pushl 8(%[args])
        \\pushl 4(%[args])
        \\pushl (%[args])
        \\movl %[game], %%ecx
        \\movl %[unit], %%edx
        \\call *16(%[args])
        :
        : [args] "r" (&args),
          [game] "r" (p_game),
          [unit] "r" (p_unit),
        : .{ .eax = true, .ecx = true, .edx = true, .cc = true, .memory = true }
    );
}

/// Invokes 1.14d `SKILLS_ReleaseProgressiveCharges` (`0x005D5220`):
/// `__fastcall(ECX=pGame, EDX=pUnit, stack: pDamage)` (`ret 4`).
/// All operands are pinned to registers before `pushl` so `%esp` displacement is impossible.
pub fn callReleaseProgressiveCharges(p_game: usize, p_unit: usize, p_damage: usize) void {
    const func_addr: usize = 0x005D5220;
    asm volatile (
        \\pushl %[dmg]
        \\call *%[fn_addr]
        :
        : [game] "{ecx}" (p_game),
          [unit] "{edx}" (p_unit),
          [dmg] "r" (p_damage),
          [fn_addr] "r" (func_addr),
        : .{ .eax = true, .ecx = true, .edx = true, .cc = true, .memory = true }
    );
}

// ============================================================================
// Safe Low-Level Read Helpers
// ============================================================================

pub inline fn readU32(addr: usize) u32 {
    return @as(*align(1) const u32, @ptrFromInt(addr)).*;
}

pub inline fn readI32(addr: usize) i32 {
    return @as(*align(1) const i32, @ptrFromInt(addr)).*;
}

pub inline fn readU16(addr: usize) u16 {
    return @as(*align(1) const u16, @ptrFromInt(addr)).*;
}

pub inline fn readU8(addr: usize) u8 {
    return @as(*align(1) const u8, @ptrFromInt(addr)).*;
}

pub fn getRunesTable() ?[]D2RunesTxt {
    const count = readI32(ADDR_RUNES_TABLE_COUNT);
    const base = readU32(ADDR_RUNES_TABLE_PTR);
    if (count <= 0 or base <= MIN_VALID_PTR) return null;
    const ptr: [*]D2RunesTxt = @ptrFromInt(@as(usize, base));
    return ptr[0..@intCast(count)];
}

pub fn getPropertiesTable() ?[]const policy.PropertiesTxtRecord {
    const dt_ptr = readU32(ADDR_SGPT_DATATABLES);
    if (dt_ptr <= MIN_VALID_PTR) return null;
    const base = readU32(@as(usize, dt_ptr) + OFFSET_DATATABLES_PROPERTIES_PTR);
    const count = readI32(@as(usize, dt_ptr) + OFFSET_DATATABLES_PROPERTIES_COUNT);
    if (count <= 0 or base <= MIN_VALID_PTR) return null;
    const ptr: [*]const policy.PropertiesTxtRecord = @ptrFromInt(@as(usize, base));
    return ptr[0..@intCast(count)];
}

pub fn getGameFrame(p_game: usize) u32 {
    if (p_game <= MIN_VALID_PTR) return 0;
    return readU32(p_game + OFFSET_GAME_FRAME);
}

pub fn getUnitType(p_unit: usize) u32 {
    if (p_unit <= MIN_VALID_PTR) return 0xFFFF_FFFF;
    return readU32(p_unit + OFFSET_UNIT_TYPE);
}

pub fn getUnitClassId(p_unit: usize) u32 {
    if (p_unit <= MIN_VALID_PTR) return 0xFFFF_FFFF;
    return readU32(p_unit + OFFSET_UNIT_CLASS_ID);
}

pub fn getUnitId(p_unit: usize) u32 {
    if (p_unit <= MIN_VALID_PTR) return 0;
    return readU32(p_unit + OFFSET_UNIT_ID);
}

pub fn getUnitMemPool(p_unit: usize) usize {
    if (p_unit <= MIN_VALID_PTR) return 0;
    return @as(usize, readU32(p_unit + OFFSET_UNIT_MEM_POOL));
}

pub fn getUnitInventory(p_unit: usize) usize {
    if (p_unit <= MIN_VALID_PTR) return 0;
    return @as(usize, readU32(p_unit + OFFSET_UNIT_INVENTORY));
}

pub fn getItemQuality(p_item: usize) u32 {
    if (p_item <= MIN_VALID_PTR) return 0xFFFF_FFFF;
    const p_data = @as(usize, readU32(p_item + OFFSET_UNIT_DATA));
    if (p_data <= MIN_VALID_PTR) return 0xFFFF_FFFF;
    return readU32(p_data + OFFSET_ITEMDATA_QUALITY);
}

pub fn getMissileGame(p_missile: usize) usize {
    if (p_missile <= MIN_VALID_PTR) return 0;
    return @as(usize, readU32(p_missile + OFFSET_UNIT_GAME));
}

pub const MissileCaster = struct {
    unit_type: u8,
    unit_id: u32,
};

/// Verified at 0x00552FDE..0x00552FF9 (`SUNIT_GetOwner`):
/// `UNITFLAGEX_HAS_OWNER` (bit 10 of `[pMissile + 0xC8]`) gates `[pMissile + 0x94]`
/// (`dwOwnerType`) and `[pMissile + 0x98]` (`dwOwnerId`).
pub fn getMissileCaster(p_missile: usize) MissileCaster {
    if (p_missile <= MIN_VALID_PTR) return .{ .unit_type = UNIT_TYPE_NONE, .unit_id = 0 };
    const flags_ex = readU32(p_missile + OFFSET_UNIT_FLAGS_EX);
    if ((flags_ex & UNITFLAGEX_HAS_OWNER) == 0) {
        return .{ .unit_type = UNIT_TYPE_NONE, .unit_id = 0 };
    }
    return .{
        .unit_type = @truncate(readU32(p_missile + OFFSET_UNIT_OWNER_TYPE)),
        .unit_id = readU32(p_missile + OFFSET_UNIT_OWNER_ID),
    };
}

pub const MissileNhdInfo = struct {
    next_hit: u8,
    next_delay: u8,
};

/// Reads `bNextHit (+0x188)` and `bNextDelay (+0x189)` from `sgptDataTables->pMissilesTxt`.
pub fn getMissileNhdInfo(missile_class_id: u32) ?MissileNhdInfo {
    const dt_ptr = readU32(ADDR_SGPT_DATATABLES);
    if (dt_ptr <= MIN_VALID_PTR) return null;
    const count = readI32(@as(usize, dt_ptr) + OFFSET_DATATABLES_MISSILES_COUNT);
    if (count <= 0 or missile_class_id >= @as(u32, @intCast(count))) return null;
    const base = readU32(@as(usize, dt_ptr) + OFFSET_DATATABLES_MISSILES_PTR);
    if (base <= MIN_VALID_PTR) return null;
    const rec = @as(usize, base) + @as(usize, missile_class_id) * MISSILES_TXT_STRIDE;
    return .{
        .next_hit = readU8(rec + OFFSET_MISSILES_TXT_NEXT_HIT),
        .next_delay = readU8(rec + OFFSET_MISSILES_TXT_NEXT_DELAY),
    };
}

pub fn isDamageHitConfirmed(p_damage: usize) bool {
    if (p_damage <= MIN_VALID_PTR) return false;
    return (readU16(p_damage + OFFSET_DAMAGE_RESULT_FLAGS) & policy.RESULTFLAG_HIT) != 0;
}
