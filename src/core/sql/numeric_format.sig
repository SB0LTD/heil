//! PostgreSQL's numeric to_char (formatting.c: NUMDesc_prepare,
//! NUM_processor in to_char mode, int4/int8/float4/float8/numeric_to_char)
//! over caller-owned buffers. No heap or shared state. The C locale's
//! symbols: '.', ',', '-', '+' and a blank currency symbol.

const std = @import("std");

pub const Error = error{ Syntax, TextCapacity, IntegerOverflow, InvalidTextRepresentation };

/// The message (and detail) of a rejected format picture.
pub const Failure = struct {
    message: []const u8 = "",
    detail: []const u8 = "",
};

const max_nodes = 512;
const max_roman = 15;
/// Digits a value's decimal text may carry (an exact double needs 767).
const max_digits = 2048;

const Kind = enum(u8) { comma, dec, zero, nine, b, c, d, e, fm, g, l, mi, pl, pr, rn, sg, sp, s, th, v, rn_lower, th_lower, char };

const Keyword = struct { name: []const u8, kind: Kind };

/// NUM_keywords in PostgreSQL's order: the first entry with the current
/// first character whose name is a prefix of the remaining text wins.
const keywords = [_]Keyword{
    .{ .name = ",", .kind = .comma },   .{ .name = ".", .kind = .dec },   .{ .name = "0", .kind = .zero },
    .{ .name = "9", .kind = .nine },    .{ .name = "B", .kind = .b },     .{ .name = "C", .kind = .c },
    .{ .name = "D", .kind = .d },       .{ .name = "EEEE", .kind = .e },  .{ .name = "FM", .kind = .fm },
    .{ .name = "G", .kind = .g },       .{ .name = "L", .kind = .l },     .{ .name = "MI", .kind = .mi },
    .{ .name = "PL", .kind = .pl },     .{ .name = "PR", .kind = .pr },   .{ .name = "RN", .kind = .rn },
    .{ .name = "SG", .kind = .sg },     .{ .name = "SP", .kind = .sp },   .{ .name = "S", .kind = .s },
    .{ .name = "TH", .kind = .th },     .{ .name = "V", .kind = .v },     .{ .name = "b", .kind = .b },
    .{ .name = "c", .kind = .c },       .{ .name = "d", .kind = .d },     .{ .name = "eeee", .kind = .e },
    .{ .name = "fm", .kind = .fm },     .{ .name = "g", .kind = .g },     .{ .name = "l", .kind = .l },
    .{ .name = "mi", .kind = .mi },     .{ .name = "pl", .kind = .pl },   .{ .name = "pr", .kind = .pr },
    .{ .name = "rn", .kind = .rn_lower }, .{ .name = "sg", .kind = .sg }, .{ .name = "sp", .kind = .sp },
    .{ .name = "s", .kind = .s },       .{ .name = "th", .kind = .th_lower }, .{ .name = "v", .kind = .v },
};

const Node = struct { kind: Kind, start: u32 = 0, len: u8 = 0 };

const F = struct {
    const decimal: u16 = 1 << 1;
    const ldecimal: u16 = 1 << 2;
    const zero: u16 = 1 << 3;
    const blank: u16 = 1 << 4;
    const fillmode: u16 = 1 << 5;
    const lsign: u16 = 1 << 6;
    const bracket: u16 = 1 << 7;
    const minus: u16 = 1 << 8;
    const plus: u16 = 1 << 9;
    const roman: u16 = 1 << 10;
    const multi: u16 = 1 << 11;
    const plus_post: u16 = 1 << 12;
    const minus_post: u16 = 1 << 13;
    const eeee: u16 = 1 << 14;
};

const LSign = enum { none, pre, post };

const Desc = struct {
    pre: i32 = 0,
    post: i32 = 0,
    lsign: LSign = .none,
    flag: u16 = 0,
    pre_lsign_num: i32 = 0,
    multi: i32 = 0,
    zero_start: i32 = 0,
    zero_end: i32 = 0,
    fn is(self: *const Desc, bit: u16) bool {
        return self.flag & bit != 0;
    }
};

const Picture = struct {
    nodes: [max_nodes]Node = undefined,
    count: usize = 0,
    desc: Desc = .{},
};

fn reject(failure: *Failure, message: []const u8, detail: []const u8) Error {
    failure.* = .{ .message = message, .detail = detail };
    return error.Syntax;
}

/// NUMDesc_prepare for one action node.
fn prepare(num: *Desc, kind: Kind, failure: *Failure) Error!void {
    if (num.is(F.eeee) and kind != .e) return reject(failure, "\"EEEE\" must be the last pattern used", "");
    switch (kind) {
        .nine => {
            if (num.is(F.bracket)) return reject(failure, "\"9\" must be ahead of \"PR\"", "");
            if (num.is(F.multi)) {
                num.multi += 1;
            } else if (num.is(F.decimal)) num.post += 1 else num.pre += 1;
        },
        .zero => {
            if (num.is(F.bracket)) return reject(failure, "\"0\" must be ahead of \"PR\"", "");
            if (!num.is(F.zero) and !num.is(F.decimal)) {
                num.flag |= F.zero;
                num.zero_start = num.pre + 1;
            }
            if (!num.is(F.decimal)) num.pre += 1 else num.post += 1;
            num.zero_end = num.pre + num.post;
        },
        .b => if (num.pre == 0 and num.post == 0 and !num.is(F.zero)) {
            num.flag |= F.blank;
        },
        .d, .dec => {
            if (kind == .d) num.flag |= F.ldecimal;
            if (num.is(F.decimal)) return reject(failure, "multiple decimal points", "");
            if (num.is(F.multi)) return reject(failure, "cannot use \"V\" and decimal point together", "");
            num.flag |= F.decimal;
        },
        .fm => num.flag |= F.fillmode,
        .s => {
            if (num.is(F.lsign)) return reject(failure, "cannot use \"S\" twice", "");
            if (num.is(F.plus) or num.is(F.minus) or num.is(F.bracket)) return reject(failure, "cannot use \"S\" and \"PL\"/\"MI\"/\"SG\"/\"PR\" together", "");
            if (!num.is(F.decimal)) {
                num.lsign = .pre;
                num.pre_lsign_num = num.pre;
                num.flag |= F.lsign;
            } else if (num.lsign == .none) {
                num.lsign = .post;
                num.flag |= F.lsign;
            }
        },
        .mi => {
            if (num.is(F.lsign)) return reject(failure, "cannot use \"S\" and \"MI\" together", "");
            num.flag |= F.minus;
            if (num.is(F.decimal)) num.flag |= F.minus_post;
        },
        .pl => {
            if (num.is(F.lsign)) return reject(failure, "cannot use \"S\" and \"PL\" together", "");
            num.flag |= F.plus;
            if (num.is(F.decimal)) num.flag |= F.plus_post;
        },
        .sg => {
            if (num.is(F.lsign)) return reject(failure, "cannot use \"S\" and \"SG\" together", "");
            num.flag |= F.minus | F.plus;
        },
        .pr => {
            if (num.is(F.lsign) or num.is(F.plus) or num.is(F.minus)) return reject(failure, "cannot use \"PR\" and \"S\"/\"PL\"/\"MI\"/\"SG\" together", "");
            num.flag |= F.bracket;
        },
        .rn, .rn_lower => {
            if (num.is(F.roman)) return reject(failure, "cannot use \"RN\" twice", "");
            num.flag |= F.roman;
        },
        .v => {
            if (num.is(F.decimal)) return reject(failure, "cannot use \"V\" and decimal point together", "");
            num.flag |= F.multi;
        },
        .e => {
            if (num.is(F.eeee)) return reject(failure, "cannot use \"EEEE\" twice", "");
            if (num.is(F.blank) or num.is(F.fillmode) or num.is(F.lsign) or num.is(F.bracket) or num.is(F.minus) or
                num.is(F.plus) or num.is(F.roman) or num.is(F.multi))
                return reject(failure, "\"EEEE\" is incompatible with other formats", "\"EEEE\" may only be used together with digit and decimal point patterns.");
            num.flag |= F.eeee;
        },
        else => {},
    }
    if (num.is(F.roman) and (num.flag & ~(F.roman | F.fillmode)) != 0)
        return reject(failure, "\"RN\" is incompatible with other formats", "\"RN\" may only be used together with \"FM\".");
}

fn keywordAt(text: []const u8) ?Keyword {
    const first = text[0];
    if (first <= ' ' or first >= '~') return null;
    for (keywords) |keyword| {
        if (keyword.name[0] != first) continue;
        if (std.mem.startsWith(u8, text, keyword.name)) return keyword;
    }
    return null;
}

fn charLength(byte: u8) usize {
    if (byte < 0x80) return 1;
    if (byte >= 0xf0) return 4;
    if (byte >= 0xe0) return 3;
    if (byte >= 0xc0) return 2;
    return 1;
}

/// parse_format for the NUM keywords.
fn parse(format: []const u8, picture: *Picture, failure: *Failure) Error!void {
    var at: usize = 0;
    while (at < format.len) {
        if (picture.count == max_nodes) return error.TextCapacity;
        if (keywordAt(format[at..])) |keyword| {
            picture.nodes[picture.count] = .{ .kind = keyword.kind };
            picture.count += 1;
            at += keyword.name.len;
            try prepare(&picture.desc, keyword.kind, failure);
            continue;
        }
        if (format[at] == '"') {
            at += 1;
            while (at < format.len) {
                if (format[at] == '"') {
                    at += 1;
                    break;
                }
                if (format[at] == '\\' and at + 1 < format.len) at += 1;
                const len = @min(charLength(format[at]), format.len - at);
                if (picture.count == max_nodes) return error.TextCapacity;
                picture.nodes[picture.count] = .{ .kind = .char, .start = @intCast(at), .len = @intCast(len) };
                picture.count += 1;
                at += len;
            }
            continue;
        }
        if (format[at] == '\\' and at + 1 < format.len and format[at + 1] == '"') at += 1;
        const len = @min(charLength(format[at]), format.len - at);
        picture.nodes[picture.count] = .{ .kind = .char, .start = @intCast(at), .len = @intCast(len) };
        picture.count += 1;
        at += len;
    }
}

const Out = struct {
    buf: []u8,
    len: usize = 0,
    fn put(self: *Out, byte: u8) Error!void {
        if (self.len == self.buf.len) return error.TextCapacity;
        self.buf[self.len] = byte;
        self.len += 1;
    }
    fn add(self: *Out, bytes: []const u8) Error!void {
        for (bytes) |byte| try self.put(byte);
    }
};

/// NUM_processor (to_char direction) over the prepared number string.
const Processor = struct {
    num: *Desc,
    number: []const u8,
    format: []const u8,
    out: Out,
    sign: u8,
    sign_wrote: bool = false,
    num_count: i32 = 0,
    num_curr: i32 = 0,
    num_in: bool = false,
    out_pre_spaces: i32 = 0,
    number_p: usize = 0,
    last_relevant: ?usize = null,

    fn at(self: *const Processor, index: usize) u8 {
        return if (index < self.number.len) self.number[index] else 0;
    }

    fn lastIsPoint(self: *const Processor) bool {
        return if (self.last_relevant) |index| self.at(index) == '.' else false;
    }

    fn predecSpace(self: *const Processor) bool {
        return !self.num.is(F.zero) and self.number_p == 0 and self.at(0) == '0' and self.num.post != 0;
    }

    fn numpart(self: *Processor, kind: Kind) Error!void {
        const num = self.num;
        if (num.is(F.roman)) return;
        self.num_in = false;
        if (!self.sign_wrote and (self.num_curr >= self.out_pre_spaces or (num.is(F.zero) and num.zero_start == self.num_curr)) and
            (!self.predecSpace() or self.lastIsPoint()))
        {
            if (num.is(F.lsign)) {
                if (num.lsign == .pre) {
                    try self.out.add(if (self.sign == '-') "-" else "+");
                    self.sign_wrote = true;
                }
            } else if (num.is(F.bracket)) {
                try self.out.put(if (self.sign == '+') ' ' else '<');
                self.sign_wrote = true;
            } else if (self.sign == '+') {
                if (!num.is(F.fillmode)) try self.out.put(' ');
                self.sign_wrote = true;
            } else if (self.sign == '-') {
                try self.out.put('-');
                self.sign_wrote = true;
            }
        }
        if (kind == .nine or kind == .zero or kind == .d or kind == .dec) {
            if (self.num_curr < self.out_pre_spaces and (num.zero_start > self.num_curr or !num.is(F.zero))) {
                if (!num.is(F.fillmode)) try self.out.put(' ');
            } else if (num.is(F.zero) and self.num_curr < self.out_pre_spaces and num.zero_start <= self.num_curr) {
                try self.out.put('0');
                self.num_in = true;
            } else {
                if (self.at(self.number_p) == '.') {
                    if (!self.lastIsPoint()) {
                        try self.out.put('.');
                    } else if (num.is(F.fillmode) and self.lastIsPoint()) try self.out.put('.');
                } else {
                    if (self.last_relevant != null and self.number_p > self.last_relevant.? and kind != .zero) {
                        // trailing fraction zeros after FM's last relevant digit
                    } else if (self.predecSpace()) {
                        if (!num.is(F.fillmode)) {
                            try self.out.put(' ');
                        } else if (self.lastIsPoint()) try self.out.put('0');
                    } else {
                        try self.out.put(self.at(self.number_p));
                        self.num_in = true;
                    }
                }
                if (self.at(self.number_p) != 0) self.number_p += 1;
            }
            var end = self.num_count + @as(i32, @intFromBool(self.out_pre_spaces != 0)) + @as(i32, @intFromBool(num.is(F.decimal)));
            if (self.last_relevant) |index| if (index == self.number_p) {
                end = self.num_curr;
            };
            if (self.num_curr + 1 == end) {
                if (self.sign_wrote and num.is(F.bracket)) {
                    try self.out.put(if (self.sign == '+') ' ' else '>');
                } else if (num.is(F.lsign) and num.lsign == .post) {
                    try self.out.add(if (self.sign == '-') "-" else "+");
                }
            }
        }
        self.num_curr += 1;
    }

    fn run(self: *Processor, picture: *const Picture) Error![]const u8 {
        const num = self.num;
        if (num.zero_start != 0) num.zero_start -= 1;
        if (num.is(F.eeee)) {
            try self.out.add(self.number);
            return self.out.buf[0..self.out.len];
        }
        if (num.is(F.plus) or num.is(F.minus)) {
            self.sign_wrote = !(num.is(F.plus) and !num.is(F.minus));
        } else {
            if (self.sign != '-' and num.is(F.fillmode)) num.flag &= ~F.bracket;
            self.sign_wrote = self.sign == '+' and num.is(F.fillmode) and !num.is(F.lsign);
            if (num.lsign == .pre and num.pre == num.pre_lsign_num) num.lsign = .post;
        }
        self.num_count = num.post + num.pre - 1;
        if (num.is(F.fillmode) and num.is(F.decimal)) {
            self.last_relevant = lastRelevantDecimal(self.number);
            if (self.last_relevant != null and num.zero_end > self.out_pre_spaces) {
                var last_zero: usize = self.number.len - 1;
                last_zero = @min(last_zero, @as(usize, @intCast(num.zero_end - self.out_pre_spaces)));
                if (self.last_relevant.? < last_zero) self.last_relevant = last_zero;
            }
        }
        if (!self.sign_wrote and self.out_pre_spaces == 0) self.num_count += 1;
        self.number_p = 0;
        for (picture.nodes[0..picture.count]) |node| {
            if (node.kind == .char) {
                try self.out.add(self.format[node.start..][0..node.len]);
                continue;
            }
            switch (node.kind) {
                .nine, .zero, .dec, .d => try self.numpart(node.kind),
                .comma => {
                    if (!self.num_in) {
                        if (num.is(F.fillmode)) continue;
                        try self.out.put(' ');
                    } else try self.out.put(',');
                },
                .g => {
                    if (!self.num_in) {
                        if (num.is(F.fillmode)) continue;
                        try self.out.put(' ');
                    } else try self.out.put(',');
                },
                .l => try self.out.put(' '),
                .rn, .rn_lower => {
                    const roman = self.number[@min(self.number_p, self.number.len)..];
                    if (!num.is(F.fillmode)) for (roman.len..max_roman) |_| try self.out.put(' ');
                    for (roman) |byte| try self.out.put(if (node.kind == .rn_lower) std.ascii.toLower(byte) else byte);
                },
                .th, .th_lower => {
                    if (num.is(F.roman) or self.at(0) == '#' or self.sign == '-' or num.is(F.decimal)) continue;
                    try self.out.add(try ordinalSuffix(self.number, node.kind == .th));
                },
                .mi => {
                    if (self.sign == '-') {
                        try self.out.put('-');
                    } else if (num.is(F.fillmode)) continue else try self.out.put(' ');
                },
                .pl => {
                    if (self.sign == '+') {
                        try self.out.put('+');
                    } else if (num.is(F.fillmode)) continue else try self.out.put(' ');
                },
                .sg => try self.out.put(self.sign),
                else => {},
            }
        }
        // A NUL written from past the number's end ends the C string.
        const text = self.out.buf[0..self.out.len];
        return text[0 .. std.mem.indexOfScalar(u8, text, 0) orelse text.len];
    }
};

/// get_last_relevant_decnum: the last non-zero fraction digit, else the
/// point; null without a point.
fn lastRelevantDecimal(number: []const u8) ?usize {
    const point = std.mem.indexOfScalar(u8, number, '.') orelse return null;
    var result = point;
    for (number[point + 1 ..], point + 1..) |byte, index| if (byte != '0') {
        result = index;
    };
    return result;
}

fn ordinalSuffix(number: []const u8, upper: bool) Error![]const u8 {
    if (number.len == 0 or !std.ascii.isDigit(number[number.len - 1])) return error.InvalidTextRepresentation;
    var last = number[number.len - 1];
    if (number.len > 1 and number[number.len - 2] == '1') last = 0;
    return switch (last) {
        '1' => if (upper) "ST" else "st",
        '2' => if (upper) "ND" else "nd",
        '3' => if (upper) "RD" else "rd",
        else => if (upper) "TH" else "th",
    };
}

fn romanOf(value: i64, out: *[max_roman]u8) []const u8 {
    if (value > 3999 or value < 1) {
        @memset(out, '#');
        return out[0..];
    }
    const thousands = [_][]const u8{ "", "M", "MM", "MMM" };
    const hundreds = [_][]const u8{ "", "C", "CC", "CCC", "CD", "D", "DC", "DCC", "DCCC", "CM" };
    const tens = [_][]const u8{ "", "X", "XX", "XXX", "XL", "L", "LX", "LXX", "LXXX", "XC" };
    const ones = [_][]const u8{ "", "I", "II", "III", "IV", "V", "VI", "VII", "VIII", "IX" };
    const n: usize = @intCast(value);
    var len: usize = 0;
    for ([_][]const u8{ thousands[n / 1000], hundreds[(n / 100) % 10], tens[(n / 10) % 10], ones[n % 10] }) |part| {
        @memcpy(out[len..][0..part.len], part);
        len += part.len;
    }
    return out[0..len];
}

// ---- decimal values ---------------------------------------------------

/// |value| = 0.d0 d1 d2 ... scaled so digits[0] sits at 10^exponent.
const Decimal = struct {
    digits: []const u8,
    exponent: i32,
    negative: bool,

    fn digitAt(self: *const Decimal, power: i32) u8 {
        const index = @as(i64, self.exponent) - power;
        if (index < 0 or index >= self.digits.len) return 0;
        return self.digits[@intCast(index)] - '0';
    }

    /// Any non-zero digit below 10^power.
    fn stickyBelow(self: *const Decimal, power: i32) bool {
        const start = @as(i64, self.exponent) - power + 1;
        if (start >= self.digits.len) return false;
        for (self.digits[@intCast(@max(start, 0))..]) |byte| if (byte != '0') return true;
        return false;
    }

    fn isZero(self: *const Decimal) bool {
        for (self.digits) |byte| if (byte != '0') return false;
        return true;
    }
};

const Rounding = enum { half_even, half_away };

/// Digits for powers high..low of `value` rounded at 10^low: returns the
/// (possibly carried) highest power and the digits.
fn roundTo(value: *const Decimal, high_in: i32, low: i32, mode: Rounding, buf: []u8) Error!struct { high: i32, digits: []u8 } {
    var high = high_in;
    const count: usize = @intCast(high - low + 1);
    if (count + 1 > buf.len) return error.TextCapacity;
    // One spare leading place for a carry.
    for (0..count) |index| buf[index + 1] = '0' + value.digitAt(high - @as(i32, @intCast(index)));
    const guard = value.digitAt(low - 1);
    const sticky = value.stickyBelow(low - 1);
    const odd = (buf[count] - '0') & 1 != 0;
    const up = switch (mode) {
        .half_away => guard >= 5,
        .half_even => guard > 5 or (guard == 5 and (sticky or odd)),
    };
    var first: usize = 1;
    if (up) {
        var index = count;
        while (index != 0 and buf[index] == '9') : (index -= 1) buf[index] = '0';
        if (index == 0) {
            buf[0] = '1';
            first = 0;
            high += 1;
        } else buf[index] += 1;
    }
    return .{ .high = high, .digits = buf[first .. count + 1] };
}

/// printf("%.*f") / numeric_out of round(value, decimals): exactly
/// `decimals` fraction digits. `signed_zero` keeps a minus sign on a value
/// that rounds to zero (C), numeric drops it.
fn fixedText(value: *const Decimal, decimals: i32, mode: Rounding, signed_zero: bool, out: *Out) Error!void {
    var scratch: [max_digits + 2]u8 = undefined;
    const high = @max(value.exponent, 0);
    const rounded = try roundTo(value, high, -decimals, mode, &scratch);
    var all_zero = true;
    for (rounded.digits) |byte| if (byte != '0') {
        all_zero = false;
    };
    if (value.negative and (signed_zero or !all_zero)) try out.put('-');
    // Integer digits: powers rounded.high..0, without leading zeros.
    const integer_count: usize = @intCast(rounded.high + 1);
    var start: usize = 0;
    while (start + 1 < integer_count and rounded.digits[start] == '0') start += 1;
    try out.add(rounded.digits[start..integer_count]);
    if (decimals > 0) {
        try out.put('.');
        try out.add(rounded.digits[integer_count..]);
    }
}

/// printf("%+.*e") (`renormalize`, half-even, '+' as a blank) or
/// numeric_out_sci (no renormalizing after rounding, half away, no '+').
fn scientificText(value: *const Decimal, decimals: i32, mode: Rounding, renormalize: bool, plus_blank: bool, out: *Out) Error!void {
    var scratch: [max_digits + 2]u8 = undefined;
    if (value.negative) try out.put('-') else if (plus_blank) try out.put(' ');
    var exponent: i32 = 0;
    var mantissa: []const u8 = undefined;
    var integer_digits: usize = 1;
    if (value.isZero()) {
        @memset(scratch[0..@intCast(decimals + 1)], '0');
        mantissa = scratch[0..@intCast(decimals + 1)];
    } else {
        // The leading non-zero digit's power.
        var lead: usize = 0;
        while (value.digits[lead] == '0') lead += 1;
        exponent = value.exponent - @as(i32, @intCast(lead));
        const rounded = try roundTo(value, exponent, exponent - decimals, mode, &scratch);
        if (rounded.high != exponent) {
            if (renormalize) {
                exponent += 1;
                mantissa = rounded.digits[0 .. rounded.digits.len - 1];
            } else {
                mantissa = rounded.digits;
                integer_digits = 2;
            }
        } else mantissa = rounded.digits;
    }
    try out.add(mantissa[0..integer_digits]);
    if (decimals > 0) {
        try out.put('.');
        try out.add(mantissa[integer_digits..]);
    }
    try out.put('e');
    try out.put(if (exponent < 0) '-' else '+');
    const magnitude: u32 = @abs(exponent);
    var digits: [12]u8 = undefined;
    const text = std.fmt.bufPrint(&digits, "{d:0>2}", .{magnitude}) catch unreachable;
    try out.add(text);
}

/// A decimal text "[-]ddd[.ddd]" as a Decimal over `storage`.
fn parseDecimal(text: []const u8, storage: []u8) Error!Decimal {
    var at: usize = 0;
    const negative = text.len != 0 and text[0] == '-';
    if (negative) at = 1;
    var len: usize = 0;
    var point: ?usize = null;
    for (text[at..]) |byte| {
        if (byte == '.') {
            point = len;
            continue;
        }
        if (!std.ascii.isDigit(byte)) return error.InvalidTextRepresentation;
        if (len == storage.len) return error.TextCapacity;
        storage[len] = byte;
        len += 1;
    }
    const integer_count = point orelse len;
    return .{ .digits = storage[0..len], .exponent = @as(i32, @intCast(integer_count)) - 1, .negative = negative };
}

/// The exact decimal expansion of a finite double.
fn exactDouble(value: f64, storage: []u8) Error!Decimal {
    const bits: u64 = @bitCast(value);
    const negative = bits >> 63 != 0;
    const biased: i32 = @intCast((bits >> 52) & 0x7ff);
    const significand = (bits & 0xfffffffffffff) | (if (biased == 0) @as(u64, 0) else @as(u64, 1) << 52);
    if (significand == 0) {
        storage[0] = '0';
        return .{ .digits = storage[0..1], .exponent = 0, .negative = negative };
    }
    var binary_exponent: i32 = (if (biased == 0) @as(i32, 1) else biased) - 1075;
    const trailing: i32 = @intCast(@ctz(significand));
    const reduced = significand >> @intCast(trailing);
    binary_exponent += trailing;
    const base = 1000000000;
    var limbs: [130]u32 = undefined;
    limbs[0] = @intCast(reduced % base);
    limbs[1] = @intCast(reduced / base);
    var used: usize = if (limbs[1] == 0) 1 else 2;
    var left = @abs(binary_exponent);
    const factor_base: u32 = if (binary_exponent < 0) 5 else 2;
    const chunk: u32 = if (binary_exponent < 0) 13 else 29;
    while (left != 0) {
        const steps = @min(chunk, left);
        var factor: u32 = 1;
        for (0..steps) |_| factor *= factor_base;
        var carry: u64 = 0;
        for (limbs[0..used]) |*limb| {
            const product = @as(u64, limb.*) * factor + carry;
            limb.* = @intCast(product % base);
            carry = product / base;
        }
        while (carry != 0) {
            limbs[used] = @intCast(carry % base);
            used += 1;
            carry /= base;
        }
        left -= steps;
    }
    var len: usize = 0;
    var position = used;
    var leading = true;
    while (position != 0) {
        position -= 1;
        var divisor: u32 = 100000000;
        const limb = limbs[position];
        while (divisor != 0) : (divisor /= 10) {
            const digit: u8 = @intCast((limb / divisor) % 10);
            if (leading and digit == 0) continue;
            leading = false;
            if (len == storage.len) return error.TextCapacity;
            storage[len] = '0' + digit;
            len += 1;
        }
    }
    // The integer is reduced * 2^e (e >= 0) or reduced * 5^-e / 10^-e.
    const decimal_places: i32 = @max(-binary_exponent, 0);
    return .{ .digits = storage[0..len], .exponent = @as(i32, @intCast(len)) - 1 - decimal_places, .negative = negative };
}

fn hashes(out: *Out, count: usize, point: ?usize) Error!void {
    const start = out.len;
    for (0..count) |_| try out.put('#');
    if (point) |at| if (at < count) {
        out.buf[start + at] = '.';
    };
}

/// The number string, its sign and the leading blanks for the digits of
/// a fixed-point value text (numeric_to_char / float8_to_char tail).
const Prepared = struct { number: []const u8, sign: u8, out_pre_spaces: i32 };

fn fromFixed(text: []const u8, num: *const Desc, storage: *Out) Error!Prepared {
    var number = text;
    var sign: u8 = '+';
    if (number.len != 0 and number[0] == '-') {
        sign = '-';
        number = number[1..];
    }
    const pre_len: i32 = @intCast(std.mem.indexOfScalar(u8, number, '.') orelse number.len);
    if (pre_len < num.pre) return .{ .number = number, .sign = sign, .out_pre_spaces = num.pre - pre_len };
    if (pre_len > num.pre) {
        const start = storage.len;
        try hashes(storage, @intCast(num.pre + num.post + 1), @intCast(num.pre));
        return .{ .number = storage.buf[start..storage.len], .sign = sign, .out_pre_spaces = 0 };
    }
    return .{ .number = number, .sign = sign, .out_pre_spaces = 0 };
}

fn finish(picture: *Picture, format: []const u8, prepared: Prepared, out: []u8) Error![]const u8 {
    var processor: Processor = .{ .num = &picture.desc, .number = prepared.number, .format = format, .out = .{ .buf = out }, .sign = prepared.sign, .out_pre_spaces = prepared.out_pre_spaces };
    return processor.run(picture);
}

/// int4_to_char / int8_to_char (`wide`: int8).
pub fn integer(value: i64, wide: bool, format: []const u8, out: []u8, failure: *Failure) Error![]const u8 {
    if (format.len == 0) return out[0..0];
    var picture: Picture = .{};
    try parse(format, &picture, failure);
    const num = &picture.desc;
    var storage_bytes: [max_digits]u8 = undefined;
    var storage: Out = .{ .buf = &storage_bytes };
    if (num.is(F.roman)) {
        var roman: [max_roman]u8 = undefined;
        const fits = value >= std.math.minInt(i32) and value <= std.math.maxInt(i32);
        const text = romanOf(if (fits) value else std.math.maxInt(i32), &roman);
        try storage.add(text);
        return finish(&picture, format, .{ .number = storage.buf[0..storage.len], .sign = 0, .out_pre_spaces = 0 }, out);
    }
    var digits_bytes: [32]u8 = undefined;
    const digits = std.fmt.bufPrint(&digits_bytes, "{d}", .{value}) catch unreachable;
    var decimal_bytes: [32]u8 = undefined;
    if (num.is(F.eeee)) {
        const decimal = try parseDecimal(digits, &decimal_bytes);
        // int4 goes through %+.*e on a double, int8 through numeric_out_sci
        // (a blank aligns positives either way).
        try scientificText(&decimal, num.post, if (wide) .half_away else .half_even, !wide, true, &storage);
        return finish(&picture, format, .{ .number = storage.buf[0..storage.len], .sign = 0, .out_pre_spaces = 0 }, out);
    }
    var scaled = value;
    if (num.is(F.multi)) {
        var factor: i64 = 1;
        for (0..@intCast(num.multi)) |_| factor = std.math.mul(i64, factor, 10) catch return error.IntegerOverflow;
        if (!wide and factor > std.math.maxInt(i32)) return error.IntegerOverflow;
        scaled = std.math.mul(i64, value, factor) catch return error.IntegerOverflow;
        if (!wide and (scaled > std.math.maxInt(i32) or scaled < std.math.minInt(i32))) return error.IntegerOverflow;
        num.pre += num.multi;
    }
    const text = std.fmt.bufPrint(&digits_bytes, "{d}", .{scaled}) catch unreachable;
    var sign: u8 = '+';
    var magnitude = text;
    if (magnitude[0] == '-') {
        sign = '-';
        magnitude = magnitude[1..];
    }
    const pre_len: i32 = @intCast(magnitude.len);
    try storage.add(magnitude);
    if (num.post != 0) {
        try storage.put('.');
        for (0..@intCast(num.post)) |_| try storage.put('0');
    }
    var number: []const u8 = storage.buf[0..storage.len];
    var out_pre_spaces: i32 = 0;
    if (pre_len < num.pre) {
        out_pre_spaces = num.pre - pre_len;
    } else if (pre_len > num.pre) {
        const start = storage.len;
        try hashes(&storage, @intCast(num.pre + num.post + 1), @intCast(num.pre));
        number = storage.buf[start..storage.len];
    }
    return finish(&picture, format, .{ .number = number, .sign = sign, .out_pre_spaces = out_pre_spaces }, out);
}

/// numeric_to_char over the value's numeric_out text (NaN, Infinity and
/// -Infinity included).
pub fn numeric(text: []const u8, format: []const u8, out: []u8, failure: *Failure) Error![]const u8 {
    if (format.len == 0) return out[0..0];
    var picture: Picture = .{};
    try parse(format, &picture, failure);
    const num = &picture.desc;
    var storage_bytes: [max_digits + 16]u8 = undefined;
    var storage: Out = .{ .buf = &storage_bytes };
    const special = std.mem.eql(u8, text, "NaN") or std.mem.eql(u8, text, "Infinity") or std.mem.eql(u8, text, "-Infinity");
    var decimal_bytes: [max_digits]u8 = undefined;
    if (num.is(F.roman)) {
        var roman: [max_roman]u8 = undefined;
        var value: i64 = std.math.maxInt(i32);
        if (!special) {
            const decimal = try parseDecimal(text, &decimal_bytes);
            var fixed_bytes: [max_digits + 2]u8 = undefined;
            var fixed: Out = .{ .buf = &fixed_bytes };
            fixedText(&decimal, 0, .half_away, false, &fixed) catch {};
            value = std.fmt.parseInt(i64, fixed.buf[0..fixed.len], 10) catch std.math.maxInt(i32);
            if (value > std.math.maxInt(i32) or value < std.math.minInt(i32)) value = std.math.maxInt(i32);
        }
        try storage.add(romanOf(value, &roman));
        return finish(&picture, format, .{ .number = storage.buf[0..storage.len], .sign = 0, .out_pre_spaces = 0 }, out);
    }
    if (num.is(F.eeee)) {
        if (special) {
            try hashes(&storage, @intCast(num.pre + num.post + 6), null);
            storage.buf[0] = ' ';
            if (num.pre + 1 < storage.len) storage.buf[@intCast(num.pre + 1)] = '.';
        } else {
            const decimal = try parseDecimal(text, &decimal_bytes);
            if (!decimal.negative) try storage.put(' ');
            try scientificText(&decimal, num.post, .half_away, false, false, &storage);
        }
        return finish(&picture, format, .{ .number = storage.buf[0..storage.len], .sign = 0, .out_pre_spaces = 0 }, out);
    }
    if (special) {
        // round() keeps a special; numeric_out names it.
        if (num.is(F.multi)) num.pre += num.multi;
        const prepared = try fromFixed(text, num, &storage);
        return finish(&picture, format, prepared, out);
    }
    var decimal = try parseDecimal(text, &decimal_bytes);
    if (num.is(F.multi)) {
        decimal.exponent += num.multi;
        num.pre += num.multi;
    }
    var fixed_bytes: [max_digits + 2]u8 = undefined;
    var fixed: Out = .{ .buf = &fixed_bytes };
    try fixedText(&decimal, num.post, .half_away, false, &fixed);
    const prepared = try fromFixed(fixed.buf[0..fixed.len], num, &storage);
    return finish(&picture, format, prepared, out);
}

/// float4_to_char / float8_to_char (`single`: float4, FLT_DIG digits).
pub fn float(value: f64, single: bool, format: []const u8, out: []u8, failure: *Failure) Error![]const u8 {
    if (format.len == 0) return out[0..0];
    var picture: Picture = .{};
    try parse(format, &picture, failure);
    const num = &picture.desc;
    var storage_bytes: [max_digits + 16]u8 = undefined;
    var storage: Out = .{ .buf = &storage_bytes };
    var decimal_bytes: [max_digits]u8 = undefined;
    const finite = !std.math.isNan(value) and !std.math.isInf(value);
    if (num.is(F.roman)) {
        var roman: [max_roman]u8 = undefined;
        const rounded = @round(value);
        // rint: ties to even.
        const even = if (@abs(value - @trunc(value)) == 0.5) 2 * @round(value / 2) else rounded;
        const fits = finite and even >= -2147483648.0 and even < 2147483648.0;
        try storage.add(romanOf(if (fits) @as(i64, @intFromFloat(even)) else std.math.maxInt(i32), &roman));
        return finish(&picture, format, .{ .number = storage.buf[0..storage.len], .sign = 0, .out_pre_spaces = 0 }, out);
    }
    if (num.is(F.eeee)) {
        if (!finite) {
            try hashes(&storage, @intCast(num.pre + num.post + 6), null);
            storage.buf[0] = ' ';
            if (num.pre + 1 < storage.len) storage.buf[@intCast(num.pre + 1)] = '.';
        } else {
            const decimal = try exactDouble(value, &decimal_bytes);
            try scientificText(&decimal, num.post, .half_even, true, true, &storage);
        }
        return finish(&picture, format, .{ .number = storage.buf[0..storage.len], .sign = 0, .out_pre_spaces = 0 }, out);
    }
    var scaled = value;
    if (num.is(F.multi)) {
        const multi = std.math.pow(f64, 10, @floatFromInt(num.multi));
        scaled = if (single) @as(f64, @as(f32, @floatCast(value)) * @as(f32, @floatCast(multi))) else value * multi;
        num.pre += num.multi;
    }
    var fixed_bytes: [max_digits + 2]u8 = undefined;
    var fixed: Out = .{ .buf = &fixed_bytes };
    if (!finite) {
        // glibc's %f of a NaN or an infinity.
        if (std.math.isNan(scaled)) try fixed.add(if (std.math.signbit(scaled)) "-nan" else "nan") else try fixed.add(if (scaled < 0) "-inf" else "inf");
    } else {
        const decimal = try exactDouble(scaled, &decimal_bytes);
        var magnitude = decimal;
        magnitude.negative = false;
        try fixedText(&magnitude, 0, .half_even, true, &fixed);
        const pre_len: i32 = @intCast(fixed.len);
        const digits: i32 = if (single) 6 else 15;
        if (pre_len >= digits) {
            num.post = 0;
        } else if (pre_len + num.post > digits) num.post = digits - pre_len;
        fixed.len = 0;
        try fixedText(&decimal, num.post, .half_even, true, &fixed);
    }
    const prepared = try fromFixed(fixed.buf[0..fixed.len], num, &storage);
    return finish(&picture, format, prepared, out);
}

test "numeric to_char pictures" {
    var out: [256]u8 = undefined;
    var failure: Failure = .{};
    try std.testing.expectEqualStrings("0042", try integer(42, false, "FM0000", &out, &failure));
    try std.testing.expectEqualStrings("  -42", try integer(-42, false, "9999", &out, &failure));
    try std.testing.expectEqualStrings("1,234", try integer(1234, false, "FM9,999", &out, &failure));
    try std.testing.expectEqualStrings(" 12.50", try numeric("12.5", "99.99", &out, &failure));
    try std.testing.expectEqualStrings("12.5", try numeric("12.5", "FM99.99", &out, &failure));
    try std.testing.expectEqualStrings("XIV", try integer(14, false, "FMRN", &out, &failure));
    try std.testing.expectEqualStrings(" 1.23e+03", try integer(1234, false, "9.99EEEE", &out, &failure));
    try std.testing.expectEqualStrings(" ###", try integer(1234, false, "999", &out, &failure));
}
