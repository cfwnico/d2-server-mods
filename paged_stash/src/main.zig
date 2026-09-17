const std = @import("std");
const win = std.os.windows;
const d2 = @import("d2engine.zig");
const cfg = @import("config.zig");
const stash = @import("stash_manager.zig");
const pinned = @import("pinned_scrolls.zig");
const chat = @import("chat_commands.zig");

/// Handle movement packets (0x01 Walk, 0x03 Run) to mark stash as closed when moving away
pub fn onPlayerMove(pGame: usize, pPlayer: usize, pPacket: usize, nPacketLen: usize) callconv(.c) void {
    _ = pGame;
    _ = pPacket;
    _ = nPacketLen;
    if (pPlayer == 0) return;
    const pPlayerUnit: *d2.UnitAny = @ptrFromInt(pPlayer);
    if (stash.getSession(pPlayerUnit)) |s| {
        if (s.is_stash_open) {
            s.is_stash_open = false;
        }
    }
}

/// Naked Hook Trampoline for Packet 0x01 (Walk)
pub export fn Hook_SCMD_0x01() callconv(.naked) void {
    asm volatile (
        \\pushal                  // Save all registers
        \\pushfl                  // Save flags
        \\pushl 44(%%esp)         // arg4: nPacketLen (DWORD)
        \\pushl 44(%%esp)         // arg3: pPacket (void*)
        \\pushl %%edx             // arg2: pPlayer (UnitAny*) [fastcall EDX]
        \\pushl %%ecx             // arg1: pGame (D2GameStrc*) [fastcall ECX]
        \\call %[handler:P]       // Call onPlayerMove
        \\add $16, %%esp          // Clean args
        \\popfl
        \\popal
        \\movl $0x005497E0, %%eax // Original Blizzard SCMD 0x01
        \\jmp *%%eax              // Always chain to original handler
        :
        : [handler] "X" (&onPlayerMove),
    );
}

/// Naked Hook Trampoline for Packet 0x03 (Run)
pub export fn Hook_SCMD_0x03() callconv(.naked) void {
    asm volatile (
        \\pushal                  // Save all registers
        \\pushfl                  // Save flags
        \\pushl 44(%%esp)         // arg4: nPacketLen (DWORD)
        \\pushl 44(%%esp)         // arg3: pPacket (void*)
        \\pushl %%edx             // arg2: pPlayer (UnitAny*) [fastcall EDX]
        \\pushl %%ecx             // arg1: pGame (D2GameStrc*) [fastcall ECX]
        \\call %[handler:P]       // Call onPlayerMove
        \\add $16, %%esp          // Clean args
        \\popfl
        \\popal
        \\movl $0x005498D0, %%eax // Original Blizzard SCMD 0x03
        \\jmp *%%eax              // Always chain to original handler
        :
        : [handler] "X" (&onPlayerMove),
    );
}

/// Naked Hook Trampoline for Packet 0x13 (Interact with Entity / Stash Chest)
pub export fn Hook_SCMD_0x13() callconv(.naked) void {
    asm volatile (
        \\pushal                  // Save all registers
        \\pushfl                  // Save flags
        \\pushl 44(%%esp)         // arg4: nPacketLen (DWORD)
        \\pushl 44(%%esp)         // arg3: pPacket (void*)
        \\pushl %%edx             // arg2: pPlayer (UnitAny*) [fastcall EDX]
        \\pushl %%ecx             // arg1: pGame (D2GameStrc*) [fastcall ECX]
        \\call %[handler:P]       // Call pinned.onInteractPacket
        \\add $16, %%esp          // Clean args
        \\popfl
        \\popal
        \\movl $0x0054AA90, %%eax // Original Blizzard SCMD 0x13
        \\jmp *%%eax              // Always chain to original handler
        :
        : [handler] "X" (&pinned.onInteractPacket),
    );
}

/// Naked Hook Trampoline for Packet 0x14 (In-game Chat / Overhead Message)
pub export fn Hook_SCMD_0x14() callconv(.naked) void {
    asm volatile (
        \\pushal                  // Save all registers
        \\pushfl                  // Save flags
        \\pushl 44(%%esp)         // arg4: nPacketLen (DWORD)
        \\pushl 44(%%esp)         // arg3: pPacket (void*)
        \\pushl %%edx             // arg2: pPlayer (UnitAny*) [fastcall EDX]
        \\pushl %%ecx             // arg1: pGame (D2GameStrc*) [fastcall ECX]
        \\call %[handler:P]       // Call chat.onChatPacket
        \\add $16, %%esp          // Clean args
        \\test %%eax, %%eax       // If non-zero -> handled by plugin (suppress chat)
        \\jnz .Lhandled_14
        \\popfl
        \\popal
        \\movl $0x0054A290, %%eax // Original Blizzard SCMD 0x14
        \\jmp *%%eax
        \\.Lhandled_14:
        \\popfl
        \\popal
        \\xorl %%eax, %%eax       // Return 0
        \\ret $8                  // Fastcall stack cleanup (2 stack args = 8 bytes)
        :
        : [handler] "X" (&chat.onChatPacket),
    );
}

/// Naked Hook Trampoline for Packet 0x15 (Chat messages & commands)
pub export fn Hook_SCMD_0x15() callconv(.naked) void {
    asm volatile (
        \\pushal                  // Save all registers
        \\pushfl                  // Save flags
        \\pushl 44(%%esp)         // arg4: nPacketLen (DWORD)
        \\pushl 44(%%esp)         // arg3: pPacket (void*)
        \\pushl %%edx             // arg2: pPlayer (UnitAny*) [fastcall EDX]
        \\pushl %%ecx             // arg1: pGame (D2GameStrc*) [fastcall ECX]
        \\call %[handler:P]       // Call chat.onChatPacket
        \\add $16, %%esp          // Clean args
        \\test %%eax, %%eax       // If non-zero -> handled by plugin
        \\jnz .Lhandled_15
        \\popfl
        \\popal
        \\movl $0x0054A5D0, %%eax // Original Blizzard SCMD 0x15
        \\jmp *%%eax
        \\.Lhandled_15:
        \\popfl
        \\popal
        \\xorl %%eax, %%eax       // Return 0
        \\ret $8                  // Fastcall stack cleanup (2 stack args = 8 bytes)
        :
        : [handler] "X" (&chat.onChatPacket),
    );
}

/// Naked Hook Trampoline for Packet 0x19 (Pick Up Item to Cursor)
pub export fn Hook_SCMD_0x19() callconv(.naked) void {
    asm volatile (
        \\pushal
        \\pushfl
        \\pushl 44(%%esp)         // arg4: nPacketLen
        \\pushl 44(%%esp)         // arg3: pPacket
        \\pushl %%edx             // arg2: pPlayer
        \\pushl %%ecx             // arg1: pGame
        \\call %[handler:P]       // Call pinned.handleItemPickup
        \\add $16, %%esp
        \\test %%eax, %%eax       // If non-zero -> blocked by plugin
        \\jnz .Lhandled_19
        \\popfl
        \\popal
        \\movl $0x0054ACD0, %%eax // Original Blizzard SCMD 0x19
        \\jmp *%%eax
        \\.Lhandled_19:
        \\popfl
        \\popal
        \\xorl %%eax, %%eax
        \\ret $8
        :
        : [handler] "X" (&pinned.handleItemPickup),
    );
}

/// Naked Hook Trampoline for Packet 0x1F (Swap Item in Container)
pub export fn Hook_SCMD_0x1F() callconv(.naked) void {
    asm volatile (
        \\pushal
        \\pushfl
        \\pushl 44(%%esp)         // arg4: nPacketLen
        \\pushl 44(%%esp)         // arg3: pPacket
        \\pushl %%edx             // arg2: pPlayer
        \\pushl %%ecx             // arg1: pGame
        \\call %[handler:P]       // Call pinned.handleItemSwap
        \\add $16, %%esp
        \\test %%eax, %%eax       // If non-zero -> blocked by plugin
        \\jnz .Lhandled_1f
        \\popfl
        \\popal
        \\movl $0x0054B0F0, %%eax // Original Blizzard SCMD 0x1F
        \\jmp *%%eax
        \\.Lhandled_1f:
        \\popfl
        \\popal
        \\xorl %%eax, %%eax
        \\ret $8
        :
        : [handler] "X" (&pinned.handleItemSwap),
    );
}

/// Naked Hook Trampoline for Packet 0x20 (Item Use / Right-click)
pub export fn Hook_SCMD_0x20() callconv(.naked) void {
    asm volatile (
        \\pushal
        \\pushfl
        \\pushl 44(%%esp)         // arg4: nPacketLen
        \\pushl 44(%%esp)         // arg3: pPacket
        \\pushl %%edx             // arg2: pPlayer
        \\pushl %%ecx             // arg1: pGame
        \\call %[handler:P]       // Call pinned.handleItemUse
        \\add $16, %%esp
        \\test %%eax, %%eax       // If non-zero -> handled by plugin
        \\jnz .Lhandled_20
        \\popfl
        \\popal
        \\movl $0x0054B1E0, %%eax // Original Blizzard SCMD 0x20
        \\jmp *%%eax
        \\.Lhandled_20:
        \\popfl
        \\popal
        \\xorl %%eax, %%eax
        \\ret $8
        :
        : [handler] "X" (&pinned.handleItemUse),
    );
}

/// Naked Hook Trampoline for Packet 0x26 (Item Use at Coords / Right-click)
pub export fn Hook_SCMD_0x26() callconv(.naked) void {
    asm volatile (
        \\pushal
        \\pushfl
        \\pushl 44(%%esp)         // arg4: nPacketLen
        \\pushl 44(%%esp)         // arg3: pPacket
        \\pushl %%edx             // arg2: pPlayer
        \\pushl %%ecx             // arg1: pGame
        \\call %[handler:P]       // Call pinned.handleItemUse
        \\add $16, %%esp
        \\test %%eax, %%eax       // If non-zero -> handled by plugin
        \\jnz .Lhandled_26
        \\popfl
        \\popal
        \\movl $0x0054B560, %%eax // Original Blizzard SCMD 0x26
        \\jmp *%%eax
        \\.Lhandled_26:
        \\popfl
        \\popal
        \\xorl %%eax, %%eax
        \\ret $8
        :
        : [handler] "X" (&pinned.handleItemUse),
    );
}


/// Trampoline called after SaveToFileBnet finishes
pub export fn After_SaveToFileBnet() callconv(.naked) void {
    asm volatile (
        \\pushl %%eax             // preserve SaveToFileBnet return value
        \\call %[post_save:P]
        \\popl %%eax              // restore return value
        \\movl $0x005324D7, %%edx
        \\jmp *%%edx              // return cleanly to SaveGameAllGameTypes at 0x005324D7
        :
        : [post_save] "X" (&stash.onPostSave),
    );
}

/// Hook for SaveToFileBnet call site at 0x005324D2 (inside SaveGameAllGameTypes)
/// Intercepts saves to guarantee Page 1 is always presented to Blizzard's .d2s serializer!
pub export fn Hook_SaveToFileBnet() callconv(.naked) void {
    asm volatile (
        \\pushl %%ecx             // save fastcall arg1 (pGame)
        \\pushl %%edx             // save fastcall arg2 (&szAccountName)
        \\movl 28(%%esp), %%edx   // arg5: is_exit (DWORD) [esp+8+20 = esp+28]
        \\movl 12(%%esp), %%eax   // arg1: pPlayer (UnitAny*) [esp+8+4 = esp+12]
        \\pushl %%edx             // pass is_exit
        \\pushl %%eax             // pass pPlayer
        \\call %[pre_save:P]
        \\add $8, %%esp
        \\popl %%edx              // restore edx
        \\popl %%ecx              // restore ecx
        \\lea %[after:P], %%eax   // compute the exact ADDRESS of After_SaveToFileBnet!
        \\movl %%eax, (%%esp)     // replace return address on stack with After_SaveToFileBnet!
        \\movl $0x00531eb0, %%eax
        \\jmp *%%eax              // tail-jump to SaveToFileBnet (stack arguments perfectly aligned!)
        :
        : [pre_save] "X" (&stash.onPreSave),
          [after] "X" (&After_SaveToFileBnet),
    );
}

/// Hook for PlayerJoin call site at 0x0052D5D0 (inside D2GAME_ClientJoin)
/// Runs on every player connect to load the stash and ensure pinned scrolls!
/// Note: 0x0052C410 (BroadcastPlayerJoin) is fastcall(ECX=pGame, EDX=pClient).
/// We resolve the real UnitAny* pPlayer via GetPlayerFromClient(0x00537860) before calling onPlayerJoin.
pub export fn Hook_PlayerJoin() callconv(.naked) void {
    asm volatile (
        \\pushl %%esi             // save callee-saved registers
        \\pushl %%ebx
        \\movl %%edx, %%esi       // esi = pClient
        \\movl %%ecx, %%ebx       // ebx = pGame
        \\movl $0x0052C410, %%eax // original PlayerJoin(ECX=pGame, EDX=pClient)
        \\call *%%eax
        \\pushl $0                // bActiveOnly = 0
        \\pushl %%esi             // arg1: pClient
        \\movl $0x00537860, %%eax // GetPlayerFromClient(pClient, bActiveOnly)
        \\call *%%eax             // returns pPlayer in EAX
        \\testl %%eax, %%eax
        \\jz .Ljoin_skip
        \\pushl %%eax             // arg2: pPlayer (UnitAny*)
        \\pushl %%ebx             // arg1: pGame
        \\call %[on_join:P]       // call stash.onPlayerJoin(pGame, pPlayer)
        \\add $8, %%esp           // clean args
        \\.Ljoin_skip:
        \\popl %%ebx              // restore ebx
        \\popl %%esi              // restore esi
        \\ret
        :
        : [on_join] "X" (&stash.onPlayerJoin),
    );
}

pub export fn DllMain(hinst: win.HINSTANCE, reason: win.DWORD, reserved: win.LPVOID) callconv(.winapi) win.BOOL {
    _ = hinst;
    _ = reserved;

    if (reason == 1) { // DLL_PROCESS_ATTACH
        d2.logMsg("Initializing Paged Stash Mod (v1.3)...", .{});
        stash.init();

        if (stash.g_config.enabled) {
            // Hook Packet 0x01 (Walk) and Packet 0x03 (Run) to close stash on movement
            if (d2.hookAddress(d2.ADDR_PACKET_TABLE_0x01, &Hook_SCMD_0x01)) {
                d2.logMsg("Successfully hooked Packet 0x01 (Walk) at 0x{X:08}!", .{d2.ADDR_PACKET_TABLE_0x01});
            }
            if (d2.hookAddress(d2.ADDR_PACKET_TABLE_0x03, &Hook_SCMD_0x03)) {
                d2.logMsg("Successfully hooked Packet 0x03 (Run) at 0x{X:08}!", .{d2.ADDR_PACKET_TABLE_0x03});
            }

            // Hook Packet 0x13 (Entity Interact / Stash Open)
            if (d2.hookAddress(d2.ADDR_PACKET_TABLE_0x13, &Hook_SCMD_0x13)) {
                d2.logMsg("Successfully hooked Packet 0x13 (Interact) at 0x{X:08}!", .{d2.ADDR_PACKET_TABLE_0x13});
            } else {
                d2.logMsg("FAILED to hook Packet 0x13!", .{});
            }

            // Hook Packet 0x14 (In-game Chat Commands)
            if (d2.hookAddress(d2.ADDR_PACKET_TABLE_0x14, &Hook_SCMD_0x14)) {
                d2.logMsg("Successfully hooked Packet 0x14 (Chat) at 0x{X:08}!", .{d2.ADDR_PACKET_TABLE_0x14});
            } else {
                d2.logMsg("FAILED to hook Packet 0x14!", .{});
            }

            // Hook Packet 0x15 (Chat Messages)
            if (d2.hookAddress(d2.ADDR_PACKET_TABLE_0x15, &Hook_SCMD_0x15)) {
                d2.logMsg("Successfully hooked Packet 0x15 (Chat) at 0x{X:08}!", .{d2.ADDR_PACKET_TABLE_0x15});
            } else {
                d2.logMsg("FAILED to hook Packet 0x15!", .{});
            }

            // Hook Packet 0x19 (Pick Up Item / Pinned Scrolls Protection)
            if (d2.hookAddress(d2.ADDR_PACKET_TABLE_0x19, &Hook_SCMD_0x19)) {
                d2.logMsg("Successfully hooked Packet 0x19 (Pickup) at 0x{X:08}!", .{d2.ADDR_PACKET_TABLE_0x19});
            } else {
                d2.logMsg("FAILED to hook Packet 0x19!", .{});
            }

            // Hook Packet 0x1F (Swap Item / Pinned Scrolls Protection)
            if (d2.hookAddress(d2.ADDR_PACKET_TABLE_0x1F, &Hook_SCMD_0x1F)) {
                d2.logMsg("Successfully hooked Packet 0x1F (Swap) at 0x{X:08}!", .{d2.ADDR_PACKET_TABLE_0x1F});
            } else {
                d2.logMsg("FAILED to hook Packet 0x1F!", .{});
            }

            // Hook Packet 0x20 (Item Use / Pinned Scrolls)
            if (d2.hookAddress(d2.ADDR_PACKET_TABLE_0x20, &Hook_SCMD_0x20)) {
                d2.logMsg("Successfully hooked Packet 0x20 (Item Use) at 0x{X:08}!", .{d2.ADDR_PACKET_TABLE_0x20});
            } else {
                d2.logMsg("FAILED to hook Packet 0x20!", .{});
            }

            // Hook Packet 0x26 (Item Use at Player Coords / Pinned Scrolls)
            if (d2.hookAddress(d2.ADDR_PACKET_TABLE_0x26, &Hook_SCMD_0x26)) {
                d2.logMsg("Successfully hooked Packet 0x26 (Item Use Coords) at 0x{X:08}!", .{d2.ADDR_PACKET_TABLE_0x26});
            } else {
                d2.logMsg("FAILED to hook Packet 0x26!", .{});
            }

            // Hook PlayerJoin call site (0x0052D5D0) to spawn pinned scrolls on join
            if (d2.hookCall(d2.ADDR_PLAYER_JOIN_CALL_SITE, &Hook_PlayerJoin)) {
                d2.logMsg("Successfully hooked PlayerJoin call at 0x{X:08}!", .{d2.ADDR_PLAYER_JOIN_CALL_SITE});
            } else {
                d2.logMsg("FAILED to hook PlayerJoin call!", .{});
            }

            // Hook SaveToFileBnet call site (0x005324D2) to protect Page 1 in .d2s
            if (d2.hookCall(d2.ADDR_SAVE_CALL_SITE, &Hook_SaveToFileBnet)) {
                d2.logMsg("Successfully hooked SaveToFileBnet call at 0x{X:08}!", .{d2.ADDR_SAVE_CALL_SITE});
            } else {
                d2.logMsg("FAILED to hook SaveToFileBnet call!", .{});
            }
        } else {
            d2.logMsg("Paged Stash Mod is DISABLED via config.", .{});
        }
    }

    return .TRUE;
}
