//! Rapier under `flutter3d_physics`' bodies: a flat C surface over one
//! `rapier3d` world, which `lib/src/rapier_bindings.dart` binds.
//!
//! Everything a caller holds is a number: a body is the index of its slot,
//! a joint the index of its own, and neither is handed out twice in one
//! world, so a number kept past its body is refused rather than read as
//! another. Every call that names one checks it and answers a negative
//! number, or does nothing, for one that is gone: nothing here panics on a
//! caller's mistake, since a panic across the boundary ends the process.
//!
//! **The combine rules are flutter3d's, not Rapier's.** Rapier knows four
//! of the five (no geometric mean) and has no "the number alone against the
//! level", so every collider asks for the contact hook and the friction and
//! restitution of each solver contact are written from the two sides'
//! numbers and rules as `flutter3d_physics`' `CombineRule` says.

use rapier3d::na::{Quaternion, UnitQuaternion};
use rapier3d::parry::query::ShapeCastOptions;
use rapier3d::parry::shape::TriMeshFlags;
use rapier3d::prelude::*;
use serde::{Deserialize, Serialize};

/// A body as the world treats it in a contact (see [`combined`]).
const KIND_LEVEL: u8 = 0;
const KIND_KINEMATIC: u8 = 1;
const KIND_BODY: u8 = 2;

/// The rule codes: `CombineRule.values`' order, -1 for none.
const RULE_NONE: i8 = -1;
const RULE_GEOMETRIC_MEAN: i8 = 0;
const RULE_AVERAGE: i8 = 1;
const RULE_MIN: i8 = 2;
const RULE_MULTIPLY: i8 = 3;
const RULE_MAX: i8 = 4;

/// The body types a caller names.
const TYPE_DYNAMIC: i32 = 0;
const TYPE_KINEMATIC: i32 = 1;
const TYPE_FIXED: i32 = 2;
const TYPE_MOVED: i32 = 3;

/// The shapes a caller names.
const SHAPE_BOX: i32 = 0;
const SHAPE_SPHERE: i32 = 1;
const SHAPE_CAPSULE: i32 = 2;
const SHAPE_HULL: i32 = 3;
const SHAPE_MESH: i32 = 4;

/// The joints a caller names: `JointType.standard`'s order.
const JOINT_FIXED: i32 = 0;
const JOINT_BALL: i32 = 1;
const JOINT_HINGE: i32 = 2;
const JOINT_SLIDER: i32 = 3;

/// The doubles one contact takes in [`f3dr_contacts`]' buffer.
pub const CONTACT_STRIDE: usize = 13;

/// How strongly a motor chases its speed: high enough that its force limit,
/// not its gain, is what holds it back.
const MOTOR_GAIN: Real = 1.0e4;

#[derive(Clone, Copy, Serialize, Deserialize)]
struct Props {
    friction: Real,
    restitution: Real,
    friction_rule: i8,
    restitution_rule: i8,
    kind: u8,
}

#[derive(Clone, Copy, Serialize, Deserialize)]
struct Slot {
    body: RigidBodyHandle,
    collider: ColliderHandle,
    props: Props,
}

#[derive(Clone, Copy, Serialize, Deserialize)]
struct JointSlot {
    handle: ImpulseJointHandle,
    kind: i32,
}

/// Everything a snapshot carries: the world as Rapier holds it, and the
/// slots that name its parts.
#[derive(Serialize, Deserialize)]
struct State {
    gravity: Vector<Real>,
    params: IntegrationParameters,
    islands: IslandManager,
    broad: DefaultBroadPhase,
    narrow: NarrowPhase,
    bodies: RigidBodySet,
    colliders: ColliderSet,
    joints: ImpulseJointSet,
    multibodies: MultibodyJointSet,
    ccd: CCDSolver,
    slots: Vec<Option<Slot>>,
    joint_slots: Vec<Option<JointSlot>>,
}

/// A world, as a caller holds it through a pointer.
pub struct World {
    state: State,
    pipeline: PhysicsPipeline,
    query: QueryPipeline,
    /// What each slot's body was moving at before the last step, for the
    /// velocity a contact was struck at: linear, angular, centre.
    before: Vec<[Real; 9]>,
    contacts: Vec<f64>,
}

/// The contact hook: every solver contact's friction and restitution, from
/// the two sides' slots.
struct Hooks<'a> {
    slots: &'a [Option<Slot>],
}

fn slot_of(slots: &[Option<Slot>], colliders: &ColliderSet, h: ColliderHandle) -> Option<Props> {
    let id = colliders.get(h)?.user_data as usize;
    slots.get(id).copied().flatten().map(|s| s.props)
}

fn combine(rule: i8, a: Real, b: Real) -> Real {
    match rule {
        RULE_AVERAGE => (a + b) * 0.5,
        RULE_MIN => a.min(b),
        RULE_MULTIPLY => a * b,
        RULE_MAX => a.max(b),
        _ => (a * b).sqrt(),
    }
}

/// The rule two sides combine by: the one named over none, the later of two.
fn between(a: i8, b: i8) -> i8 {
    if a == RULE_NONE {
        b
    } else if b == RULE_NONE {
        a
    } else {
        a.max(b)
    }
}

/// The pair's friction and restitution, as `Dynamics` combines them: two
/// bodies by their rule, else the geometric mean of friction and the larger
/// restitution; a body against the level or a driven body by its rule with
/// the other side's number, else by its own number alone.
fn combined(a: Props, b: Props) -> Option<(Real, Real)> {
    let (body, other, both) = match (a.kind, b.kind) {
        (KIND_BODY, KIND_BODY) => (a, b, true),
        (KIND_BODY, _) => (a, b, false),
        (_, KIND_BODY) => (b, a, false),
        _ => return None,
    };
    let fr = between(body.friction_rule, other.friction_rule);
    let rr = between(body.restitution_rule, other.restitution_rule);
    let friction = match (fr, both) {
        (RULE_NONE, true) => (body.friction * other.friction).sqrt(),
        (RULE_NONE, false) => body.friction,
        (rule, _) => combine(rule, body.friction, other.friction),
    };
    let restitution = match (rr, both) {
        (RULE_NONE, true) => body.restitution.max(other.restitution),
        (RULE_NONE, false) => body.restitution,
        (rule, _) => combine(rule, body.restitution, other.restitution),
    };
    Some((friction, restitution))
}

impl PhysicsHooks for Hooks<'_> {
    fn modify_solver_contacts(&self, context: &mut ContactModificationContext) {
        let a = slot_of(self.slots, context.colliders, context.collider1);
        let b = slot_of(self.slots, context.colliders, context.collider2);
        let (Some(a), Some(b)) = (a, b) else { return };
        let Some((friction, restitution)) = combined(a, b) else { return };
        for contact in context.solver_contacts.iter_mut() {
            contact.friction = friction;
            contact.restitution = restitution;
        }
    }
}

fn shape_of(kind: i32, a: f64, b: f64, c: f64, points: *const f64, count: usize) -> Option<SharedShape> {
    match kind {
        SHAPE_BOX => Some(SharedShape::cuboid(a as Real, b as Real, c as Real)),
        SHAPE_SPHERE => Some(SharedShape::ball(a as Real)),
        SHAPE_CAPSULE => Some(SharedShape::capsule_y(a as Real, b as Real)),
        SHAPE_HULL | SHAPE_MESH => {
            if points.is_null() || count == 0 {
                return None;
            }
            // SAFETY: the caller hands `count` points of three doubles.
            let flat = unsafe { std::slice::from_raw_parts(points, count * 3) };
            let vertices: Vec<Point<Real>> = flat
                .chunks_exact(3)
                .map(|p| point![p[0] as Real, p[1] as Real, p[2] as Real])
                .collect();
            if kind == SHAPE_HULL {
                SharedShape::convex_hull(&vertices)
            } else {
                let triangles = (0..vertices.len() as u32 / 3)
                    .map(|t| [t * 3, t * 3 + 1, t * 3 + 2])
                    .collect();
                Some(SharedShape::trimesh_with_flags(vertices, triangles, TriMeshFlags::FIX_INTERNAL_EDGES))
            }
        }
        _ => None,
    }
}

fn pose(p: [f64; 3], q: [f64; 4]) -> Isometry<Real> {
    let rotation = UnitQuaternion::from_quaternion(Quaternion::new(
        q[3] as Real,
        q[0] as Real,
        q[1] as Real,
        q[2] as Real,
    ));
    Isometry::from_parts(Translation::new(p[0] as Real, p[1] as Real, p[2] as Real), rotation)
}

fn body_type(kind: i32) -> Option<RigidBodyType> {
    match kind {
        TYPE_DYNAMIC => Some(RigidBodyType::Dynamic),
        TYPE_KINEMATIC => Some(RigidBodyType::KinematicVelocityBased),
        TYPE_FIXED => Some(RigidBodyType::Fixed),
        TYPE_MOVED => Some(RigidBodyType::KinematicPositionBased),
        _ => None,
    }
}

fn groups(layer: u32, mask: u32) -> InteractionGroups {
    InteractionGroups::new(Group::from_bits_retain(layer), Group::from_bits_retain(mask))
}

impl World {
    fn new() -> World {
        World {
            state: State {
                gravity: vector![0.0, -9.81, 0.0],
                params: IntegrationParameters::default(),
                islands: IslandManager::new(),
                broad: DefaultBroadPhase::new(),
                narrow: NarrowPhase::new(),
                bodies: RigidBodySet::new(),
                colliders: ColliderSet::new(),
                joints: ImpulseJointSet::new(),
                multibodies: MultibodyJointSet::new(),
                ccd: CCDSolver::new(),
                slots: Vec::new(),
                joint_slots: Vec::new(),
            },
            pipeline: PhysicsPipeline::new(),
            query: QueryPipeline::new(),
            before: Vec::new(),
            contacts: Vec::new(),
        }
    }

    fn slot(&self, id: i32) -> Option<Slot> {
        if id < 0 {
            return None;
        }
        self.state.slots.get(id as usize).copied().flatten()
    }

    fn body_mut(&mut self, id: i32) -> Option<&mut RigidBody> {
        let slot = self.slot(id)?;
        self.state.bodies.get_mut(slot.body)
    }

    fn collider_mut(&mut self, id: i32) -> Option<&mut Collider> {
        let slot = self.slot(id)?;
        self.state.colliders.get_mut(slot.collider)
    }

    fn step(&mut self, dt: Real) {
        let s = &mut self.state;
        s.params.dt = dt;
        self.before.clear();
        self.before.resize(s.slots.len(), [0.0; 9]);
        for (i, slot) in s.slots.iter().enumerate() {
            let Some(slot) = slot else { continue };
            let Some(body) = s.bodies.get(slot.body) else { continue };
            let (v, w, c) = (body.linvel(), body.angvel(), body.center_of_mass());
            self.before[i] = [v.x, v.y, v.z, w.x, w.y, w.z, c.x, c.y, c.z];
        }
        let hooks = Hooks { slots: &s.slots };
        self.pipeline.step(
            &s.gravity,
            &s.params,
            &mut s.islands,
            &mut s.broad,
            &mut s.narrow,
            &mut s.bodies,
            &mut s.colliders,
            &mut s.joints,
            &mut s.multibodies,
            &mut s.ccd,
            Some(&mut self.query),
            &hooks,
            &(),
        );
        self.gather_contacts();
    }

    /// The velocity slot [id]'s body moved at before the step, at [p].
    fn velocity_before(&self, id: usize, p: &Point<Real>) -> Vector<Real> {
        let Some(b) = self.before.get(id) else { return Vector::zeros() };
        let v = vector![b[0], b[1], b[2]];
        let w = vector![b[3], b[4], b[5]];
        let r = p - point![b[6], b[7], b[8]];
        v + w.cross(&r)
    }

    /// Every manifold in contact after a step, into [`World::contacts`]: the
    /// two slots, the manifold's number, the middle of its points, its normal
    /// out of the second into the first, the normal impulse, and the first's
    /// point's velocity against the second's before the step.
    fn gather_contacts(&mut self) {
        let mut out = std::mem::take(&mut self.contacts);
        out.clear();
        let s = &self.state;
        for pair in s.narrow.contact_pairs() {
            if !pair.has_any_active_contact {
                continue;
            }
            let (Some(c1), Some(c2)) = (s.colliders.get(pair.collider1), s.colliders.get(pair.collider2)) else {
                continue;
            };
            let (i1, i2) = (c1.user_data as usize, c2.user_data as usize);
            for (feature, manifold) in pair.manifolds.iter().enumerate() {
                let contacts = &manifold.data.solver_contacts;
                if contacts.is_empty() {
                    continue;
                }
                let mut middle = Vector::zeros();
                for c in contacts {
                    middle += c.point.coords;
                }
                let middle = Point::from(middle / contacts.len() as Real);
                let impulse: Real = manifold.points.iter().map(|p| p.data.impulse).sum();
                let n = -manifold.data.normal;
                let v = self.velocity_before(i1, &middle) - self.velocity_before(i2, &middle);
                out.extend_from_slice(&[
                    i1 as f64,
                    i2 as f64,
                    feature as f64,
                    middle.x as f64,
                    middle.y as f64,
                    middle.z as f64,
                    n.x as f64,
                    n.y as f64,
                    n.z as f64,
                    impulse as f64,
                    v.x as f64,
                    v.y as f64,
                    v.z as f64,
                ]);
            }
        }
        self.contacts = out;
    }

    /// The colliders put where their bodies are now — a teleport or a
    /// mover placed since the step — and the query's tree rebuilt over them.
    fn prepare_query(&mut self) {
        let s = &mut self.state;
        s.bodies.propagate_modified_body_positions_to_colliders(&mut s.colliders);
        self.query.update(&s.colliders);
    }

    fn query_filter_test(&self, mask: u32, ignore: i32) -> impl Fn(ColliderHandle, &Collider) -> bool {
        let skip = self.slot(ignore).map(|s| s.collider);
        move |h: ColliderHandle, c: &Collider| {
            Some(h) != skip && (c.collision_groups().memberships.bits() & mask) != 0
        }
    }
}

/// The surface's version, which the Dart side checks before it trusts the
/// rest: bumped whenever a function's meaning or a layout changes.
#[no_mangle]
pub extern "C" fn f3dr_version() -> i32 {
    4
}

/// [bytes] of zeroed memory for a caller's arguments and answers, eight
/// aligned, or null when there is none to give. In the browser the Dart
/// side has no allocator of its own in the module's memory; natively it
/// uses its own, and this is there all the same.
#[no_mangle]
pub extern "C" fn f3dr_alloc(bytes: i32) -> *mut u8 {
    let Ok(layout) = std::alloc::Layout::from_size_align(bytes.max(8) as usize, 8) else {
        return std::ptr::null_mut();
    };
    unsafe { std::alloc::alloc_zeroed(layout) }
}

/// Gives back what [`f3dr_alloc`] gave, of the same [bytes].
///
/// # Safety
/// [p] came from [`f3dr_alloc`] with [bytes] and was not freed.
#[no_mangle]
pub unsafe extern "C" fn f3dr_free(p: *mut u8, bytes: i32) {
    if p.is_null() {
        return;
    }
    if let Ok(layout) = std::alloc::Layout::from_size_align(bytes.max(8) as usize, 8) {
        std::alloc::dealloc(p, layout);
    }
}

#[no_mangle]
pub extern "C" fn f3dr_world_new() -> *mut World {
    Box::into_raw(Box::new(World::new()))
}

/// # Safety
/// [w] is a world [`f3dr_world_new`] made and nobody freed.
#[no_mangle]
pub unsafe extern "C" fn f3dr_world_free(w: *mut World) {
    if !w.is_null() {
        drop(Box::from_raw(w));
    }
}

/// # Safety
/// As [`f3dr_world_free`], for every call below that takes a world.
#[no_mangle]
pub unsafe extern "C" fn f3dr_world_set_gravity(w: *mut World, x: f64, y: f64, z: f64) {
    (*w).state.gravity = vector![x as Real, y as Real, z as Real];
}

/// The solver's iterations a step: four by default. Nought or less is one.
///
/// # Safety
/// As [`f3dr_world_free`].
#[no_mangle]
pub unsafe extern "C" fn f3dr_world_set_iterations(w: *mut World, iterations: i32) {
    let n = std::num::NonZeroUsize::new(iterations.max(1) as usize).unwrap_or(std::num::NonZeroUsize::MIN);
    (*w).state.params.num_solver_iterations = n;
}

/// # Safety
/// As [`f3dr_world_free`].
#[no_mangle]
pub unsafe extern "C" fn f3dr_world_step(w: *mut World, dt: f64) {
    if dt > 0.0 && dt.is_finite() {
        (*w).step(dt as Real);
    }
}

/// A body of [kind] (dynamic, kinematic, fixed or moved), of shape [shape]
/// ([a], [b], [c] its sizes; [points] for a hull or a mesh), at [p] turned
/// by [q], weighing [mass] with the principal moments [inertia], its turning
/// locked unless [rotates]. Its slot, or -1 for a shape that cannot be made.
///
/// # Safety
/// As [`f3dr_world_free`]; [p] holds three doubles, [q] four, [inertia]
/// three, and [points] `count` points of three.
#[no_mangle]
pub unsafe extern "C" fn f3dr_body_add(
    w: *mut World,
    kind: i32,
    shape: i32,
    a: f64,
    b: f64,
    c: f64,
    points: *const f64,
    count: i32,
    p: *const f64,
    q: *const f64,
    mass: f64,
    inertia: *const f64,
    rotates: i32,
    layer: u32,
    mask: u32,
) -> i32 {
    let world = &mut *w;
    let Some(t) = body_type(kind) else { return -1 };
    let Some(shape) = shape_of(shape, a, b, c, points, count.max(0) as usize) else { return -1 };
    let p = std::slice::from_raw_parts(p, 3);
    let q = std::slice::from_raw_parts(q, 4);
    let i = std::slice::from_raw_parts(inertia, 3);
    let id = world.state.slots.len();
    let mut builder = RigidBodyBuilder::new(t)
        .position(pose([p[0], p[1], p[2]], [q[0], q[1], q[2], q[3]]))
        .can_sleep(true);
    if rotates == 0 {
        builder = builder.lock_rotations();
    }
    let mut body = builder.build();
    if kind == TYPE_DYNAMIC || kind == TYPE_KINEMATIC {
        let m = if mass > 0.0 { mass as Real } else { 0.0 };
        let moments = vector![i[0] as Real, i[1] as Real, i[2] as Real];
        body.set_additional_mass_properties(MassProperties::new(Point::origin(), m, moments), false);
    }
    let s = &mut world.state;
    let body = s.bodies.insert(body);
    let collider = ColliderBuilder::new(shape)
        .density(0.0)
        .collision_groups(groups(layer, mask))
        .active_hooks(ActiveHooks::MODIFY_SOLVER_CONTACTS)
        .user_data(id as u128)
        .build();
    let collider = s.colliders.insert_with_parent(collider, body, &mut s.bodies);
    let kind = if kind == TYPE_MOVED || kind == TYPE_FIXED { KIND_LEVEL } else { KIND_BODY };
    s.slots.push(Some(Slot {
        body,
        collider,
        props: Props {
            friction: 0.5,
            restitution: 0.0,
            friction_rule: RULE_NONE,
            restitution_rule: RULE_NONE,
            kind,
        },
    }));
    id as i32
}

/// # Safety
/// As [`f3dr_world_free`].
#[no_mangle]
pub unsafe extern "C" fn f3dr_body_remove(w: *mut World, id: i32) {
    let world = &mut *w;
    let Some(slot) = world.slot(id) else { return };
    let s = &mut world.state;
    s.bodies.remove(slot.body, &mut s.islands, &mut s.colliders, &mut s.joints, &mut s.multibodies, true);
    s.slots[id as usize] = None;
}

/// Switches slot [id]'s body to [kind], waking it. Whether it could.
///
/// # Safety
/// As [`f3dr_world_free`].
#[no_mangle]
pub unsafe extern "C" fn f3dr_body_set_type(w: *mut World, id: i32, kind: i32) -> i32 {
    let world = &mut *w;
    let Some(t) = body_type(kind) else { return 0 };
    let Some(body) = world.body_mut(id) else { return 0 };
    body.set_body_type(t, true);
    1
}

/// Slot [id]'s numbers in a contact: its [friction] and [restitution], the
/// rule of each (-1 for none), and whether it is a body (1), a driven body
/// (2) or level geometry (0).
///
/// # Safety
/// As [`f3dr_world_free`].
#[no_mangle]
pub unsafe extern "C" fn f3dr_body_set_surface(
    w: *mut World,
    id: i32,
    friction: f64,
    restitution: f64,
    friction_rule: i32,
    restitution_rule: i32,
    kind: i32,
) {
    let world = &mut *w;
    let Some(Some(slot)) = world.state.slots.get_mut(id.max(0) as usize) else { return };
    let rule = |r: i32| if (RULE_GEOMETRIC_MEAN as i32..=RULE_MAX as i32).contains(&r) { r as i8 } else { RULE_NONE };
    slot.props = Props {
        friction: friction as Real,
        restitution: restitution as Real,
        friction_rule: rule(friction_rule),
        restitution_rule: rule(restitution_rule),
        kind: match kind {
            1 => KIND_BODY,
            2 => KIND_KINEMATIC,
            _ => KIND_LEVEL,
        },
    };
}

/// # Safety
/// As [`f3dr_world_free`].
#[no_mangle]
pub unsafe extern "C" fn f3dr_body_set_filter(w: *mut World, id: i32, layer: u32, mask: u32) {
    if let Some(c) = (*w).collider_mut(id) {
        c.set_collision_groups(groups(layer, mask));
    }
}

/// # Safety
/// As [`f3dr_world_free`].
#[no_mangle]
pub unsafe extern "C" fn f3dr_body_set_damping(w: *mut World, id: i32, linear: f64, angular: f64) {
    if let Some(b) = (*w).body_mut(id) {
        b.set_linear_damping(linear as Real);
        b.set_angular_damping(angular as Real);
    }
}

/// Puts slot [id]'s body at [p] turned by [q], a teleport: it has not
/// moved there, and nothing it meets is pushed by the jump.
///
/// # Safety
/// As [`f3dr_world_free`]; [p] holds three doubles and [q] four.
#[no_mangle]
pub unsafe extern "C" fn f3dr_body_set_pose(w: *mut World, id: i32, p: *const f64, q: *const f64) {
    let p = std::slice::from_raw_parts(p, 3);
    let q = std::slice::from_raw_parts(q, 4);
    let at = pose([p[0], p[1], p[2]], [q[0], q[1], q[2], q[3]]);
    if let Some(b) = (*w).body_mut(id) {
        b.set_position(at, true);
    }
}

/// Moves slot [id]'s moved body from [from] to [to] (three doubles each,
/// unturned) over the next step: what a lift or a character did since the
/// last one, so what it meets is carried at the speed it moved.
///
/// # Safety
/// As [`f3dr_world_free`]; [from] and [to] hold three doubles.
#[no_mangle]
pub unsafe extern "C" fn f3dr_body_move(w: *mut World, id: i32, from: *const f64, to: *const f64) {
    let from = std::slice::from_raw_parts(from, 3);
    let to = std::slice::from_raw_parts(to, 3);
    if let Some(b) = (*w).body_mut(id) {
        let turn = *b.rotation();
        b.set_position(Isometry::from_parts(Translation::new(from[0] as Real, from[1] as Real, from[2] as Real), turn), true);
        b.set_next_kinematic_position(Isometry::from_parts(
            Translation::new(to[0] as Real, to[1] as Real, to[2] as Real),
            turn,
        ));
    }
}

/// # Safety
/// As [`f3dr_world_free`]; [v] holds six doubles, linear then angular.
#[no_mangle]
pub unsafe extern "C" fn f3dr_body_set_velocity(w: *mut World, id: i32, v: *const f64) {
    let v = std::slice::from_raw_parts(v, 6);
    if let Some(b) = (*w).body_mut(id) {
        b.set_linvel(vector![v[0] as Real, v[1] as Real, v[2] as Real], true);
        b.set_angvel(vector![v[3] as Real, v[4] as Real, v[5] as Real], true);
    }
}

/// Slot [id]'s body into [out]: its place (3), turn (4, x y z w), velocity
/// (3), spin (3) and whether it sleeps (1). Whether there was one.
///
/// # Safety
/// As [`f3dr_world_free`]; [out] holds fourteen doubles.
#[no_mangle]
pub unsafe extern "C" fn f3dr_body_get(w: *mut World, id: i32, out: *mut f64) -> i32 {
    let world = &mut *w;
    let Some(slot) = world.slot(id) else { return 0 };
    let Some(b) = world.state.bodies.get(slot.body) else { return 0 };
    let out = std::slice::from_raw_parts_mut(out, 14);
    let p = b.translation();
    let q = b.rotation();
    let v = b.linvel();
    let a = b.angvel();
    let values = [
        p.x, p.y, p.z, q.i, q.j, q.k, q.w, v.x, v.y, v.z, a.x, a.y, a.z,
        if b.is_sleeping() { 1.0 } else { 0.0 },
    ];
    for (o, v) in out.iter_mut().zip(values) {
        *o = v as f64;
    }
    1
}

/// # Safety
/// As [`f3dr_world_free`].
#[no_mangle]
pub unsafe extern "C" fn f3dr_body_wake(w: *mut World, id: i32) {
    if let Some(b) = (*w).body_mut(id) {
        b.wake_up(true);
    }
}

/// # Safety
/// As [`f3dr_world_free`].
#[no_mangle]
pub unsafe extern "C" fn f3dr_body_sleep(w: *mut World, id: i32) {
    if let Some(b) = (*w).body_mut(id) {
        b.sleep();
    }
}

/// The nearest collider a ray from [o] along the unit [d] meets within
/// [max], on a layer in [mask] and not slot [ignore]'s: its slot, and its
/// distance, point and normal in [out]; -1 when it meets none.
///
/// # Safety
/// As [`f3dr_world_free`]; [o] and [d] hold three doubles, [out] seven.
#[no_mangle]
pub unsafe extern "C" fn f3dr_ray_cast(
    w: *mut World,
    o: *const f64,
    d: *const f64,
    max: f64,
    mask: u32,
    ignore: i32,
    out: *mut f64,
) -> i32 {
    let world = &mut *w;
    let o = std::slice::from_raw_parts(o, 3);
    let d = std::slice::from_raw_parts(d, 3);
    world.prepare_query();
    let s = &world.state;
    let ray = Ray::new(
        point![o[0] as Real, o[1] as Real, o[2] as Real],
        vector![d[0] as Real, d[1] as Real, d[2] as Real],
    );
    let test = world.query_filter_test(mask, ignore);
    let filter = QueryFilter::new().exclude_sensors().predicate(&test);
    let Some((h, hit)) = world.query.cast_ray_and_get_normal(&s.bodies, &s.colliders, &ray, max as Real, true, filter)
    else {
        return -1;
    };
    let point = ray.point_at(hit.time_of_impact);
    let out = std::slice::from_raw_parts_mut(out, 7);
    let values = [hit.time_of_impact, point.x, point.y, point.z, hit.normal.x, hit.normal.y, hit.normal.z];
    for (o, v) in out.iter_mut().zip(values) {
        *o = v as f64;
    }
    s.colliders.get(h).map_or(-1, |c| c.user_data as i32)
}

/// The first collider a box of half extents [h] moved without turning from
/// [o] by [delta] meets, on a layer in [mask] and not slot [ignore]'s: its
/// slot, and the fraction of the move and the face's normal in [out]; -1
/// when it meets none, or starts inside one.
///
/// # Safety
/// As [`f3dr_world_free`]; [h], [o] and [delta] hold three doubles, [out]
/// four.
#[no_mangle]
pub unsafe extern "C" fn f3dr_box_cast(
    w: *mut World,
    h: *const f64,
    o: *const f64,
    delta: *const f64,
    mask: u32,
    ignore: i32,
    out: *mut f64,
) -> i32 {
    let world = &mut *w;
    let h = std::slice::from_raw_parts(h, 3);
    let o = std::slice::from_raw_parts(o, 3);
    let delta = std::slice::from_raw_parts(delta, 3);
    world.prepare_query();
    let s = &world.state;
    let shape = Cuboid::new(vector![h[0] as Real, h[1] as Real, h[2] as Real]);
    let at = Isometry::translation(o[0] as Real, o[1] as Real, o[2] as Real);
    let velocity = vector![delta[0] as Real, delta[1] as Real, delta[2] as Real];
    let test = world.query_filter_test(mask, ignore);
    let filter = QueryFilter::new().exclude_sensors().predicate(&test);
    let options = ShapeCastOptions {
        max_time_of_impact: 1.0,
        target_distance: 0.0,
        stop_at_penetration: true,
        compute_impact_geometry_on_penetration: false,
    };
    let Some((handle, hit)) = world.query.cast_shape(&s.bodies, &s.colliders, &at, &velocity, &shape, options, filter)
    else {
        return -1;
    };
    if hit.time_of_impact <= 0.0 {
        return -1;
    }
    let out = std::slice::from_raw_parts_mut(out, 4);
    let n = hit.normal1;
    let values = [hit.time_of_impact, n.x, n.y, n.z];
    for (o, v) in out.iter_mut().zip(values) {
        *o = v as f64;
    }
    s.colliders.get(handle).map_or(-1, |c| c.user_data as i32)
}

fn local_frame(body: &RigidBody, anchor: &Point<Real>) -> Isometry<Real> {
    let inverse = body.position().inverse();
    Isometry::from_parts(Translation::from((inverse * anchor).coords), body.rotation().inverse())
}

/// A joint of [kind] holding slot [b]'s body against slot [a]'s at the
/// world point [anchor], along the world [axis] for a hinge or a slider,
/// driven toward [speed] with at most [max_force] when [motor]. Its number,
/// or -1 when a body is gone or the kind is not one of the four.
///
/// # Safety
/// As [`f3dr_world_free`]; [anchor] and [axis] hold three doubles.
#[no_mangle]
pub unsafe extern "C" fn f3dr_joint_add(
    w: *mut World,
    kind: i32,
    a: i32,
    b: i32,
    anchor: *const f64,
    axis: *const f64,
    motor: i32,
    speed: f64,
    max_force: f64,
) -> i32 {
    let world = &mut *w;
    let (Some(sa), Some(sb)) = (world.slot(a), world.slot(b)) else { return -1 };
    let anchor = std::slice::from_raw_parts(anchor, 3);
    let axis = std::slice::from_raw_parts(axis, 3);
    let anchor = point![anchor[0] as Real, anchor[1] as Real, anchor[2] as Real];
    let axis = vector![axis[0] as Real, axis[1] as Real, axis[2] as Real];
    let s = &mut world.state;
    let (Some(ba), Some(bb)) = (s.bodies.get(sa.body), s.bodies.get(sb.body)) else { return -1 };
    let f1 = local_frame(ba, &anchor);
    let f2 = local_frame(bb, &anchor);
    let mut joint: GenericJoint = match kind {
        JOINT_FIXED => FixedJointBuilder::new().local_frame1(f1).local_frame2(f2).build().into(),
        JOINT_BALL => SphericalJointBuilder::new()
            .local_anchor1(Point::from(f1.translation.vector))
            .local_anchor2(Point::from(f2.translation.vector))
            .build()
            .into(),
        JOINT_HINGE | JOINT_SLIDER => {
            let Some(unit) = UnitVector::try_new(axis, 1.0e-6) else { return -1 };
            let a1 = UnitVector::new_unchecked(ba.rotation().inverse() * unit.into_inner());
            let a2 = UnitVector::new_unchecked(bb.rotation().inverse() * unit.into_inner());
            let mut joint: GenericJoint = if kind == JOINT_HINGE {
                RevoluteJointBuilder::new(a1).build().into()
            } else {
                PrismaticJointBuilder::new(a1).build().into()
            };
            joint
                .set_local_anchor1(Point::from(f1.translation.vector))
                .set_local_anchor2(Point::from(f2.translation.vector))
                .set_local_axis1(a1)
                .set_local_axis2(a2);
            joint
        }
        _ => return -1,
    };
    // Two bodies a joint holds together do not collide: a hinge's two
    // halves overlap at the pin, and a contact there would fight the joint.
    joint.set_contacts_enabled(false);
    if motor != 0 {
        drive(&mut joint, kind, Some((speed as Real, max_force as Real)));
    }
    let handle = s.joints.insert(sa.body, sb.body, joint, true);
    s.joint_slots.push(Some(JointSlot { handle, kind }));
    (s.joint_slots.len() - 1) as i32
}

fn drive(joint: &mut GenericJoint, kind: i32, motor: Option<(Real, Real)>) {
    let axis = if kind == JOINT_HINGE { JointAxis::AngX } else { JointAxis::LinX };
    match motor {
        Some((speed, max_force)) => {
            joint
                .set_motor_model(axis, MotorModel::ForceBased)
                .set_motor_velocity(axis, speed, MOTOR_GAIN)
                .set_motor_max_force(axis, max_force.max(0.0));
        }
        None => {
            joint.set_motor_velocity(axis, 0.0, 0.0).set_motor_max_force(axis, 0.0);
        }
    }
}

/// # Safety
/// As [`f3dr_world_free`].
#[no_mangle]
pub unsafe extern "C" fn f3dr_joint_remove(w: *mut World, j: i32) {
    let s = &mut (*w).state;
    let Some(Some(slot)) = s.joint_slots.get(j.max(0) as usize).copied() else { return };
    s.joints.remove(slot.handle, true);
    s.joint_slots[j as usize] = None;
}

/// Puts a motor toward [speed] with at most [max_force] on joint [j], or
/// takes it off when not [on]. Whether the joint is a hinge or a slider
/// that is still there.
///
/// # Safety
/// As [`f3dr_world_free`].
#[no_mangle]
pub unsafe extern "C" fn f3dr_joint_set_motor(w: *mut World, j: i32, on: i32, speed: f64, max_force: f64) -> i32 {
    let s = &mut (*w).state;
    let Some(Some(slot)) = s.joint_slots.get(j.max(0) as usize).copied() else { return 0 };
    if slot.kind != JOINT_HINGE && slot.kind != JOINT_SLIDER {
        return 0;
    }
    let Some(joint) = s.joints.get_mut(slot.handle) else { return 0 };
    drive(&mut joint.data, slot.kind, (on != 0).then_some((speed as Real, max_force as Real)));
    1
}

/// How many contacts the last step found; [`f3dr_contacts`] copies them.
///
/// # Safety
/// As [`f3dr_world_free`].
#[no_mangle]
pub unsafe extern "C" fn f3dr_contact_count(w: *mut World) -> i32 {
    ((*w).contacts.len() / CONTACT_STRIDE) as i32
}

/// The last step's contacts into [out], [`CONTACT_STRIDE`] doubles each.
///
/// # Safety
/// As [`f3dr_world_free`]; [out] holds [`f3dr_contact_count`] times
/// [`CONTACT_STRIDE`] doubles.
#[no_mangle]
pub unsafe extern "C" fn f3dr_contacts(w: *mut World, out: *mut f64) {
    let contacts = &(*w).contacts;
    std::ptr::copy_nonoverlapping(contacts.as_ptr(), out, contacts.len());
}

/// The world as bytes, made by [`f3dr_snapshot_take`] and kept until the
/// next one; their count, or -1 when they could not be written.
///
/// # Safety
/// As [`f3dr_world_free`].
#[no_mangle]
pub unsafe extern "C" fn f3dr_snapshot_take(w: *mut World) -> i32 {
    let world = &mut *w;
    match bincode::serialize(&world.state) {
        Ok(bytes) => {
            let n = bytes.len() as i32;
            SNAPSHOT.with(|s| *s.borrow_mut() = bytes);
            n
        }
        Err(_) => -1,
    }
}

/// The bytes [`f3dr_snapshot_take`] made, into [out].
///
/// # Safety
/// [out] holds as many bytes as it answered.
#[no_mangle]
pub unsafe extern "C" fn f3dr_snapshot_copy(out: *mut u8) {
    SNAPSHOT.with(|s| {
        let s = s.borrow();
        std::ptr::copy_nonoverlapping(s.as_ptr(), out, s.len());
    });
}

/// The world put back as [bytes] had it. Whether they could be read; when
/// not, the world is as it was.
///
/// # Safety
/// As [`f3dr_world_free`]; [bytes] holds [count] bytes.
#[no_mangle]
pub unsafe extern "C" fn f3dr_snapshot_restore(w: *mut World, bytes: *const u8, count: i32) -> i32 {
    let world = &mut *w;
    let bytes = std::slice::from_raw_parts(bytes, count.max(0) as usize);
    match bincode::deserialize::<State>(bytes) {
        Ok(state) => {
            world.state = state;
            world.query = QueryPipeline::new();
            world.query.update(&world.state.colliders);
            world.contacts.clear();
            1
        }
        Err(_) => 0,
    }
}

thread_local! {
    static SNAPSHOT: std::cell::RefCell<Vec<u8>> = const { std::cell::RefCell::new(Vec::new()) };
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn combine_matches_the_reference() {
        let body = |f: Real, r: Real, fr: i8, rr: i8| Props {
            friction: f,
            restitution: r,
            friction_rule: fr,
            restitution_rule: rr,
            kind: KIND_BODY,
        };
        let level = Props { kind: KIND_LEVEL, ..body(0.8, 0.0, RULE_NONE, RULE_NONE) };
        // Two bodies naming nothing: the geometric mean and the larger.
        assert_eq!(combined(body(0.25, 0.2, -1, -1), body(1.0, 0.6, -1, -1)), Some((0.5, 0.6)));
        // A body against the level naming nothing: its own numbers.
        assert_eq!(combined(body(0.1, 0.9, -1, -1), level), Some((0.1, 0.9)));
        // A rule against the level: with the level's numbers.
        assert_eq!(combined(body(0.1, 0.9, RULE_MAX, RULE_MIN), level), Some((0.8, 0.0)));
        // Two rules: the later wins.
        assert_eq!(between(RULE_AVERAGE, RULE_MIN), RULE_MIN);
        assert_eq!(between(RULE_NONE, RULE_MULTIPLY), RULE_MULTIPLY);
        assert_eq!(combined(level, level), None);
    }
}
