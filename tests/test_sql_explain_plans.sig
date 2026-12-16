//! EXPLAIN plan shapes as PostgreSQL 18 chooses them (round 2, planner
//! lane): explain_plan.sig's statistics, selectivities, join search and
//! upper planning over tables shaped like the regression suite's (tenk1,
//! onek, int4_tbl, the join tests' small tables). Expected plans are
//! PostgreSQL 18.7's text for the same statements (EXPLAIN (COSTS OFF)).
//! The assertion counter proves this suite ran.
const std = @import("std");
const sql = @import("sql");

const DB = sql.Database(.{ .tables = 16, .columns = 16, .rows_per_table = 10000, .versions_per_table = 10400, .name_bytes = 64, .text_bytes = 160, .nulls_first_ascending = false, .transactions = 4, .expr_nodes = 4096, .relations = 16, .subqueries = 32, .result_rows = 64, .tx_writes = 10400, .table_indexes = 6, .work_rows = 20000 });

var assertions: usize = 0;
var failures: usize = 0;
var db: DB = .{};
var result: DB.Result = .{};

fn check(ok: bool) !void {
    assertions += 1;
    if (!ok) failures += 1;
}

var text_buffer: [16384]u8 = undefined;
/// Plan lines joined by newlines.
fn render(r: *const DB.Result) ![]const u8 {
    var at: usize = 0;
    var cell_buffer: [DB.Io.format_bytes]u8 = undefined;
    for (0..r.row_count) |row| {
        if (row != 0) {
            text_buffer[at] = '\n';
            at += 1;
        }
        const cell = &r.row(row)[0];
        const text = if (cell.* == .null_value) "NULL" else try DB.Io.format(cell, false, DB.Result.default_session, &cell_buffer);
        @memcpy(text_buffer[at..][0..text.len], text);
        at += text.len;
    }
    return text_buffer[0..at];
}

fn exec(source: []const u8) !void {
    db.execute(source, &result) catch |err| {
        std.debug.print("{s}: {s}\n", .{ source, @errorName(err) });
        return err;
    };
}

/// EXPLAIN (COSTS OFF) `query` must print `wanted` (PostgreSQL's lines).
fn plan(query: []const u8, wanted: []const u8) !void {
    var statement: [2048]u8 = undefined;
    const source = try std.fmt.bufPrint(&statement, "EXPLAIN (COSTS OFF) {s}", .{query});
    db.execute(source, &result) catch |err| {
        std.debug.print("{s}: {s}\n", .{ source, @errorName(err) });
        try check(false);
        return;
    };
    const got = try render(&result);
    const ok = std.mem.eql(u8, got, wanted);
    if (!ok) std.debug.print("--- {s}\n{s}\n+++ got\n{s}\n\n", .{ query, wanted, got });
    try check(ok);
}

fn setup() !void {
    try exec("CREATE TABLE int4_tbl (f1 int4)");
    try exec("INSERT INTO int4_tbl VALUES (0), (123456), (-123456), (2147483647), (-2147483647)");
    try exec("VACUUM int4_tbl");
    try exec("CREATE TABLE tenk1 (unique1 int4, unique2 int4, two int4, four int4, ten int4, twenty int4, hundred int4, thousand int4, twothousand int4, fivethous int4, tenthous int4, odd int4, even int4, stringu1 name, stringu2 name, string4 name)");
    try exec("INSERT INTO tenk1 SELECT u, i, u % 2, u % 4, u % 10, u % 20, u % 100, u % 1000, u % 2000, u % 5000, u, (u % 100) * 2, (u % 100) * 2 + 1, 'AAAA' || (u % 26)::text || 'xx', 'BBBB' || (i % 26)::text || 'xx', 'OOOOxx' FROM (SELECT (i * 7919) % 10000 AS u, i FROM generate_series(0, 9999) i) s");
    try exec("CREATE INDEX tenk1_unique1 ON tenk1 USING btree (unique1)");
    try exec("CREATE INDEX tenk1_unique2 ON tenk1 USING btree (unique2)");
    try exec("CREATE INDEX tenk1_hundred ON tenk1 USING btree (hundred)");
    try exec("CREATE INDEX tenk1_thous_tenthous ON tenk1 (thousand, tenthous)");
    try exec("VACUUM ANALYZE tenk1");
    try exec("CREATE TABLE onek (unique1 int4, unique2 int4, two int4, four int4, ten int4, twenty int4, hundred int4, thousand int4, twothousand int4, fivethous int4, tenthous int4, odd int4, even int4, stringu1 name, stringu2 name, string4 name)");
    try exec("INSERT INTO onek SELECT u, i, u % 2, u % 4, u % 10, u % 20, u % 100, u, u, u, u, (u % 100) * 2, (u % 100) * 2 + 1, 'AAAA' || (u % 26)::text || 'xx', 'BBBB' || (i % 26)::text || 'xx', 'OOOOxx' FROM (SELECT (i * 7) % 1000 AS u, i FROM generate_series(0, 999) i) s");
    try exec("CREATE INDEX onek_unique1 ON onek USING btree (unique1 int4_ops)");
    try exec("CREATE INDEX onek_unique2 ON onek USING btree (unique2 int4_ops)");
    try exec("CREATE INDEX onek_hundred ON onek USING btree (hundred int4_ops)");
    try exec("VACUUM ANALYZE onek");
    try exec("CREATE TABLE J1_TBL (i integer, j integer, t text)");
    try exec("CREATE TABLE J2_TBL (i integer, k integer)");
    try exec("INSERT INTO J1_TBL VALUES (1, 4, 'one'), (2, 3, 'two'), (3, 2, 'three'), (4, 1, 'four'), (5, 0, 'five'), (6, 6, 'six'), (7, 7, 'seven'), (8, 8, 'eight'), (0, NULL, 'zero'), (NULL, NULL, 'null'), (NULL, 0, 'zero')");
    try exec("INSERT INTO J2_TBL VALUES (1, -1), (2, 2), (3, -3), (2, 4), (5, -5), (5, -5), (0, NULL), (NULL, NULL), (NULL, 0)");
}

fn scans() !void {
    try plan("SELECT * FROM tenk1", "Seq Scan on tenk1");
    try plan("SELECT * FROM tenk1 WHERE unique1 = 42", "Index Scan using tenk1_unique1 on tenk1\n  Index Cond: (unique1 = 42)");
    try plan("SELECT * FROM tenk1 WHERE unique1 < 10", "Bitmap Heap Scan on tenk1\n  Recheck Cond: (unique1 < 10)\n  ->  Bitmap Index Scan on tenk1_unique1\n        Index Cond: (unique1 < 10)");
    try plan("SELECT unique1 FROM tenk1 WHERE unique1 < 10", "Index Only Scan using tenk1_unique1 on tenk1\n  Index Cond: (unique1 < 10)");
    try plan("SELECT * FROM tenk1 WHERE hundred = 1", "Bitmap Heap Scan on tenk1\n  Recheck Cond: (hundred = 1)\n  ->  Bitmap Index Scan on tenk1_hundred\n        Index Cond: (hundred = 1)");
    try plan("SELECT * FROM tenk1 WHERE ten = 1", "Seq Scan on tenk1\n  Filter: (ten = 1)");
    try plan("SELECT * FROM int4_tbl WHERE f1 > 0", "Seq Scan on int4_tbl\n  Filter: (f1 > 0)");
    try plan("SELECT count(*) FROM tenk1 WHERE ten = 1", "Aggregate\n  ->  Seq Scan on tenk1\n        Filter: (ten = 1)");
    // A whole-index Index Only Scan (all-visible table, covering index).
    try plan("SELECT a.* FROM tenk1 a WHERE unique1 IN (SELECT unique2 FROM tenk1 b)", "Hash Semi Join\n  Hash Cond: (a.unique1 = b.unique2)\n  ->  Seq Scan on tenk1 a\n  ->  Hash\n        ->  Index Only Scan using tenk1_unique2 on tenk1 b");
    try plan("SELECT ten, count(*) FROM tenk1 GROUP BY ten", "HashAggregate\n  Group Key: ten\n  ->  Seq Scan on tenk1");
}

fn joins() !void {
    try plan("SELECT * FROM J1_TBL CROSS JOIN J2_TBL", "Nested Loop\n  ->  Seq Scan on j2_tbl\n  ->  Materialize\n        ->  Seq Scan on j1_tbl");
    try plan("SELECT t1.ten, t2.two FROM onek t1 LEFT JOIN onek t2 ON t1.unique1 = t2.unique1", "Hash Left Join\n  Hash Cond: (t1.unique1 = t2.unique1)\n  ->  Seq Scan on onek t1\n  ->  Hash\n        ->  Seq Scan on onek t2");
    try plan("SELECT a.ten, b.ten FROM tenk1 a, tenk1 b WHERE a.unique1 = b.unique2", "Hash Join\n  Hash Cond: (a.unique1 = b.unique2)\n  ->  Seq Scan on tenk1 a\n  ->  Hash\n        ->  Seq Scan on tenk1 b");
    try plan("SELECT a.ten, i.f1 FROM tenk1 a JOIN int4_tbl i ON a.unique1 = i.f1", "Nested Loop\n  ->  Seq Scan on int4_tbl i\n  ->  Index Scan using tenk1_unique1 on tenk1 a\n        Index Cond: (unique1 = i.f1)");
    try plan("SELECT * FROM int4_tbl a WHERE EXISTS (SELECT 1 FROM tenk1 b WHERE b.unique2 = a.f1)", "Nested Loop Semi Join\n  ->  Seq Scan on int4_tbl a\n  ->  Index Only Scan using tenk1_unique2 on tenk1 b\n        Index Cond: (unique2 = a.f1)");
}

fn subplans() !void {
    try plan("SELECT * FROM int4_tbl WHERE f1 = (SELECT max(f1) FROM int4_tbl)", "Seq Scan on int4_tbl\n  Filter: (f1 = (InitPlan 1).col1)\n  InitPlan 1\n    ->  Aggregate\n          ->  Seq Scan on int4_tbl int4_tbl_1");
    try plan("SELECT f1, (SELECT count(*) FROM tenk1 t WHERE t.ten = i.f1) FROM int4_tbl i", "Seq Scan on int4_tbl i\n  SubPlan 1\n    ->  Aggregate\n          ->  Seq Scan on tenk1 t\n                Filter: (ten = i.f1)");
    try plan("SELECT * FROM int4_tbl WHERE f1 NOT IN (SELECT ten FROM tenk1)", "Seq Scan on int4_tbl\n  Filter: (NOT (ANY (f1 = (hashed SubPlan 1).col1)))\n  SubPlan 1\n    ->  Seq Scan on tenk1");
}

fn partitions() !void {
    try exec("SET enable_partitionwise_join to true");
    try exec("CREATE TABLE prt1 (a int, b int, c varchar) PARTITION BY RANGE(a)");
    try exec("CREATE TABLE prt1_p1 PARTITION OF prt1 FOR VALUES FROM (0) TO (250)");
    try exec("CREATE TABLE prt1_p3 PARTITION OF prt1 FOR VALUES FROM (500) TO (600)");
    try exec("CREATE TABLE prt1_p2 PARTITION OF prt1 FOR VALUES FROM (250) TO (500)");
    try exec("INSERT INTO prt1 SELECT i, i % 25, to_char(i, 'FM0000') FROM generate_series(0, 599) i WHERE i % 2 = 0");
    try exec("CREATE INDEX iprt1_p1_a on prt1_p1(a)");
    try exec("CREATE INDEX iprt1_p2_a on prt1_p2(a)");
    try exec("CREATE INDEX iprt1_p3_a on prt1_p3(a)");
    try exec("ANALYZE prt1");
    try exec("CREATE TABLE prt2 (a int, b int, c varchar) PARTITION BY RANGE(b)");
    try exec("CREATE TABLE prt2_p1 PARTITION OF prt2 FOR VALUES FROM (0) TO (250)");
    try exec("CREATE TABLE prt2_p2 PARTITION OF prt2 FOR VALUES FROM (250) TO (500)");
    try exec("CREATE TABLE prt2_p3 PARTITION OF prt2 FOR VALUES FROM (500) TO (600)");
    try exec("INSERT INTO prt2 SELECT i % 25, i, to_char(i, 'FM0000') FROM generate_series(0, 599) i WHERE i % 3 = 0");
    try exec("CREATE INDEX iprt2_p1_b on prt2_p1(b)");
    try exec("CREATE INDEX iprt2_p2_b on prt2_p2(b)");
    try exec("CREATE INDEX iprt2_p3_b on prt2_p3(b)");
    try exec("ANALYZE prt2");
    try plan("SELECT t1.a, t1.c, t2.b, t2.c FROM prt1 t1, prt2 t2 WHERE t1.a = t2.b AND t1.b = 0 ORDER BY t1.a, t2.b", "Sort\n  Sort Key: t1.a\n  ->  Append\n        ->  Hash Join\n              Hash Cond: (t2_1.b = t1_1.a)\n              ->  Seq Scan on prt2_p1 t2_1\n              ->  Hash\n                    ->  Seq Scan on prt1_p1 t1_1\n                          Filter: (b = 0)\n        ->  Hash Join\n              Hash Cond: (t2_2.b = t1_2.a)\n              ->  Seq Scan on prt2_p2 t2_2\n              ->  Hash\n                    ->  Seq Scan on prt1_p2 t1_2\n                          Filter: (b = 0)\n        ->  Hash Join\n              Hash Cond: (t2_3.b = t1_3.a)\n              ->  Seq Scan on prt2_p3 t2_3\n              ->  Hash\n                    ->  Seq Scan on prt1_p3 t1_3\n                          Filter: (b = 0)");
    try plan("SELECT * FROM prt1 WHERE b = 0", "Append\n  ->  Seq Scan on prt1_p1 prt1_1\n        Filter: (b = 0)\n  ->  Seq Scan on prt1_p2 prt1_2\n        Filter: (b = 0)\n  ->  Seq Scan on prt1_p3 prt1_3\n        Filter: (b = 0)");
    // Pruned to one partition: the scan takes the parent's name.
    try plan("SELECT * FROM prt1 WHERE a = 300 AND b = 0", "Seq Scan on prt1_p2 prt1\n  Filter: ((a = 300) AND (b = 0))");
    try plan("SELECT * FROM prt1 WHERE a > 600", "Result\n  One-Time Filter: false");
}

/// `query`'s first column, one row per line, must be `wanted`.
fn rows(query: []const u8, wanted: []const u8) !void {
    db.execute(query, &result) catch |err| {
        std.debug.print("{s}: {s}\n", .{ query, @errorName(err) });
        try check(false);
        return;
    };
    const got = try render(&result);
    const ok = std.mem.eql(u8, got, wanted);
    if (!ok) std.debug.print("--- {s}\n{s}\n+++ got\n{s}\n\n", .{ query, wanted, got });
    try check(ok);
}

fn distinctOn() !void {
    // ORDER BY ... USING < / > (sortby's USING operator).
    try rows("SELECT unique1 FROM onek WHERE unique1 < 4 ORDER BY unique1 USING >", "3\n2\n1\n0");
    try rows("SELECT unique1 FROM onek WHERE unique1 < 4 ORDER BY two USING <, unique1 USING >", "2\n0\n3\n1");
    try plan("SELECT DISTINCT ON (four) four,two FROM tenk1 WHERE four = 0 ORDER BY 1", "Limit\n  ->  Seq Scan on tenk1\n        Filter: (four = 0)");
    try plan("SELECT DISTINCT ON (four) four,two FROM tenk1 WHERE four = 0 ORDER BY 1,2", "Limit\n  ->  Sort\n        Sort Key: two\n        ->  Seq Scan on tenk1\n              Filter: (four = 0)");
    try plan("SELECT DISTINCT ON (four) four,hundred FROM tenk1 WHERE four = 0 ORDER BY 1,2", "Limit\n  ->  Index Scan using tenk1_hundred on tenk1\n        Filter: (four = 0)");
}

pub fn main() !void {
    try setup();
    try scans();
    try joins();
    try subplans();
    try partitions();
    try distinctOn();
    std.debug.print("explain-plans: {d} assertions, {d} differ\n", .{ assertions, failures });
    if (failures != 0) return error.ExplainPlansContractFailed;
}
