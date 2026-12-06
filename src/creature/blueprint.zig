//! A creature as a page of numbers. A `Blueprint` says what an animal is built like: which body
//! plan it follows, how long and deep it is, what stands on its head and back and what hangs off
//! the end of it. It is data only. A game draws it with the kit's curves and sweeps, and can read
//! the same page for hit boxes, name plates and how fast the thing ought to run.
//!
//! Lengths are in the creature's own units at a size of one (metres, for most games). The body
//! lies along x with its head toward +x, y up.
const std = @import("std");

/// How the body is carried.
///   theropod   two legs, the body level, balanced by the tail: tyrants, raptors, wyverns
///   quadruped  four legs or more under a level body: from a hare to a long-necked giant
///   flyer      carried by its wings, legs tucked: birds, bats, pterosaurs
///   serpent    no legs, a body that winds
///   humanoid   upright on two legs with arms that hold things
pub const Plan = enum { theropod, quadruped, flyer, serpent, humanoid };

/// The shape of the skull.
///   jaw     deep and toothed
///   beak    hooked
///   snout   a mammal's muzzle
///   blunt   round, with small features
///   lance   a long toothless bill with a crest swept back from it
///   dragon  a long toothed muzzle with a brow ridge
pub const Head = enum { jaw, beak, snout, blunt, lance, dragon };

pub const Horns = enum { none, brow, tri, unicorn, antlers, ram, crown };

/// What runs down the spine.
pub const Back = enum { none, sail, plates, spikes, mane, shell, feathers, crystals, flame };

pub const Tail = enum { none, heavy, whip, club, spiked, fan, flame, fluke, tuft };

pub const Wings = enum { none, leather, feather };

/// What a humanoid carries.
pub const Weapon = enum { none, spear, club, blade, staff };

pub const Blueprint = struct {
    plan: Plan,
    /// Nose of the chest to the root of the tail, how deep the barrel is, and how wide.
    long: f32 = 1.4,
    deep: f32 = 0.5,
    wide: f32 = 0.42,
    /// Ground to hip.
    leg: f32 = 0.8,
    leg_thick: f32 = 0.12,
    /// Pairs of walking legs. A quadruped has two; a basilisk three, an eight-legged horse four.
    leg_pairs: u8 = 2,
    /// Low and sprawled like a lizard, with the elbows out.
    sprawl: bool = false,
    neck: f32 = 0.4,
    /// How steeply the neck rises: 0 level, 1 straight up.
    neck_rise: f32 = 0.5,
    head: Head = .snout,
    head_size: f32 = 0.3,
    heads: u8 = 1,
    horns: Horns = .none,
    horn_size: f32 = 0.3,
    /// A bony shield behind the skull.
    frill: bool = false,
    ears: f32 = 0,
    tusks: f32 = 0,
    back: Back = .none,
    back_size: f32 = 0.3,
    tail: Tail = .whip,
    tail_long: f32 = 1.0,
    tails: u8 = 1,
    wings: Wings = .none,
    wing_span: f32 = 1.6,
    /// Fore limbs that do not walk: a theropod's arms, a humanoid's. Zero for none.
    arms: f32 = 0,
    weapon: Weapon = .none,
    /// Lit markings along the flank.
    marks: bool = false,
    stripes: bool = false,

    /// How high the top of it stands at a size of one, for a name plate or a camera.
    pub fn height(self: Blueprint) f32 {
        const crest = (if (self.horns != .none) self.horn_size * 0.6 else 0) + (if (self.back != .none) self.back_size * 0.5 else 0);
        return switch (self.plan) {
            .theropod => self.leg + self.deep * 0.5 + @max(self.neck * self.neck_rise + self.head_size, crest),
            .quadruped => (if (self.sprawl) self.leg * 0.55 else self.leg) + self.deep * 0.5 + @max(self.neck * self.neck_rise + self.head_size, crest),
            .flyer => 1.6 + self.deep + self.head_size,
            .serpent => self.deep * 2 + self.neck * 0.9 + self.head_size,
            .humanoid => self.leg + self.long + self.neck * 0.5 + self.head_size * 1.6 + crest,
        };
    }

    /// How far its nose is ahead of its middle, for how near a thing may stand to it.
    pub fn reach(self: Blueprint) f32 {
        return switch (self.plan) {
            .humanoid => self.wide + self.arms,
            .serpent => self.long * 0.3 + self.head_size,
            else => self.long * 0.5 + self.neck * (1 - self.neck_rise * 0.6) + self.head_size,
        };
    }

    /// The whole length of it, nose to tail tip.
    pub fn length(self: Blueprint) f32 {
        return self.reach() + self.long * 0.5 + if (self.tail == .none) 0 else self.tail_long;
    }
};

test "a blueprint's measures follow its numbers" {
    const hare: Blueprint = .{ .plan = .quadruped, .long = 0.5, .deep = 0.26, .leg = 0.3, .neck = 0.12, .head_size = 0.16, .tail = .tuft, .tail_long = 0.1 };
    const giant: Blueprint = .{ .plan = .quadruped, .long = 4, .deep = 1.8, .leg = 2.4, .neck = 4.5, .neck_rise = 0.7, .head_size = 0.5, .tail_long = 5 };
    try std.testing.expect(giant.height() > 6 and hare.height() < 0.8);
    try std.testing.expect(giant.length() > 9 and giant.reach() > hare.length());
    const lizard: Blueprint = .{ .plan = .quadruped, .sprawl = true };
    const dog: Blueprint = .{ .plan = .quadruped };
    try std.testing.expect(lizard.height() < dog.height());
}
