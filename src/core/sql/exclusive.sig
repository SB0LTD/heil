//! Reader exclusion for a statement writer (RamSQL phase 1).
//!
//! A server may run a writer's statement while detached readers read the
//! same store: creating a version, marking a deletion, allocating a row and
//! the single-slot hash index inserts leave every reader's view unchanged
//! (pending stamps are invisible) and are stored in an order a concurrent
//! reader can follow. Everything else a statement can do to shared storage
//! (publication and the csn advance, undo and reclamation, backward-shift
//! index deletes, tree index edits, bank growth, moves and compaction,
//! value-heap collection, catalog and DDL changes, NOTIFY) calls `require`
//! first. The server's hook then drains the readers, and keeps them out
//! until the statement's writer section ends. With no hook installed (the
//! default, and every embedder that always holds readers out) it is a no-op.
const std = @import("std");

/// Installed once at server start, before any reader runs.
pub var hook: ?*const fn () void = null;

pub inline fn require() void {
    if (hook) |drain| drain();
}

/// Writer-side store of a word a concurrent reader may load: everything the
/// writer stored before it (the version it names) is visible first.
pub inline fn publishWord(comptime T: type, ptr: *T, value: T) void {
    @atomicStore(T, ptr, value, .release);
}
