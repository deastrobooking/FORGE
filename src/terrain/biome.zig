//! Sorting ground into kinds by where it lies. A game describes each of its biomes as the climate
//! it likes; `classify` says which one a point's climate suits best. The kit knows nothing of
//! what the biomes are: they are indices into the game's own table.
const std = @import("std");

/// What a point of ground is like, each in 0..1: how high it stands between sea and summit, how
/// steep it is, how wet and how warm.
pub const Climate = struct {
    height: f32 = 0.5,
    slope: f32 = 0,
    moisture: f32 = 0.5,
    heat: f32 = 0.5,
};

/// The climate one biome likes: the middle of what suits it in each measure, and how far from
/// that it will still grow (`reach`; a wide reach means it does not care).
pub const Niche = struct {
    height: f32 = 0.5,
    slope: f32 = 0,
    moisture: f32 = 0.5,
    heat: f32 = 0.5,
    reach: Climate = .{ .height = 1, .slope = 1, .moisture = 1, .heat = 1 },

    /// How well a climate suits it: 1 at its heart, falling toward 0 past its reach.
    pub fn suits(self: Niche, climate: Climate) f32 {
        var score: f32 = 1;
        inline for (.{ "height", "slope", "moisture", "heat" }) |measure| {
            const off = (@field(climate, measure) - @field(self, measure)) / @max(0.0001, @field(self.reach, measure));
            score *= @exp(-off * off);
        }
        return score;
    }
};

/// The index of the niche a climate suits best.
pub fn classify(niches: []const Niche, climate: Climate) usize {
    var best: usize = 0;
    var most: f32 = -1;
    for (niches, 0..) |niche, i| {
        const score = niche.suits(climate);
        if (score > most) {
            most = score;
            best = i;
        }
    }
    return best;
}

test "ground goes to the biome whose climate it matches" {
    const niches = [_]Niche{
        .{ .height = 0.05, .reach = .{ .height = 0.08, .slope = 1, .moisture = 1, .heat = 1 } }, // beach
        .{ .height = 0.3, .moisture = 0.8, .reach = .{ .height = 0.3, .slope = 0.5, .moisture = 0.3, .heat = 1 } }, // jungle
        .{ .height = 0.3, .moisture = 0.1, .reach = .{ .height = 0.3, .slope = 0.5, .moisture = 0.3, .heat = 1 } }, // desert
        .{ .height = 0.9, .heat = 0.1, .reach = .{ .height = 0.25, .slope = 1, .moisture = 1, .heat = 0.4 } }, // snow
    };
    try std.testing.expectEqual(@as(usize, 0), classify(&niches, .{ .height = 0.03 }));
    try std.testing.expectEqual(@as(usize, 1), classify(&niches, .{ .height = 0.3, .moisture = 0.85 }));
    try std.testing.expectEqual(@as(usize, 2), classify(&niches, .{ .height = 0.35, .moisture = 0.05 }));
    try std.testing.expectEqual(@as(usize, 3), classify(&niches, .{ .height = 0.95, .heat = 0.05 }));
}
