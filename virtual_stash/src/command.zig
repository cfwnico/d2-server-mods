const std = @import("std");

pub const ParsedCommand = union(enum) {
    not_command,
    query,
    help,
    next_page,
    prev_page,
    goto_page: u8,
    invalid_page,
};

pub const HELP_MESSAGE = "[Stash] Cmds: .p <1-N>, .p+/.pn, .p-/.pp, .p";

/// Parse a C2S 0x15 chat string for silent `.p` / `.page` stash commands.
/// Case-insensitive; ignores leading/trailing ASCII whitespace.
/// Returns `.not_command` for unrelated `.` messages (e.g. `.players`, `.ping`).
pub fn parseChatCommand(raw_msg: []const u8, max_pages: u8) ParsedCommand {
    const trimmed = std.mem.trim(u8, raw_msg, " \t\r\n");
    if (trimmed.len < 2 or trimmed[0] != '.') return .not_command;

    const rest = trimmed[1..];
    if (std.ascii.toLower(rest[0]) != 'p') return .not_command;

    // Exact `.p`
    if (rest.len == 1) return .query;

    // `.p+`, `.p-`, `.pn`, `.pp` (allowing optional trailing whitespace already trimmed)
    if (rest.len == 2) {
        const c1 = std.ascii.toLower(rest[1]);
        if (c1 == '+' or c1 == 'n') return .next_page;
        if (c1 == '-' or c1 == 'p') return .prev_page;
        return .not_command;
    }

    // `.p <arg>`
    if (rest[1] == ' ' or rest[1] == '\t') {
        const arg = std.mem.trim(u8, rest[2..], " \t");
        return parsePageArg(arg, max_pages);
    }

    // `.page` or `.page <arg>`
    if (rest.len >= 4 and std.ascii.eqlIgnoreCase(rest[0..4], "page")) {
        if (rest.len == 4) return .query;
        if (rest[4] == ' ' or rest[4] == '\t') {
            const arg = std.mem.trim(u8, rest[5..], " \t");
            return parsePageArg(arg, max_pages);
        }
    }

    return .not_command;
}

fn parsePageArg(arg: []const u8, max_pages: u8) ParsedCommand {
    if (arg.len == 0) return .query;
    if (std.ascii.eqlIgnoreCase(arg, "help") or std.mem.eql(u8, arg, "?")) return .help;
    if (std.mem.eql(u8, arg, "+") or std.ascii.eqlIgnoreCase(arg, "n") or std.ascii.eqlIgnoreCase(arg, "next")) {
        return .next_page;
    }
    if (std.mem.eql(u8, arg, "-") or std.ascii.eqlIgnoreCase(arg, "p") or std.ascii.eqlIgnoreCase(arg, "prev")) {
        return .prev_page;
    }

    const num = std.fmt.parseInt(u32, arg, 10) catch return .invalid_page;
    if (num < 1 or num > @as(u32, max_pages)) return .invalid_page;
    return .{ .goto_page = @intCast(num) };
}

/// Wrap-around next page calculation (1..max_pages; max_pages wraps to 1).
pub fn nextPage(cur: u8, max_pages: u8) u8 {
    if (max_pages <= 1) return 1;
    if (cur >= max_pages or cur < 1) return 1;
    return cur + 1;
}

/// Wrap-around previous page calculation (1..max_pages; 1 wraps to max_pages).
pub fn prevPage(cur: u8, max_pages: u8) u8 {
    if (max_pages <= 1) return 1;
    if (cur <= 1 or cur > max_pages) return max_pages;
    return cur - 1;
}

/// Unsigned wrapping tick-count cooldown check (`GetTickCount()` safe across 49.7-day wrap).
pub fn isInCooldown(now_ms: u32, last_ms: u32, has_swapped: bool, cooldown_ms: u32) bool {
    if (!has_swapped or cooldown_ms == 0) return false;
    return (now_ms -% last_ms) < cooldown_ms;
}

/// Format concise page indicator without item count:
/// - Page 1: `[Stash] Page 1/10 [Base]`
/// - Page N: `[Stash] Page 3/10`
pub fn formatPageBanner(buf: []u8, cur_page: u8, max_pages: u8) []const u8 {
    if (cur_page == 1) {
        return std.fmt.bufPrint(buf, "[Stash] Page 1/{d} [Base]", .{max_pages}) catch "[Stash] Page 1 [Base]";
    }
    return std.fmt.bufPrint(buf, "[Stash] Page {d}/{d}", .{ cur_page, max_pages }) catch "[Stash] Page";
}

/// Format invalid page range error message.
pub fn formatInvalidPageMsg(buf: []u8, max_pages: u8) []const u8 {
    return std.fmt.bufPrint(buf, "[Stash] Invalid page. Use 1-{d}.", .{max_pages}) catch "[Stash] Invalid page.";
}

// ============================================================================
// Host Unit Tests
// ============================================================================

test "parseChatCommand handles all valid commands case-insensitively" {
    try std.testing.expectEqual(ParsedCommand.query, parseChatCommand(".p", 10));
    try std.testing.expectEqual(ParsedCommand.query, parseChatCommand("  .P  ", 10));
    try std.testing.expectEqual(ParsedCommand.query, parseChatCommand(".page", 10));
    try std.testing.expectEqual(ParsedCommand.help, parseChatCommand(".p help", 10));
    try std.testing.expectEqual(ParsedCommand.help, parseChatCommand(".PAGE HELP", 10));
    try std.testing.expectEqual(ParsedCommand.next_page, parseChatCommand(".p+", 10));
    try std.testing.expectEqual(ParsedCommand.next_page, parseChatCommand(".PN", 10));
    try std.testing.expectEqual(ParsedCommand.prev_page, parseChatCommand(".p-", 10));
    try std.testing.expectEqual(ParsedCommand.prev_page, parseChatCommand(".Pp", 10));
    try std.testing.expectEqual(ParsedCommand{ .goto_page = 1 }, parseChatCommand(".p 1", 10));
    try std.testing.expectEqual(ParsedCommand{ .goto_page = 10 }, parseChatCommand(".page   10", 10));
    try std.testing.expectEqual(ParsedCommand{ .goto_page = 50 }, parseChatCommand(".P 50", 50));
}

test "parseChatCommand rejects out-of-range pages and passes through unrelated messages" {
    try std.testing.expectEqual(ParsedCommand.invalid_page, parseChatCommand(".p 0", 10));
    try std.testing.expectEqual(ParsedCommand.invalid_page, parseChatCommand(".p 11", 10));
    try std.testing.expectEqual(ParsedCommand.invalid_page, parseChatCommand(".p -1", 10));
    try std.testing.expectEqual(ParsedCommand.invalid_page, parseChatCommand(".page foo", 10));

    try std.testing.expectEqual(ParsedCommand.not_command, parseChatCommand("hello world", 10));
    try std.testing.expectEqual(ParsedCommand.not_command, parseChatCommand(".players 8", 10));
    try std.testing.expectEqual(ParsedCommand.not_command, parseChatCommand(".ping", 10));
    try std.testing.expectEqual(ParsedCommand.not_command, parseChatCommand(".p1", 10));
    try std.testing.expectEqual(ParsedCommand.not_command, parseChatCommand(".", 10));
    try std.testing.expectEqual(ParsedCommand.not_command, parseChatCommand("", 10));
}

test "nextPage and prevPage wrap around cleanly" {
    try std.testing.expectEqual(@as(u8, 2), nextPage(1, 10));
    try std.testing.expectEqual(@as(u8, 10), nextPage(9, 10));
    try std.testing.expectEqual(@as(u8, 1), nextPage(10, 10));
    try std.testing.expectEqual(@as(u8, 1), nextPage(1, 1));

    try std.testing.expectEqual(@as(u8, 10), prevPage(1, 10));
    try std.testing.expectEqual(@as(u8, 1), prevPage(2, 10));
    try std.testing.expectEqual(@as(u8, 9), prevPage(10, 10));
    try std.testing.expectEqual(@as(u8, 1), prevPage(1, 1));
}

test "isInCooldown enforces 500ms debounce including u32 tick wraparound" {
    try std.testing.expect(!isInCooldown(100, 100, false, 500));
    try std.testing.expect(isInCooldown(1000, 700, true, 500));
    try std.testing.expect(isInCooldown(1199, 700, true, 500));
    try std.testing.expect(!isInCooldown(1200, 700, true, 500));
    // u32 wraparound: last = 0xFFFFFF00, now = 0x00000080 -> elapsed = 0x180 = 384ms < 500ms
    try std.testing.expect(isInCooldown(0x0000_0080, 0xFFFF_FF00, true, 500));
    // elapsed = 0x200 = 512ms >= 500ms
    try std.testing.expect(!isInCooldown(0x0000_0100, 0xFFFF_FF00, true, 500));
}

test "formatPageBanner omits item counts and marks page 1 as [Base]" {
    var buf: [64]u8 = undefined;
    try std.testing.expectEqualStrings("[Stash] Page 1/10 [Base]", formatPageBanner(&buf, 1, 10));
    try std.testing.expectEqualStrings("[Stash] Page 3/10", formatPageBanner(&buf, 3, 10));
    try std.testing.expectEqualStrings("[Stash] Page 50/50", formatPageBanner(&buf, 50, 50));
}
