#!/usr/bin/env python3
"""Check src/core/unicode against the Unicode 16.0.0 conformance tests.

Reads NormalizationTest.txt (https://www.unicode.org/Public/16.0.0/ucd/) and
auxiliary/WordBreakTest.txt, auxiliary/SentenceBreakTest.txt and
auxiliary/GraphemeBreakTest.txt from one directory, writes them as a Sig test
into a scratch directory (the test files are Unicode's: they are not copied
into this repository), and runs it with `sig test` against the module:

- every NormalizationTest line's five invariants for NFC, NFD, NFKC and NFKD,
  and every code point not in its part 1 unchanged by all four forms;
- every boundary (and non-boundary) in the three break tests.

usage: check_unicode_conformance.py <ucd-dir> [scratch-dir]
(SIG names the compiler; default `sig` on the PATH.)
"""
import os
import subprocess
import sys
import tempfile
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
MODULE = ROOT / 'src' / 'core' / 'unicode' / 'unicode.sig'


def lit(codes):
    """A Sig string literal holding `codes` (scalars) as UTF-8."""
    return '"' + ''.join(f'\\u{{{c:X}}}' for c in codes) + '"'


def normalization(path):
    cases = []
    part1 = set()
    part = None
    for line in path.read_text(encoding='utf8').splitlines():
        if line.startswith('@Part'):
            part = line.split()[0]
            continue
        line = line.split('#', 1)[0].strip()
        if not line:
            continue
        cols = [[int(x, 16) for x in c.split()] for c in line.split(';')[:5]]
        if part == '@Part1':
            part1.add(cols[0][0])
        cases.append(cols)
    return cases, sorted(part1)


def breaks(path):
    """(scalars, [boundary after each scalar but the last])."""
    out = []
    for line in path.read_text(encoding='utf8').splitlines():
        line = line.split('#', 1)[0].strip()
        if not line:
            continue
        tokens = line.split()
        codes = [int(t, 16) for t in tokens[1::2]]
        marks = [t == '÷' for t in tokens[2:-1:2]]
        out.append((codes, marks))
    return out


def main():
    ucd = Path(sys.argv[1])
    scratch = Path(sys.argv[2]) if len(sys.argv) > 2 else Path(tempfile.mkdtemp(prefix='unicode-conformance-'))
    scratch.mkdir(parents=True, exist_ok=True)
    norm, part1 = normalization(ucd / 'NormalizationTest.txt')
    word = breaks(ucd / 'WordBreakTest.txt')
    sentence = breaks(ucd / 'SentenceBreakTest.txt')
    grapheme = breaks(ucd / 'GraphemeBreakTest.txt')

    src = ['const std = @import("std");\n', 'const u = @import("unicode");\n\n',
           'const Norm = [5][]const u8;\n', 'const norm = [_]Norm{\n']
    for cols in norm:
        src.append('    .{ ' + ', '.join(lit(c) for c in cols) + ' },\n')
    src.append('};\n\nconst part1 = [_]u21{\n')
    for i in range(0, len(part1), 12):
        src.append('    ' + ', '.join(f'0x{c:X}' for c in part1[i:i + 12]) + ',\n')
    src.append('};\n\nconst Break = struct { text: []const u8, marks: []const bool };\n')
    for name, cases in (('word', word), ('sentence', sentence), ('grapheme', grapheme)):
        src.append(f'const {name}_cases = [_]Break{{\n')
        for codes, marks in cases:
            m = ', '.join('true' if b else 'false' for b in marks)
            src.append(f'    .{{ .text = {lit(codes)}, .marks = &[_]bool{{{m}}} }},\n')
        src.append('};\n')
    src.append(r'''
fn form(text: []const u8, f: u.Form, buf: []u8) []const u8 {
    return buf[0..u.normalize(text, f, buf).?];
}

test "NormalizationTest" {
    var a: [256]u8 = undefined;
    var failed: usize = 0;
    for (norm, 0..) |c, line| {
        // c2 == NFC(c1..c3), c4 == NFC(c4, c5); c3 == NFD(c1..c3), c5 == NFD(c4, c5);
        // c4 == NFKC(c1..c5); c5 == NFKD(c1..c5)
        const checks = [_]struct { want: usize, from: []const usize, f: u.Form }{
            .{ .want = 1, .from = &.{ 0, 1, 2 }, .f = .nfc },
            .{ .want = 3, .from = &.{ 3, 4 }, .f = .nfc },
            .{ .want = 2, .from = &.{ 0, 1, 2 }, .f = .nfd },
            .{ .want = 4, .from = &.{ 3, 4 }, .f = .nfd },
            .{ .want = 3, .from = &.{ 0, 1, 2, 3, 4 }, .f = .nfkc },
            .{ .want = 4, .from = &.{ 0, 1, 2, 3, 4 }, .f = .nfkd },
        };
        for (checks) |k| for (k.from) |i| {
            if (!std.mem.eql(u8, form(c[i], k.f, &a), c[k.want])) {
                failed += 1;
                if (failed <= 20) std.debug.print("normalization line {d}: column {d} to {s}\n", .{ line, i + 1, @tagName(k.f) });
            }
        };
    }
    // Every other code point is unchanged by every form.
    var next: usize = 0;
    var cp: u21 = 0;
    var one: [4]u8 = undefined;
    while (cp <= 0x10FFFF) : (cp += 1) {
        if (cp >= 0xD800 and cp <= 0xDFFF) continue;
        if (next < part1.len and part1[next] == cp) {
            next += 1;
            continue;
        }
        const t = one[0..u.encode(cp, &one)];
        for ([_]u.Form{ .nfc, .nfd, .nfkc, .nfkd }) |f| if (!std.mem.eql(u8, form(t, f, &a), t)) {
            failed += 1;
            if (failed <= 20) std.debug.print("U+{X} changed by {s}\n", .{ cp, @tagName(f) });
        };
    }
    std.debug.print("NormalizationTest: {d} lines, {d} failed\n", .{ norm.len, failed });
    try std.testing.expectEqual(@as(usize, 0), failed);
}

fn checkBreaks(name: []const u8, cases: []const Break, comptime at: fn ([]const u8, usize) bool) !void {
    var failed: usize = 0;
    for (cases, 0..) |c, line| {
        var i: usize = 0;
        var k: usize = 0;
        var wrong = false;
        while (true) {
            var j = i;
            _ = u.decode(c.text, &j);
            if (j >= c.text.len) break;
            if (at(c.text, j) != c.marks[k]) wrong = true;
            i = j;
            k += 1;
        }
        if (wrong) {
            failed += 1;
            if (failed <= 20) std.debug.print("{s} case {d} wrong\n", .{ name, line });
        }
    }
    std.debug.print("{s}: {d} cases, {d} failed\n", .{ name, cases.len, failed });
    try std.testing.expectEqual(@as(usize, 0), failed);
}

fn graphemeAt(text: []const u8, at: usize) bool {
    // a boundary at `at` when the character before it ends there
    var i: usize = 0;
    while (i < at) i = u.nextBoundary(text, i);
    return i == at;
}

test "WordBreakTest" {
    try checkBreaks("WordBreakTest", &word_cases, u.isWordBoundary);
}
test "SentenceBreakTest" {
    try checkBreaks("SentenceBreakTest", &sentence_cases, u.isSentenceBoundary);
}
test "GraphemeBreakTest" {
    try checkBreaks("GraphemeBreakTest", &grapheme_cases, graphemeAt);
}
''')
    test = scratch / 'conformance.sig'
    test.write_text(''.join(src), encoding='utf8', newline='\n')
    sig = os.environ.get('SIG', 'sig')
    cmd = [sig, 'test', '--dep', 'unicode', f'-Mroot={test}', f'-Municode={MODULE}']
    print(' '.join(cmd), flush=True)
    sys.exit(subprocess.run(cmd).returncode)


if __name__ == '__main__':
    main()
