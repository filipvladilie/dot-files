// Particles.metal — compute + render shaders for ParticleRenderer.swift.
//
// State lives in one GPU buffer. The compute kernel advances it in place, then
// the render pass draws it as point sprites. Nothing is copied back to the CPU.

#include <metal_stdlib>
using namespace metal;

// Layouts must match the Swift structs field for field (both are 16 / 32 bytes).
struct Particle {
    float2 position;   // pixels
    float2 velocity;   // pixels per second
};

struct SimUniforms {
    float2 touch;          // pixels
    float2 viewport;       // drawable size in pixels
    float  dt;             // seconds, already clamped on the CPU
    float  touchStrength;  // 0 when no finger is down
    float  pointSize;      // pixels
    float  padding;
};

// ---- Simulation ------------------------------------------------------------

kernel void updateParticles(device Particle *particles [[buffer(0)]],
                            constant SimUniforms &u [[buffer(1)]],
                            uint id [[thread_position_in_grid]]) {
    Particle p = particles[id];

    // Attraction toward the finger. The +2500 softens the 1/r^2 singularity,
    // and rsqrt avoids normalising a zero vector.
    float2 toTouch = u.touch - p.position;
    float d2 = dot(toTouch, toTouch) + 2500.0;
    p.velocity += toTouch * rsqrt(d2) * (u.touchStrength / d2) * u.dt;

    // exp(-k * dt), not `*= 0.98`: a per-frame constant would make the motion
    // twice as damped at 120 Hz as at 60 Hz.
    p.velocity *= exp(-0.9 * u.dt);
    p.position += p.velocity * u.dt;

    // Bounce off the edges.
    if (p.position.x < 0.0 || p.position.x > u.viewport.x) {
        p.velocity.x = -p.velocity.x;
        p.position.x = clamp(p.position.x, 0.0, u.viewport.x);
    }
    if (p.position.y < 0.0 || p.position.y > u.viewport.y) {
        p.velocity.y = -p.velocity.y;
        p.position.y = clamp(p.position.y, 0.0, u.viewport.y);
    }

    particles[id] = p;
}

// ---- Drawing ---------------------------------------------------------------

struct ParticleVertex {
    float4 position [[position]];
    float  pointSize [[point_size]];
    half4  color;
};

vertex ParticleVertex particleVertex(const device Particle *particles [[buffer(0)]],
                                     constant SimUniforms &u [[buffer(1)]],
                                     uint vertexID [[vertex_id]]) {
    Particle p = particles[vertexID];
    float2 ndc = p.position / u.viewport * 2.0 - 1.0;

    ParticleVertex out;
    out.position = float4(ndc.x, -ndc.y, 0.0, 1.0);   // flip Y: UIKit's origin is top-left
    out.pointSize = u.pointSize;

    float speed = saturate(length(p.velocity) / 900.0);
    float3 rgb = mix(float3(0.25, 0.55, 1.0), float3(1.0, 0.45, 0.75), speed);
    out.color = half4(half3(rgb), 1.0h);
    return out;
}

fragment half4 particleFragment(ParticleVertex in [[stage_in]],
                                float2 pointCoord [[point_coord]]) {
    // Round, soft-edged sprite. Output is premultiplied; the pipeline blends additively.
    float d = length(pointCoord - 0.5) * 2.0;
    half alpha = half(1.0 - smoothstep(0.5, 1.0, d)) * 0.6h;
    return in.color * alpha;
}
