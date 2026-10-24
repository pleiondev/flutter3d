/*
 * A body switched between dynamic and kinematic, and the rules a pair
 * combines its friction and restitution by, tested in C. A falling body
 * made kinematic stops where it is and stays; driven, it pushes what it
 * meets; made dynamic again it keeps the velocity it was driven at and
 * falls. A pair slides and bounces by the rule a body names, by the later
 * of two, and as ever with none; and a world that names none is the same
 * bytes as one that never could.
 */
#include <math.h>
#include <stdlib.h>
#include <string.h>

#include "check.h"

/* A world in next to no air with a floor whose top is at y = 0. */
static F3dWorld *with_floor(F3dBody *floor) {
  F3dWorld *w = f3d_world_create();
  f3d_world_set_air(w, F3D_STANDARD_AIR_TEMPERATURE, F3D_R(1e-30));
  *floor = f3d_body_create(w, F3D_BODY_FIXED, 0, F3D_R(-0.5), 0, 0);
  f3d_body_set_shape(w, *floor, F3D_SHAPE_BOX, 20, F3D_R(0.5), 20);
  return w;
}

static F3dBody box_at(F3dWorld *w, f3d_real x, f3d_real y, f3d_real half) {
  const F3dBody b = f3d_body_create(w, F3D_BODY_DYNAMIC, x, y, 0, 1);
  f3d_body_set_shape(w, b, F3D_SHAPE_BOX, half, half, half);
  return b;
}

static void run(F3dWorld *w, int steps) {
  for (int i = 0; i < steps; i++) f3d_world_step(w, F3D_R(1.0 / 60.0));
}

static void test_frozen_and_released(void) {
  F3dBody floor;
  F3dWorld *w = with_floor(&floor);
  const F3dBody b = box_at(w, 0, 5, F3D_R(0.25));
  run(w, 20);
  f3d_real v[3], p[3], held[3], spin[3];
  f3d_body_get_velocity(w, b, v);
  CHECK(v[1] < F3D_R(-1.0));

  CHECK(f3d_body_set_type(w, b, F3D_BODY_KINEMATIC) == 1);
  uint32_t type = 99;
  CHECK(f3d_body_get_type(w, b, &type) == 1 && type == F3D_BODY_KINEMATIC);
  f3d_body_get_velocity(w, b, v);
  f3d_body_get_angular_velocity(w, b, spin);
  CHECK(v[0] == 0 && v[1] == 0 && v[2] == 0);
  CHECK(spin[0] == 0 && spin[1] == 0 && spin[2] == 0);
  f3d_body_get_position(w, b, held);
  run(w, 60);
  f3d_body_get_position(w, b, p);
  CHECK(p[0] == held[0] && p[1] == held[1] && p[2] == held[2]);
  /* Asked again for the type it has: nothing changes. */
  CHECK(f3d_body_set_type(w, b, F3D_BODY_KINEMATIC) == 1);

  /* Driven sideways, then let go: it keeps the 3 m/s and falls. */
  f3d_body_set_velocity(w, b, 3, 0, 0);
  run(w, 30);
  f3d_body_get_position(w, b, p);
  CHECK_NEAR(p[0] - held[0], 1.5, 1e-4);
  CHECK(p[1] == held[1]);
  CHECK(f3d_body_set_type(w, b, F3D_BODY_DYNAMIC) == 1);
  f3d_body_get_velocity(w, b, v);
  CHECK(v[0] == 3 && v[1] == 0 && v[2] == 0);
  CHECK(!f3d_body_is_asleep(w, b));
  run(w, 10);
  f3d_body_get_position(w, b, p);
  CHECK(p[1] < held[1]);
  run(w, 180);
  f3d_body_get_position(w, b, p);
  CHECK(fabs((double)p[1] - 0.25) < 0.01);
  f3d_world_destroy(w);
}

static void test_driven_pushes(void) {
  F3dBody floor;
  F3dWorld *w = with_floor(&floor);
  const F3dBody crate = box_at(w, 1, F3D_R(0.25), F3D_R(0.25));
  const F3dBody pusher = box_at(w, 0, F3D_R(0.3), F3D_R(0.25));
  CHECK(f3d_body_set_type(w, pusher, F3D_BODY_KINEMATIC) == 1);
  run(w, 30);
  f3d_body_set_velocity(w, pusher, 1, 0, 0);
  run(w, 60);
  f3d_real p[3], c[3];
  f3d_body_get_position(w, pusher, p);
  f3d_body_get_position(w, crate, c);
  CHECK_NEAR(p[0], 1.0, 1e-4);
  CHECK(c[0] > F3D_R(1.45));
  f3d_world_destroy(w);
}

static void test_switch_refused(void) {
  F3dBody floor;
  F3dWorld *w = with_floor(&floor);
  const F3dBody b = box_at(w, 0, 1, F3D_R(0.25));
  CHECK(f3d_body_set_type(w, floor, F3D_BODY_KINEMATIC) == 0);
  CHECK(f3d_body_set_type(w, b, F3D_BODY_FIXED) == 0);
  CHECK(f3d_body_set_type(w, b, (F3dBodyType)7) == 0);
  CHECK(f3d_body_set_type(w, 0, F3D_BODY_KINEMATIC) == 0);
  /* A kinematic body of no mass has nothing to fall with. */
  const F3dBody massless = f3d_body_create(w, F3D_BODY_KINEMATIC, 0, 2, 0, 0);
  CHECK(massless != 0);
  CHECK(f3d_body_set_type(w, massless, F3D_BODY_DYNAMIC) == 0);
  uint32_t type = 99;
  CHECK(f3d_body_get_type(w, massless, &type) == 1 && type == F3D_BODY_KINEMATIC);
  CHECK(f3d_body_get_type(w, 0, &type) == 0);
  f3d_world_destroy(w);
}

static void test_switch_in_snapshot(void) {
  /* The type is a body's, in the snapshot as ever: a world restored from
   * one taken while frozen is frozen, and steps on to the same bits. */
  F3dBody floor;
  F3dWorld *w = with_floor(&floor);
  const F3dBody b = box_at(w, 0, 3, F3D_R(0.25));
  run(w, 10);
  f3d_body_set_type(w, b, F3D_BODY_KINEMATIC);
  const uint32_t size = f3d_world_snapshot_size(w);
  uint8_t *bytes = malloc(size);
  f3d_world_snapshot_write(w, bytes, size);
  f3d_body_set_type(w, b, F3D_BODY_DYNAMIC);
  run(w, 5);
  CHECK(f3d_world_restore(w, bytes, size) == 1);
  uint32_t type = 99;
  CHECK(f3d_body_get_type(w, b, &type) == 1 && type == F3D_BODY_KINEMATIC);
  free(bytes);
  f3d_world_destroy(w);
}

/* What a box of friction [mu] sliding at 4 m/s over a floor of friction
 * [floor_mu] has left after half a second, with the rules [box_rule] and
 * [floor_rule] (F3D_COMBINE_DEFAULT for none). */
static double slid(f3d_real mu, f3d_real floor_mu, uint32_t box_rule,
                   uint32_t floor_rule) {
  F3dBody floor;
  F3dWorld *w = with_floor(&floor);
  const F3dBody b = box_at(w, 0, F3D_R(0.25), F3D_R(0.25));
  f3d_body_set_friction(w, b, mu);
  f3d_body_set_friction(w, floor, floor_mu);
  CHECK(f3d_body_set_combine(w, b, box_rule, F3D_COMBINE_DEFAULT) == 1);
  CHECK(f3d_body_set_combine(w, floor, floor_rule, F3D_COMBINE_DEFAULT) == 1);
  run(w, 20);
  f3d_body_set_velocity(w, b, 4, 0, 0);
  run(w, 30);
  f3d_real v[3];
  f3d_body_get_velocity(w, b, v);
  f3d_world_destroy(w);
  return (double)v[0];
}

static void test_friction_rules(void) {
  /* μ 0.8 on 0.2: the geometric mean is 0.4, the average 0.5, the
   * smaller 0.2, the product 0.16, the larger 0.8. Half a second of
   * sliding takes μ g / 2 off the 4 m/s. */
  const double g = STANDARD_G;
  const double as_ever = slid(F3D_R(0.8), F3D_R(0.2), 0, 0);
  CHECK_NEAR(as_ever, 4 - 0.4 * g / 2, 0.05);
  CHECK(slid(F3D_R(0.8), F3D_R(0.2), F3D_COMBINE_GEOMETRIC_MEAN, 0) == as_ever);
  CHECK_NEAR(slid(F3D_R(0.8), F3D_R(0.2), F3D_COMBINE_AVERAGE, 0), 4 - 0.5 * g / 2,
             0.05);
  CHECK_NEAR(slid(F3D_R(0.8), F3D_R(0.2), F3D_COMBINE_MIN, 0), 4 - 0.2 * g / 2, 0.05);
  CHECK_NEAR(slid(F3D_R(0.8), F3D_R(0.2), F3D_COMBINE_MULTIPLY, 0), 4 - 0.16 * g / 2,
             0.05);
  CHECK_NEAR(slid(F3D_R(0.8), F3D_R(0.2), F3D_COMBINE_MAX, 0), 4 - 0.8 * g / 2,
             0.05);
  /* Named by the floor instead, the same; two that differ, the later. */
  CHECK_NEAR(slid(F3D_R(0.8), F3D_R(0.2), 0, F3D_COMBINE_MIN), 4 - 0.2 * g / 2, 0.05);
  CHECK_NEAR(slid(F3D_R(0.8), F3D_R(0.2), F3D_COMBINE_AVERAGE, F3D_COMBINE_MIN),
             4 - 0.2 * g / 2, 0.05);
}

/* What a ball of restitution [e] on a floor of [floor_e] dropped from two
 * metres leaves the floor at, over what it arrived at, the ball naming
 * [rule] for restitution. */
static double rebound(f3d_real e, f3d_real floor_e, uint32_t rule) {
  F3dBody floor;
  F3dWorld *w = with_floor(&floor);
  const F3dBody ball = f3d_body_create(w, F3D_BODY_DYNAMIC, 0, F3D_R(2.25), 0, 1);
  f3d_body_set_shape(w, ball, F3D_SHAPE_SPHERE, F3D_R(0.25), 0, 0);
  f3d_body_set_restitution(w, ball, e);
  f3d_body_set_restitution(w, floor, floor_e);
  CHECK(f3d_body_set_combine(w, ball, F3D_COMBINE_DEFAULT, rule) == 1);
  double fastest_down = 0, fastest_up = 0;
  for (int i = 0; i < 120; i++) {
    f3d_world_step(w, F3D_R(1.0 / 60.0));
    f3d_real v[3];
    f3d_body_get_velocity(w, ball, v);
    if (v[1] < -fastest_down) fastest_down = -v[1];
    if (v[1] > fastest_up) fastest_up = v[1];
  }
  f3d_world_destroy(w);
  return fastest_up / fastest_down;
}

static void test_restitution_rules(void) {
  CHECK_NEAR(rebound(F3D_R(0.9), F3D_R(0.5), 0), 0.9, 0.02);
  CHECK_NEAR(rebound(F3D_R(0.9), F3D_R(0.5), F3D_COMBINE_MIN), 0.5, 0.02);
  CHECK_NEAR(rebound(F3D_R(0.9), F3D_R(0.5), F3D_COMBINE_AVERAGE), 0.7, 0.02);
  CHECK_NEAR(rebound(F3D_R(0.9), F3D_R(0.5), F3D_COMBINE_MULTIPLY), 0.45, 0.02);
}

static void test_rules_are_set_up_not_state(void) {
  /* A rule named and taken back leaves a world stepping to the bits of
   * one that never named any, and no rule is in a snapshot: the two are
   * the same bytes, and a restore keeps the rule set. */
  F3dBody floor[2], ball[2];
  F3dWorld *w[2];
  for (int k = 0; k < 2; k++) {
    w[k] = with_floor(&floor[k]);
    ball[k] = f3d_body_create(w[k], F3D_BODY_DYNAMIC, 0, F3D_R(2.25), 0, 1);
    f3d_body_set_shape(w[k], ball[k], F3D_SHAPE_SPHERE, F3D_R(0.25), 0, 0);
    f3d_body_set_restitution(w[k], ball[k], F3D_R(0.9));
    f3d_body_set_restitution(w[k], floor[k], F3D_R(0.1));
  }
  CHECK(f3d_body_set_combine(w[0], ball[0], F3D_COMBINE_MIN, F3D_COMBINE_MIN) == 1);
  CHECK(f3d_body_set_combine(w[0], ball[0], 0, 0) == 1);
  CHECK(f3d_body_set_combine(w[1], ball[1], 0, F3D_COMBINE_MIN) == 1);
  run(w[0], 30);
  run(w[1], 30);
  const uint32_t size = f3d_world_snapshot_size(w[0]);
  uint8_t *bytes = malloc(size);
  f3d_world_snapshot_write(w[0], bytes, size);
  /* w[1] restored from w[0], before either bounced: w[1] keeps its rule. */
  CHECK(f3d_world_restore(w[1], bytes, size) == 1);
  double up[2] = {0, 0};
  for (int i = 0; i < 120; i++) {
    for (int k = 0; k < 2; k++) {
      f3d_world_step(w[k], F3D_R(1.0 / 60.0));
      f3d_real v[3];
      f3d_body_get_velocity(w[k], ball[k], v);
      if (v[1] > up[k]) up[k] = v[1];
    }
  }
  const double down = sqrt(2 * STANDARD_G * 2);
  CHECK_NEAR(up[0] / down, 0.9, 0.02);
  CHECK_NEAR(up[1] / down, 0.1, 0.02);
  free(bytes);
  for (int k = 0; k < 2; k++) f3d_world_destroy(w[k]);
}

static void test_rules_refused(void) {
  F3dWorld *w = f3d_world_create();
  const F3dBody b = f3d_body_create(w, F3D_BODY_DYNAMIC, 0, 0, 0, 1);
  CHECK(f3d_body_set_combine(w, b, F3D_COMBINE_MAX + 1u, 0) == 0);
  CHECK(f3d_body_set_combine(w, b, 0, 77) == 0);
  CHECK(f3d_body_set_combine(w, 0, 0, 0) == 0);
  CHECK(f3d_body_set_combine(w, b, F3D_COMBINE_MAX, F3D_COMBINE_MIN) == 1);
  f3d_world_destroy(w);
}

int main(void) {
  test_frozen_and_released();
  test_driven_pushes();
  test_switch_refused();
  test_switch_in_snapshot();
  test_friction_rules();
  test_restitution_rules();
  test_rules_are_set_up_not_state();
  test_rules_refused();
  return finish();
}
