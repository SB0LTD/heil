//! erf(float8) and erfc(float8) (PostgreSQL 16+, float.c derf/derfc),
//! which call the C library. This is fdlibm's s_erf.c, the algorithm
//! glibc's dbl-64 erf/erfc use, so results match bit for bit when the
//! exponential is correctly rounded (numeric_math.Doubles.exp is).
const numeric_math = @import("numeric_math.sig");

const tiny: f64 = 1e-300;
const erx: f64 = 8.45062911510467529297e-01;
const efx: f64 = 1.28379167095512586316e-01;
const efx8: f64 = 1.02703333676410069053e+00;
const pp0: f64 = 1.28379167095512558561e-01;
const pp1: f64 = -3.25042107247001499370e-01;
const pp2: f64 = -2.84817495755985104766e-02;
const pp3: f64 = -5.77027029648944159157e-03;
const pp4: f64 = -2.37630166566501626084e-05;
const qq1: f64 = 3.97917223959155352819e-01;
const qq2: f64 = 6.50222499887672944485e-02;
const qq3: f64 = 5.08130628187576562776e-03;
const qq4: f64 = 1.32494738004321644526e-04;
const qq5: f64 = -3.96022827877536812320e-06;
const pa0: f64 = -2.36211856075265944077e-03;
const pa1: f64 = 4.14856118683748331666e-01;
const pa2: f64 = -3.72207876035701323847e-01;
const pa3: f64 = 3.18346619901161753674e-01;
const pa4: f64 = -1.10894694282396677476e-01;
const pa5: f64 = 3.54783043256182359371e-02;
const pa6: f64 = -2.16637559486879084300e-03;
const qa1: f64 = 1.06420880400844228286e-01;
const qa2: f64 = 5.40397917702171048937e-01;
const qa3: f64 = 7.18286544141962662868e-02;
const qa4: f64 = 1.26171219808761642112e-01;
const qa5: f64 = 1.36370839120290507362e-02;
const qa6: f64 = 1.19844998467991074170e-02;
const ra0: f64 = -9.86494403484714822705e-03;
const ra1: f64 = -6.93858572707181764372e-01;
const ra2: f64 = -1.05586262253232909814e+01;
const ra3: f64 = -6.23753324503260060396e+01;
const ra4: f64 = -1.62396669462573470355e+02;
const ra5: f64 = -1.84605092906711035994e+02;
const ra6: f64 = -8.12874355063065934246e+01;
const ra7: f64 = -9.81432934416914548592e+00;
const sa1: f64 = 1.96512716674392571292e+01;
const sa2: f64 = 1.37657754143519042600e+02;
const sa3: f64 = 4.34565877475229228821e+02;
const sa4: f64 = 6.45387271733267880336e+02;
const sa5: f64 = 4.29008140027567833386e+02;
const sa6: f64 = 1.08635005541779435134e+02;
const sa7: f64 = 6.57024977031928170135e+00;
const sa8: f64 = -6.04244152148580987438e-02;
const rb0: f64 = -9.86494292470009928597e-03;
const rb1: f64 = -7.99283237680523006574e-01;
const rb2: f64 = -1.77579549177547519889e+01;
const rb3: f64 = -1.60636384855821916062e+02;
const rb4: f64 = -6.37566443368389627722e+02;
const rb5: f64 = -1.02509513161107724954e+03;
const rb6: f64 = -4.83519191608651397019e+02;
const sb1: f64 = 3.03380607434824582924e+01;
const sb2: f64 = 3.25792512996573918826e+02;
const sb3: f64 = 1.53672958608443695994e+03;
const sb4: f64 = 3.19985821950859553908e+03;
const sb5: f64 = 2.55305040643316442583e+03;
const sb6: f64 = 4.74528541206955367215e+02;
const sb7: f64 = -2.24409524465858183362e+01;

fn highWord(x: f64) i32 {
    return @bitCast(@as(u32, @truncate(@as(u64, @bitCast(x)) >> 32)));
}

fn clearLow(x: f64) f64 {
    return @bitCast(@as(u64, @bitCast(x)) & 0xffffffff00000000);
}

/// e^x for the tail formulas: an argument below the double range
/// underflows to zero (the C library's exp does the same).
fn exp(x: f64) f64 {
    if (x < -746) return 0;
    return numeric_math.Doubles.exp(x) catch 0;
}

fn small(z: f64) f64 {
    const r = pp0 + z * (pp1 + z * (pp2 + z * (pp3 + z * pp4)));
    const s = 1.0 + z * (qq1 + z * (qq2 + z * (qq3 + z * (qq4 + z * qq5))));
    return r / s;
}

fn middleP(s: f64) f64 {
    return pa0 + s * (pa1 + s * (pa2 + s * (pa3 + s * (pa4 + s * (pa5 + s * pa6)))));
}

fn middleQ(s: f64) f64 {
    return 1.0 + s * (qa1 + s * (qa2 + s * (qa3 + s * (qa4 + s * (qa5 + s * qa6)))));
}

/// exp(-x^2 - 0.5625 + R/S) for |x| >= 1.25, split as fdlibm does.
fn tail(x: f64, near: bool) f64 {
    const s = 1.0 / (x * x);
    var big_r: f64 = undefined;
    var big_s: f64 = undefined;
    if (near) {
        big_r = ra0 + s * (ra1 + s * (ra2 + s * (ra3 + s * (ra4 + s * (ra5 + s * (ra6 + s * ra7))))));
        big_s = 1.0 + s * (sa1 + s * (sa2 + s * (sa3 + s * (sa4 + s * (sa5 + s * (sa6 + s * (sa7 + s * sa8)))))));
    } else {
        big_r = rb0 + s * (rb1 + s * (rb2 + s * (rb3 + s * (rb4 + s * (rb5 + s * rb6)))));
        big_s = 1.0 + s * (sb1 + s * (sb2 + s * (sb3 + s * (sb4 + s * (sb5 + s * (sb6 + s * sb7))))));
    }
    const z = clearLow(x);
    return exp(-z * z - 0.5625) * exp((z - x) * (z + x) + big_r / big_s);
}

pub fn erf(x: f64) f64 {
    const hx = highWord(x);
    const ix = hx & 0x7fffffff;
    if (ix >= 0x7ff00000) {
        // erf(NaN) = NaN, erf(+-inf) = +-1.
        const i: f64 = if (hx < 0) 2 else 0;
        return (1.0 - i) + 1.0 / x;
    }
    if (ix < 0x3feb0000) {
        if (ix < 0x3e300000) {
            if (ix < 0x00800000) return 0.125 * (8.0 * x + efx8 * x);
            return x + efx * x;
        }
        return x + x * small(x * x);
    }
    if (ix < 0x3ff40000) {
        const s = @abs(x) - 1.0;
        const ratio = middleP(s) / middleQ(s);
        return if (hx >= 0) erx + ratio else -erx - ratio;
    }
    if (ix >= 0x40180000) return if (hx >= 0) 1.0 - tiny else tiny - 1.0;
    const a = @abs(x);
    const r = tail(a, ix < 0x4006DB6E);
    return if (hx >= 0) 1.0 - r / a else r / a - 1.0;
}

pub fn erfc(x: f64) f64 {
    const hx = highWord(x);
    const ix = hx & 0x7fffffff;
    if (ix >= 0x7ff00000) {
        // erfc(NaN) = NaN, erfc(+inf) = 0, erfc(-inf) = 2.
        const i: f64 = if (hx < 0) 2 else 0;
        return i + 1.0 / x;
    }
    if (ix < 0x3feb0000) {
        if (ix < 0x3c700000) return 1.0 - x;
        const y = small(x * x);
        if (hx < 0x3fd00000) return 1.0 - (x + x * y);
        var r = x * y;
        r += x - 0.5;
        return 0.5 - r;
    }
    if (ix < 0x3ff40000) {
        const s = @abs(x) - 1.0;
        const ratio = middleP(s) / middleQ(s);
        if (hx >= 0) return (1.0 - erx) - ratio;
        return 1.0 + (erx + ratio);
    }
    if (ix < 0x403c0000) {
        const a = @abs(x);
        const near = ix < 0x4006DB6D;
        if (!near and hx < 0 and ix >= 0x40180000) return 2.0 - tiny;
        const r = tail(a, near);
        return if (hx > 0) r / a else 2.0 - r / a;
    }
    return if (hx > 0) tiny * tiny else 2.0 - tiny;
}
