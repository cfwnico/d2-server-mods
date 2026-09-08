const std = @import("std");
const win = std.os.windows;

pub const DWORD = u32;
pub const WORD = u16;
pub const BYTE = u8;
pub const BOOL = i32;

// ============================================================================
// Diablo II 1.14d 引擎核心静态全局地址常量 (ImageBase = 0x00400000, 无 ASLR)
// ============================================================================

// 1. 符文之语表 (Runes Table)
// 结构: D2RuneTableStrc (每行 288 字节, 0x120)
// offset 129 (0x81): server 标志位 (非天梯为 0, 天梯为 1)
pub const ADDR_RUNES_TABLE: usize = 0x0096CA9C;
pub const ADDR_RUNES_COUNT: usize = 0x0096CA98;
pub const ROW_SIZE_RUNES: usize = 288;
pub const OFFSET_RUNES_SERVER: usize = 129;

// 2. 赫拉迪克方块合成表 (CubeMain Table)
// 结构: D2CubeMainTxt (每行 328 字节, 0x148)
// offset 1 (0x01): nLadder 标志位 (非天梯为 0, 天梯为 1)
pub const ADDR_CUBEMAIN_TABLE: usize = 0x0096D628;
pub const ADDR_CUBEMAIN_COUNT: usize = 0x0096D62C;
pub const ROW_SIZE_CUBEMAIN: usize = 328;
pub const OFFSET_CUBEMAIN_LADDER: usize = 1;

// 3. 暗金装备表 (UniqueItems Table)
// 结构: D2UniqueItemsTxt (每行 332 字节, 0x14C)
// offset 44 (0x2C): dwFlags 掩码, bit 3 (0x08) 为 ladder 标志位
pub const ADDR_UNIQUEITEMS_TABLE: usize = 0x0096C854;
pub const ADDR_UNIQUEITEMS_COUNT: usize = 0x0096C858;
pub const ROW_SIZE_UNIQUEITEMS: usize = 332;
pub const OFFSET_UNIQUEITEMS_FLAGS: usize = 44;
pub const UNIQUEITEMS_FLAG_LADDER: u32 = 0x08;

// ============================================================================
// Win32 底层 API 声明
// ============================================================================

pub extern "kernel32" fn VirtualProtect(
    lpAddress: ?*anyopaque,
    dwSize: usize,
    flNewProtect: DWORD,
    lpflOldProtect: *DWORD,
) callconv(.winapi) BOOL;

pub extern "kernel32" fn CreateThread(
    lpThreadAttributes: ?*anyopaque,
    dwStackSize: usize,
    lpStartAddress: *const fn (?*anyopaque) callconv(.winapi) DWORD,
    lpParameter: ?*anyopaque,
    dwCreationFlags: DWORD,
    lpThreadId: ?*DWORD,
) callconv(.winapi) ?*anyopaque;

pub extern "kernel32" fn Sleep(dwMilliseconds: DWORD) callconv(.winapi) void;
