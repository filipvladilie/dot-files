// glsl-shim.glsl — lets primitives.agsl compile unchanged as GLSL.
//
// Paste this, then the primitives, then your entry point.
//   WebGL2 / GLSL ES 3.00:  put `#version 300 es` and `precision highp float;` first.
//   Flutter:                put `#version 460 core` and
//                           `#include <flutter/runtime_effect.glsl>` first.
// React Native Skia and Compose Multiplatform (Skiko) run SkSL, which is the
// same language as AGSL: they need NO shim.

#define float2   vec2
#define float3   vec3
#define float4   vec4
#define half     float
#define half2    vec2
#define half3    vec3
#define half4    vec4
#define float2x2 mat2
#define float3x3 mat3
#define float4x4 mat4
#define saturate(x) clamp(x, 0.0, 1.0)
