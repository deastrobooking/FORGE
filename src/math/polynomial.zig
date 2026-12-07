//! Polynomials: the arithmetic under the kit's algebraic shapes. Whole powers by squaring,
//! Horner's nested evaluation, the Chebyshev basis, the harmonic polynomials that give a surface
//! n-fold ridges, and `Polynomial`: any polynomial in x, y and z as a list of terms, with its
//! exact derivatives. The term list works in f64, because a sixteenth power uses up an f32's
//! digits quickly, and hands f32 back at its edge (`Polynomial.field`). Keep points near -1..1
//! (divide by the shape's size first) and high powers stay well behaved.
const std = @import("std");
const vec = @import("vector.zig");
const V3 = vec.V3;

pub const V3d = @Vector(3, f64);

/// `x` to a whole power, by repeated squaring. `x` is an f32 or an f64.
pub fn powi(x: anytype, exponent: u32) @TypeOf(x) {
    var result: @TypeOf(x) = 1;
    var base = x;
    var power = exponent;
    while (power != 0) {
        if (power & 1 != 0) result *= base;
        power >>= 1;
        if (power != 0) base *= base;
    }
    return result;
}

/// A polynomial in one variable, `coefficients` lowest power first: `.{ 1, 0, -3 }` is 1 - 3x^2.
/// Nested multiplication, so no power is worked out on its own. No coefficients is zero.
pub fn horner(comptime T: type, coefficients: []const T, x: T) T {
    var result: T = 0;
    var i = coefficients.len;
    while (i > 0) {
        i -= 1;
        result = result * x + coefficients[i];
    }
    return result;
}

/// The Chebyshev polynomial T_n at `x`: on -1..1 it is `cos(n * acos(x))`, so it stays within
/// -1..1 there however high the degree. A basis for fitting a profile without the wild swings of
/// raw powers.
pub fn chebyshev(x: anytype, n: u32) @TypeOf(x) {
    if (n == 0) return 1;
    var previous: @TypeOf(x) = 1;
    var current = x;
    for (1..n) |_| {
        const next = 2 * x * current - previous;
        previous = current;
        current = next;
    }
    return current;
}

/// The real part of (x + iy)^n, which is r^n * cos(n * angle): a height with `n` ridges and `n`
/// valleys round the middle. Two is a saddle and three the monkey saddle, x^3 - 3xy^2.
pub fn harmonic(x: f32, y: f32, n: u32) f32 {
    var re: f32 = 1;
    var im: f32 = 0;
    for (0..n) |_| {
        const next_re = re * x - im * y;
        im = re * y + im * x;
        re = next_re;
    }
    return re;
}

/// One term of a polynomial: `coefficient * x^powers[0] * y^powers[1] * z^powers[2]`.
pub const Term = struct {
    coefficient: f64,
    powers: [3]u8 = .{ 0, 0, 0 },
};

/// Any polynomial in x, y and z. The terms are the caller's, so an editor can build and change
/// them while it runs.
pub const Polynomial = struct {
    terms: []const Term,

    /// The highest total power of any term.
    pub fn degree(self: Polynomial) u32 {
        var highest: u32 = 0;
        for (self.terms) |term| highest = @max(highest, @as(u32, term.powers[0]) + term.powers[1] + term.powers[2]);
        return highest;
    }

    pub fn evaluate(self: Polynomial, p: V3d) f64 {
        return self.partial(p, .{ 0, 0, 0 });
    }

    /// The polynomial differentiated `orders[0]` times in x, `orders[1]` in y and `orders[2]` in
    /// z, at `p`. Exact: each term is differentiated as written.
    pub fn partial(self: Polynomial, p: V3d, orders: [3]u8) f64 {
        const point: [3]f64 = p;
        var total: f64 = 0;
        terms: for (self.terms) |term| {
            var product = term.coefficient;
            for (point, term.powers, orders) |x, power, order| {
                if (power < order) continue :terms;
                var k: u8 = 0;
                while (k < order) : (k += 1) product *= @as(f64, @floatFromInt(power - k));
                product *= powi(x, power - order);
            }
            total += product;
        }
        return total;
    }

    /// The slope along one axis: 0 is x, 1 is y, 2 is z.
    pub fn derivative(self: Polynomial, p: V3d, axis: usize) f64 {
        var orders = [3]u8{ 0, 0, 0 };
        orders[axis] = 1;
        return self.partial(p, orders);
    }

    /// The direction the value climbs fastest, which stands square to the surface where the
    /// polynomial is zero.
    pub fn gradient(self: Polynomial, p: V3d) V3d {
        return .{ self.derivative(p, 0), self.derivative(p, 1), self.derivative(p, 2) };
    }

    /// The second derivatives, row by row: how the gradient turns, for curvature.
    pub fn hessian(self: Polynomial, p: V3d) [3]V3d {
        var rows: [3]V3d = undefined;
        for (&rows, 0..) |*row, a| {
            var entries: [3]f64 = undefined;
            for (&entries, 0..) |*entry, b| {
                var orders = [3]u8{ 0, 0, 0 };
                orders[a] += 1;
                orders[b] += 1;
                entry.* = self.partial(p, orders);
            }
            row.* = entries;
        }
        return rows;
    }

    /// The polynomial as an implicit field in the kit's own vectors: `value` is negative inside
    /// and zero on the surface, `gradient` points out of it.
    pub fn field(self: Polynomial) Field {
        return .{ .polynomial = self };
    }

    pub const Field = struct {
        polynomial: Polynomial,

        pub fn value(self: Field, p: V3) f32 {
            return @floatCast(self.polynomial.evaluate(@as(V3d, @floatCast(p))));
        }

        pub fn gradient(self: Field, p: V3) V3 {
            return @floatCast(self.polynomial.gradient(@as(V3d, @floatCast(p))));
        }
    };
};

const near = std.testing.expectApproxEqAbs;

test "polynomial: whole powers, Horner and the Chebyshev basis agree with the long way" {
    try near(@as(f32, 1), powi(@as(f32, 7.5), 0), 0.0001);
    try near(@as(f32, -8), powi(@as(f32, -2), 3), 0.0001);
    try near(@as(f64, 65536), powi(@as(f64, 2), 16), 1e-9);
    try near(@as(f64, 0.0000152587890625), powi(@as(f64, 0.5), 16), 1e-15);
    // 2 - x + 3x^2 + 0.5x^4 at 1.5.
    const x: f64 = 1.5;
    try near(2 - x + 3 * x * x + 0.5 * x * x * x * x, horner(f64, &.{ 2, -1, 3, 0, 0.5 }, x), 1e-12);
    try near(@as(f32, 0), horner(f32, &.{}, 4), 0.0001);
    for ([_]f32{ -1, -0.3, 0.4, 1 }) |c| {
        for (0..9) |n| {
            const want = @cos(vec.float(n) * std.math.acos(c));
            try near(want, chebyshev(c, @intCast(n)), 0.0005);
        }
    }
}

test "polynomial: a harmonic height is the saddle, the monkey saddle and their taller kin" {
    const x: f32 = 0.7;
    const y: f32 = -0.4;
    try near(@as(f32, 1), harmonic(x, y, 0), 0.0001);
    try near(x * x - y * y, harmonic(x, y, 2), 0.0001);
    try near(x * x * x - 3 * x * y * y, harmonic(x, y, 3), 0.0001);
    try near(powi(x, 5) - 10 * powi(x, 3) * y * y + 5 * x * powi(y, 4), harmonic(x, y, 5), 0.0001);
    try near(powi(x, 6) - 15 * powi(x, 4) * y * y + 15 * x * x * powi(y, 4) - powi(y, 6), harmonic(x, y, 6), 0.0001);
}

test "polynomial: a quartic surface has its value, its gradient and its curvature" {
    // x^4 + y^4 + z^4 - 1: a soft box.
    const box: Polynomial = .{ .terms = &.{
        .{ .coefficient = 1, .powers = .{ 4, 0, 0 } },
        .{ .coefficient = 1, .powers = .{ 0, 4, 0 } },
        .{ .coefficient = 1, .powers = .{ 0, 0, 4 } },
        .{ .coefficient = -1 },
    } };
    try std.testing.expectEqual(@as(u32, 4), box.degree());
    try near(@as(f64, 0), box.evaluate(.{ 1, 0, 0 }), 1e-10);
    try near(@as(f64, -1), box.evaluate(.{ 0, 0, 0 }), 1e-10);
    const g = box.gradient(.{ 1, 0, 0 });
    try near(@as(f64, 4), g[0], 1e-10);
    try near(@as(f64, 0), g[1], 1e-10);
    try near(@as(f64, 12), box.hessian(.{ 1, 0.5, 0 })[0][0], 1e-10);
    try near(@as(f64, 3), box.hessian(.{ 1, 0.5, 0 })[1][1], 1e-10);
    // 2x^4 + 3y^2z - 5, whose terms mix the axes.
    const mixed: Polynomial = .{ .terms = &.{
        .{ .coefficient = 2, .powers = .{ 4, 0, 0 } },
        .{ .coefficient = 3, .powers = .{ 0, 2, 1 } },
        .{ .coefficient = -5 },
    } };
    const p: V3d = .{ 0.5, -2, 3 };
    try near(@as(f64, 2 * 0.0625 + 3 * 4 * 3 - 5), mixed.evaluate(p), 1e-10);
    try near(@as(f64, 8 * 0.125), mixed.derivative(p, 0), 1e-10);
    try near(@as(f64, 6 * -2 * 3), mixed.derivative(p, 1), 1e-10);
    try near(@as(f64, 3 * 4), mixed.derivative(p, 2), 1e-10);
    try near(@as(f64, 6 * -2), mixed.hessian(p)[1][2], 1e-10);
    try near(mixed.hessian(p)[2][1], mixed.hessian(p)[1][2], 1e-10);
    // The same polynomial in the kit's own vectors.
    try near(@as(f32, 0), box.field().value(.{ 0, -1, 0 }), 0.0001);
    try near(@as(f32, -4), box.field().gradient(.{ 0, -1, 0 })[1], 0.0001);
}
