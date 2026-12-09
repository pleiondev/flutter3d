#include <metal_stdlib>
using namespace metal;

struct Uniforms { float4x4 clipFromModel; };
struct Out { float4 position [[position]]; float3 color; };

// A unit cube, 36 vertices from the vertex index, one colour per face.
constant float3 corners[8] = {
  {-1,-1,-1},{1,-1,-1},{1,1,-1},{-1,1,-1},{-1,-1,1},{1,-1,1},{1,1,1},{-1,1,1}};
constant ushort faces[36] = {
  4,5,6, 4,6,7,  1,0,3, 1,3,2,  5,1,2, 5,2,6,
  0,4,7, 0,7,3,  7,6,2, 7,2,3,  0,1,5, 0,5,4};
constant float3 colors[6] = {
  {0.95,0.35,0.25},{0.25,0.6,0.95},{0.3,0.85,0.45},
  {0.95,0.8,0.25},{0.8,0.4,0.9},{0.4,0.9,0.9}};

vertex Out cube_vertex(uint vid [[vertex_id]], constant Uniforms &u [[buffer(0)]]) {
  Out o;
  o.position = u.clipFromModel * float4(corners[faces[vid]] * 0.25, 1.0);
  o.color = colors[vid / 6];
  return o;
}

fragment float4 cube_fragment(Out in [[stage_in]]) { return float4(in.color, 1.0); }
