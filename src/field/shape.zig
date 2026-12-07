//! Algebraic solids: shapes that are one polynomial in x, y and z, negative inside. Each stands at
//! the origin of its own space with y up, as the kit's other shapes do; `moved` sets one down
//! elsewhere. They give exact gradients, so their normals are exact too. For a shape that is not
//! here, write its terms as a `forge.Polynomial` and take its `field()`.
const std = @import("std");
const forge = @import("forge");
const solve = @import("solve.zig");
const vec = forge.vec;
const V3 = forge.V3;
const powi = forge.poly.powi;

/// The superellipsoid as a field: `(x/a)^n + (y/b)^n + (z/c)^n - 1`. The same family as
/// `forge.superquadric` (whose exponent is `2 / n`), here as a solid to cut and blend. Two is an
/// ellipsoid, four a soft box, six and eight armour plate, sixteen nearly a box with eased
/// corners. The corners tighten but are never a true bevel of fixed radius.
pub const Superellipsoid = struct {
    radii: V3 = .{ 1, 1, 1 },
    /// Even, and at least two.
    exponent: u32 = 2,

    pub fn value(self: Superellipsoid, p: V3) f32 {
        std.debug.assert(self.exponent >= 2 and self.exponent % 2 == 0);
        const q = p / self.radii;
        return powi(q[0], self.exponent) + powi(q[1], self.exponent) + powi(q[2], self.exponent) - 1;
    }

    pub fn gradient(self: Superellipsoid, p: V3) V3 {
        const q = p / self.radii;
        const n = self.exponent - 1;
        const slope: V3 = .{ powi(q[0], n), powi(q[1], n), powi(q[2], n) };
        return vec.scale(slope / self.radii, @floatFromInt(self.exponent));
    }
};

/// A ring lying flat (its axis is y): `major` from the middle of the hole to the middle of the
/// tube, `minor` the tube's own radius. Rings, portals, tubing, the collar of a joint. A true ring
/// has `major` greater than `minor`.
pub const Torus = struct {
    major: f32 = 1,
    minor: f32 = 0.25,

    pub fn value(self: Torus, p: V3) f32 {
        const flat = p[0] * p[0] + p[2] * p[2];
        const s = flat + p[1] * p[1] + self.major * self.major - self.minor * self.minor;
        return s * s - 4 * self.major * self.major * flat;
    }

    pub fn gradient(self: Torus, p: V3) V3 {
        const flat = p[0] * p[0] + p[2] * p[2];
        const s = flat + p[1] * p[1] + self.major * self.major - self.minor * self.minor;
        const side = 4 * (s - 2 * self.major * self.major);
        return .{ p[0] * side, 4 * p[1] * s, p[2] * side };
    }
};

/// Goursat's quartic: `x^4 + y^4 + z^4 + a*r^4 + b*r^2 + c`, with r the distance from the middle.
/// Three numbers run it from a rounded cube through lobed and pinched sculptures to a cube with
/// its faces dished in. Left alone it is the fourth-power box. Some settings break it into pieces
/// or leave no surface at all, so turn them in a preview.
pub const Goursat = struct {
    a: f32 = 0,
    b: f32 = 0,
    c: f32 = -1,

    pub fn value(self: Goursat, p: V3) f32 {
        const r2 = vec.dot(p, p);
        return powi(p[0], 4) + powi(p[1], 4) + powi(p[2], 4) + self.a * r2 * r2 + self.b * r2 + self.c;
    }

    pub fn gradient(self: Goursat, p: V3) V3 {
        const r2 = vec.dot(p, p);
        return vec.scale(p * p * p, 4) + vec.scale(p, 4 * self.a * r2 + 2 * self.b);
    }
};

/// A heart standing upright, its two lobes side by side along x and its point at the bottom. A
/// sextic: mixed terms give it a cleft, a point and a hollow, which no sum of plain powers does.
/// About 2.6 wide, 2.2 tall and 1.3 deep.
pub const Heart = struct {
    pub fn value(_: Heart, p: V3) f32 {
        const x2 = p[0] * p[0];
        const z2 = p[2] * p[2];
        const y3 = p[1] * p[1] * p[1];
        const q = x2 + 2.25 * z2 + p[1] * p[1] - 1;
        return q * q * q - x2 * y3 - 0.1125 * z2 * y3;
    }

    pub fn gradient(_: Heart, p: V3) V3 {
        const x2 = p[0] * p[0];
        const y2 = p[1] * p[1];
        const z2 = p[2] * p[2];
        const y3 = y2 * p[1];
        const q = x2 + 2.25 * z2 + y2 - 1;
        return .{
            6 * p[0] * q * q - 2 * p[0] * y3,
            6 * p[1] * q * q - 3 * x2 * y2 - 0.3375 * z2 * y2,
            13.5 * p[2] * q * q - 0.225 * p[2] * y3,
        };
    }
};

/// Barth's sextic: a surface with the symmetry of an icosahedron, built on the golden ratio. It
/// is a sculpture, not a solid: it runs off to infinity and pinches to points, so clip it
/// (`csg.intersect` with a ball of radius about two) before baking it. It has no gradient of its
/// own; the kit measures one.
pub const Barth = struct {
    pub fn value(_: Barth, p: V3) f32 {
        const phi: f32 = 1.61803398875;
        const p2 = phi * phi;
        const x2 = p[0] * p[0];
        const y2 = p[1] * p[1];
        const z2 = p[2] * p[2];
        const r = x2 + y2 + z2 - 1;
        return 4 * (p2 * x2 - y2) * (p2 * y2 - z2) * (p2 * z2 - x2) - (1 + 2 * phi) * r * r;
    }
};

/// A field set down somewhere else: `field`, with its origin at `offset`.
pub fn Moved(comptime Field: type) type {
    return struct {
        field: Field,
        offset: V3,

        pub fn value(self: @This(), p: V3) f32 {
            return self.field.value(p - self.offset);
        }

        pub fn gradient(self: @This(), p: V3) V3 {
            return solve.gradient(self.field, p - self.offset);
        }
    };
}

pub fn moved(field: anytype, offset: V3) Moved(@TypeOf(field)) {
    return .{ .field = field, .offset = offset };
}

const near = std.testing.expectApproxEqAbs;
const expect = std.testing.expect;

/// How far a shape's own gradient is from the measured one at `p`.
fn gradientError(field: anytype, p: V3) f32 {
    return vec.length(field.gradient(p) - solve.measured(field, p, 0.002));
}

test "shape: a superellipsoid touches its radii, squares off as its exponent rises" {
    const ball: Superellipsoid = .{ .radii = .{ 2, 1, 3 } };
    try near(@as(f32, 0), ball.value(.{ 2, 0, 0 }), 0.0001);
    try near(@as(f32, 0), ball.value(.{ 0, -1, 0 }), 0.0001);
    try near(@as(f32, 0), ball.value(.{ 0, 0, 3 }), 0.0001);
    try near(@as(f32, -1), ball.value(.{ 0, 0, 0 }), 0.0001);
    // Toward a corner of the unit box: outside the ball, inside the eighth-power box.
    const corner: V3 = .{ 0.8, 0.8, 0.8 };
    try expect((Superellipsoid{}).value(corner) > 0);
    try expect((Superellipsoid{ .exponent = 4 }).value(corner) > 0);
    try expect((Superellipsoid{ .exponent = 8 }).value(corner) < 0);
    // Its gradient is exact, and on an axis points along it.
    const plate: Superellipsoid = .{ .radii = .{ 1.8, 0.8, 2.4 }, .exponent = 8 };
    try near(@as(f32, 1), solve.normal(plate, .{ 0, 0.8, 0 })[1], 0.0001);
    try expect(gradientError(plate, .{ 1.5, 0.5, -1.9 }) < 0.02);
    try expect(gradientError(ball, .{ 1, 0.5, -2 }) < 0.02);
}

test "shape: a torus has a tube, a hole and a flat axis" {
    const ring: Torus = .{ .major = 2, .minor = 0.6 };
    // The tube's outer and inner edges, its top, its middle, and the hole.
    try near(@as(f32, 0), ring.value(.{ 2.6, 0, 0 }), 0.001);
    try near(@as(f32, 0), ring.value(.{ 0, 0, -1.4 }), 0.001);
    try near(@as(f32, 0), ring.value(.{ 2, 0.6, 0 }), 0.001);
    try expect(ring.value(.{ 2, 0, 0 }) < 0);
    try expect(ring.value(.{ 0, 0, 0 }) > 0);
    try near(@as(f32, 1), solve.normal(ring, .{ 2.6, 0, 0 })[0], 0.0001);
    try near(@as(f32, -1), solve.normal(ring, .{ 1.4, 0, 0 })[0], 0.0001);
    try near(@as(f32, 1), solve.normal(ring, .{ 0, 0.6, 2 })[1], 0.0001);
    try expect(gradientError(ring, .{ 1.7, 0.3, 0.9 }) < 0.05);
}

test "shape: Goursat's quartic and the heart keep their symmetries and exact gradients" {
    // With a and b at zero the quartic is the fourth-power box.
    try near((Superellipsoid{ .exponent = 4 }).value(.{ 0.3, -0.6, 0.9 }), (Goursat{}).value(.{ 0.3, -0.6, 0.9 }), 0.0001);
    const tangle: Goursat = .{ .a = -0.2, .b = -1, .c = 0.5 };
    try near(tangle.value(.{ 0.4, 0.7, -0.2 }), tangle.value(.{ -0.2, 0.4, 0.7 }), 0.0001);
    try expect(gradientError(tangle, .{ 0.4, 0.7, -0.2 }) < 0.02);
    const heart: Heart = .{};
    // Its point is at the bottom, and its top dips between the lobes.
    try near(@as(f32, 0), heart.value(.{ 0, -1, 0 }), 0.0001);
    try expect(heart.value(.{ 0, 0, 0 }) < 0);
    try expect(heart.value(.{ 0.6, 1.1, 0 }) < 0);
    try expect(heart.value(.{ 0, 1.1, 0 }) > 0);
    try near(heart.value(.{ 0.5, 0.3, 0.2 }), heart.value(.{ -0.5, 0.3, -0.2 }), 0.0001);
    try expect(gradientError(heart, .{ 0.5, 0.3, 0.2 }) < 0.02);
    try expect(gradientError(heart, .{ -0.3, -0.6, 0.1 }) < 0.02);
}

test "shape: Barth's sextic turns onto itself, and a moved field carries its gradient" {
    const barth: Barth = .{};
    try near(@as(f32, -(1 + 2 * 1.61803398875)), barth.value(.{ 0, 0, 0 }), 0.0001);
    // A third of a turn about the long diagonal: x to y, y to z, z to x.
    try near(barth.value(.{ 0.3, 0.9, -0.5 }), barth.value(.{ -0.5, 0.3, 0.9 }), 0.0001);
    try near(barth.value(.{ 0.3, 0.9, -0.5 }), barth.value(.{ -0.3, 0.9, 0.5 }), 0.0001);
    const ball = moved(Superellipsoid{ .radii = .{ 0.5, 0.5, 0.5 } }, .{ 3, 1, 0 });
    try near(@as(f32, 0), ball.value(.{ 3.5, 1, 0 }), 0.0001);
    try near(@as(f32, -1), ball.value(.{ 3, 1, 0 }), 0.0001);
    try near(@as(f32, 1), solve.normal(ball, .{ 3, 1.5, 0 })[1], 0.0001);
    // A field without a gradient still has a normal once moved.
    try near(@as(f32, 1), vec.length(solve.normal(moved(barth, .{ 1, 0, 0 }), .{ 1.4, 0.2, 0.3 })), 0.001);
}
