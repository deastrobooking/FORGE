//! Bounded undo and redo for editor documents. Commands carry their before and after values, so
//! reversing one needs no recomputation. A continuous gesture (a slider drag, a brush stroke)
//! merges into one entry through the command's own `coalesce`. Fixed capacity: no allocation.
//!
//! An editor's undo is this one history, or reports itself through `Readout` when it must keep its
//! own storage, so UNDO and REDO read and behave the same in every editor of a game: a new edit
//! drops the redo tail, the oldest step falls off a full history, and a panel can show how many
//! steps each button has (`Readout.label`). On a keyboard Z undoes and Shift+Z redoes
//! (`Step.ofKey`). Drawing the buttons is the game's.
const std = @import("std");

/// Which way an editor is asked to step.
pub const Step = enum {
    undo,
    redo,

    /// The keyboard rule every editor follows, given that Z was pressed.
    pub fn ofKey(shift: bool) Step {
        return if (shift) .redo else .undo;
    }

    /// What an editor says when there is no step that way.
    pub fn nothing(self: Step) []const u8 {
        return if (self == .redo) "NOTHING TO REDO" else "NOTHING TO UNDO";
    }
};

/// What a panel shows of a history: how many steps UNDO and REDO each have.
pub const Readout = struct {
    undo: usize = 0,
    redo: usize = 0,

    /// For a history kept as `cursor` applied entries out of `len`.
    pub fn of(cursor: usize, len: usize) Readout {
        return .{ .undo = @min(cursor, len), .redo = len - @min(cursor, len) };
    }

    pub fn steps(self: Readout, step: Step) usize {
        return if (step == .redo) self.redo else self.undo;
    }

    /// The button's label: the word alone when it has nothing to do, else with its step count.
    pub fn label(self: Readout, step: Step, buffer: []u8) []const u8 {
        const word: []const u8 = if (step == .redo) "REDO" else "UNDO";
        const n = self.steps(step);
        if (n == 0) return word;
        return std.fmt.bufPrint(buffer, "{s} {d}", .{ word, n }) catch word;
    }
};

/// A command that is the whole document before and after an edit, for documents small enough to
/// copy. Edits that share a non-zero `gesture` (one held slider) merge into one step.
pub fn Snapshot(comptime T: type) type {
    return struct {
        before: T,
        after: T,
        gesture: u32 = 0,

        pub fn coalesce(self: *@This(), next: @This()) bool {
            if (self.gesture == 0 or self.gesture != next.gesture) return false;
            self.after = next.after;
            return true;
        }
    };
}

/// `Command` must provide `pub fn coalesce(self: *Command, next: Command) bool`, which merges
/// `next` into `self` and returns true when both belong to the same gesture.
pub fn History(comptime Command: type, comptime capacity: usize) type {
    return struct {
        const Self = @This();
        items: [capacity]Command = undefined,
        /// Entries that exist; `cursor` of them are applied and the rest are redo.
        len: usize = 0,
        cursor: usize = 0,

        pub fn push(self: *Self, command: Command) void {
            self.len = self.cursor; // a new edit discards the redo tail
            if (self.cursor > 0 and self.items[self.cursor - 1].coalesce(command)) return;
            if (self.cursor == capacity) {
                std.mem.copyForwards(Command, self.items[0 .. capacity - 1], self.items[1..capacity]);
                self.cursor -= 1;
            }
            self.items[self.cursor] = command;
            self.cursor += 1;
            self.len = self.cursor;
        }

        /// The command to reverse, or null at the start of history.
        pub fn undo(self: *Self) ?Command {
            if (self.cursor == 0) return null;
            self.cursor -= 1;
            return self.items[self.cursor];
        }

        /// The command to re-apply, or null at the end of history.
        pub fn redo(self: *Self) ?Command {
            if (self.cursor == self.len) return null;
            defer self.cursor += 1;
            return self.items[self.cursor];
        }

        /// The command one step `way`, or null when there is none.
        pub fn step(self: *Self, way: Step) ?Command {
            return if (way == .redo) self.redo() else self.undo();
        }

        pub fn readout(self: *const Self) Readout {
            return .of(self.cursor, self.len);
        }

        /// Forgets every step: the document was replaced by another.
        pub fn clear(self: *Self) void {
            self.len = 0;
            self.cursor = 0;
        }
    };
}

const TestCommand = struct {
    gesture: u32,
    before: f32,
    after: f32,
    pub fn coalesce(self: *TestCommand, next: TestCommand) bool {
        if (self.gesture != next.gesture) return false;
        self.after = next.after;
        return true;
    }
};

test "history undoes, redoes, merges a gesture into one entry and drops the redo tail" {
    var history: History(TestCommand, 4) = .{};
    history.push(.{ .gesture = 1, .before = 0, .after = 1 });
    history.push(.{ .gesture = 1, .before = 1, .after = 2 }); // same drag
    try std.testing.expectEqual(@as(usize, 1), history.cursor);
    const undone = history.undo().?;
    try std.testing.expectEqual(@as(f32, 2), undone.after);
    try std.testing.expectEqual(@as(f32, 0), undone.before); // the first before survives the merge
    try std.testing.expect(history.undo() == null);
    try std.testing.expect(history.redo() != null);
    _ = history.undo();
    history.push(.{ .gesture = 2, .before = 0, .after = 5 });
    try std.testing.expect(history.redo() == null); // the old redo entry is gone
    for (3..13) |g| history.push(.{ .gesture = @intCast(g), .before = 0, .after = 1 });
    try std.testing.expectEqual(@as(usize, 4), history.len); // bounded: the oldest are dropped
}

test "history readout counts both ways, labels the buttons and follows the keyboard rule" {
    const t = std.testing;
    var history: History(Snapshot(u8), 4) = .{};
    var buffer: [16]u8 = undefined;
    try t.expectEqualDeep(Readout{}, history.readout());
    try t.expectEqualStrings("UNDO", history.readout().label(.undo, &buffer));
    try t.expectEqualStrings("REDO", history.readout().label(.redo, &buffer));
    history.push(.{ .before = 0, .after = 1 });
    history.push(.{ .before = 1, .after = 2 });
    history.push(.{ .before = 2, .after = 3 });
    try t.expectEqualDeep(Readout{ .undo = 3 }, history.readout());
    try t.expectEqual(@as(u8, 2), history.step(.undo).?.before);
    try t.expectEqualDeep(Readout{ .undo = 2, .redo = 1 }, history.readout());
    try t.expectEqualStrings("UNDO 2", history.readout().label(.undo, &buffer));
    try t.expectEqualStrings("REDO 1", history.readout().label(.redo, &buffer));
    try t.expectEqual(@as(u8, 3), history.step(.redo).?.after);
    try t.expect(history.step(.redo) == null);
    // A new edit after an undo drops the redo tail.
    _ = history.step(.undo);
    history.push(.{ .before = 2, .after = 9 });
    try t.expectEqualDeep(Readout{ .undo = 3 }, history.readout());
    history.clear();
    try t.expectEqualDeep(Readout{}, history.readout());
    try t.expect(history.step(.undo) == null);

    try t.expectEqual(Step.undo, Step.ofKey(false));
    try t.expectEqual(Step.redo, Step.ofKey(true));
    try t.expectEqualStrings("NOTHING TO UNDO", Step.undo.nothing());
    try t.expectEqualStrings("NOTHING TO REDO", Step.redo.nothing());
    // A readout made from another editor's own counters never underflows.
    try t.expectEqualDeep(Readout{ .undo = 2, .redo = 0 }, Readout.of(5, 2));
}

test "snapshots with one gesture merge into one step and unmarked ones never do" {
    const t = std.testing;
    var history: History(Snapshot(f32), 8) = .{};
    history.push(.{ .before = 0, .after = 1, .gesture = 7 });
    history.push(.{ .before = 1, .after = 2, .gesture = 7 });
    history.push(.{ .before = 2, .after = 3, .gesture = 8 });
    history.push(.{ .before = 3, .after = 4 });
    history.push(.{ .before = 4, .after = 5 });
    try t.expectEqual(@as(usize, 4), history.readout().undo);
    try t.expectEqual(@as(f32, 0), history.items[0].before);
    try t.expectEqual(@as(f32, 2), history.items[0].after);
}
