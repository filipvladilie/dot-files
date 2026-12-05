// Shaders.kt — AGSL sources used by ShaderModifiers.kt (RuntimeShader, API 33+).
//
// Conventions every shader here follows:
//   - `fragCoord` is in PIXELS in the drawing area's own space, origin top-left.
//     Convert dp to px in Kotlin before setting any size, radius or speed uniform.
//   - Colours are premultiplied alpha. `layout(color)` uniforms are assumed opaque.
//   - Coordinates and time are `float`; only final colours are `half`.
//   - Sources are compile-time constants. Never build shader text with string
//     templates: every distinct string is a new program to compile.

package motion.templates

import org.intellij.lang.annotations.Language

// Shared noise helpers. AGSL has no #include, so they are concatenated in Kotlin.
@Language("AGSL")
private const val NOISE_AGSL = """
    const float TAU = 6.28318531;

    float hash21(float2 p) {
        return fract(sin(dot(p, float2(127.1, 311.7))) * 43758.5453);
    }

    float2 grad2(float2 p) {
        float a = TAU * hash21(p);
        return float2(cos(a), sin(a));
    }

    float gradientNoise(float2 p) {
        float2 i = floor(p);
        float2 f = fract(p);
        float2 u = f * f * f * (f * (f * 6.0 - 15.0) + 10.0);
        float a = dot(grad2(i), f);
        float b = dot(grad2(i + float2(1.0, 0.0)), f - float2(1.0, 0.0));
        float c = dot(grad2(i + float2(0.0, 1.0)), f - float2(0.0, 1.0));
        float d = dot(grad2(i + float2(1.0, 1.0)), f - float2(1.0, 1.0));
        return mix(mix(a, b, u.x), mix(c, d, u.x), u.y);
    }

    float2 rotate2(float2 v, float angle) {
        float s = sin(angle);
        float c = cos(angle);
        return float2(c * v.x - s * v.y, s * v.x + c * v.y);
    }

    // 4 octaves x 4 lattice lookups: this is the cost centre. Drop octaves
    // before dropping resolution. The loop bound must be a literal in AGSL.
    float fbm(float2 p) {
        float sum = 0.0;
        float amp = 0.5;
        for (int i = 0; i < 4; i++) {
            sum += amp * gradientNoise(p);
            p = rotate2(p, 0.5) * 2.02 + 17.0;
            amp *= 0.5;
        }
        return sum;
    }
"""

/** Slow domain-warped noise across three colours. Draw with a ShaderBrush. */
@Language("AGSL")
internal const val NOISE_GRADIENT_AGSL = """
    uniform float2 iResolution;   // px
    uniform float iTime;          // seconds
    layout(color) uniform half4 iColor0;
    layout(color) uniform half4 iColor1;
    layout(color) uniform half4 iColor2;
""" + NOISE_AGSL + """
    half4 main(float2 fragCoord) {
        // Divide by the SHORT side so the pattern does not stretch with the view.
        float2 p = fragCoord / max(min(iResolution.x, iResolution.y), 1.0) * 1.6;
        float w = fbm(p + float2(0.0, 0.11 * iTime));
        float a = fbm(p + 2.0 * float2(w, -w) + float2(0.05 * iTime, 0.0)) * 1.4 + 0.5;
        float b = w * 1.4 + 0.5;

        half4 c = mix(iColor0, iColor1, half(smoothstep(0.2, 0.8, a)));
        return mix(c, iColor2, half(smoothstep(0.35, 0.9, b)));
    }
"""

/**
 * Damped wave travelling outward from iOrigin. Reads the content underneath,
 * so it must run as a RenderEffect with `content` bound to the layer.
 */
@Language("AGSL")
internal const val RIPPLE_AGSL = """
    uniform shader content;
    uniform float2 iResolution;   // px
    uniform float2 iOrigin;       // px
    uniform float iTime;          // seconds since the tap
    uniform float iAmplitude;     // px
    uniform float iFrequency;     // rad/s
    uniform float iDecay;         // 1/s
    uniform float iSpeed;         // px/s

    half4 main(float2 fragCoord) {
        float2 v = fragCoord - iOrigin;
        float dist = length(v);
        float local = max(iTime - dist / iSpeed, 0.0);   // seconds since the front passed here
        float wave = iAmplitude * sin(iFrequency * local) * exp(-iDecay * local);
        float2 dir = dist > 0.0001 ? v / dist : float2(0.0);

        // Clamp: reading outside the layer returns transparent, which shows
        // up as a see-through fringe along the edges.
        float2 coord = clamp(fragCoord + dir * wave, float2(0.5), iResolution - 0.5);
        half4 color = content.eval(coord);
        // Lighten crests, darken troughs: makes the wave readable on flat colour.
        color.rgb += half3(0.25 * wave / max(iAmplitude, 0.0001)) * color.a;
        return color;
    }
"""

/**
 * Radial glow centred on the finger. Does NOT read the content, so it is drawn
 * as a ShaderBrush with BlendMode.Plus: no offscreen layer needed.
 */
@Language("AGSL")
internal const val TOUCH_GLOW_AGSL = """
    uniform float2 iTouch;        // px
    uniform float iRadius;        // px
    uniform float iIntensity;     // 0..1
    layout(color) uniform half4 iColor;

    half4 main(float2 fragCoord) {
        float d = distance(fragCoord, iTouch);
        float g = exp(-(d * d) / (iRadius * iRadius)) * iIntensity;
        return half4(iColor.rgb, 1.0) * half(g);
    }
"""

/**
 * Rounded-rect lens that refracts the content underneath, with chromatic
 * aberration at the rim. 4 content samples + 5 SDF evaluations per pixel
 * inside the lens. Runs as a RenderEffect.
 */
@Language("AGSL")
internal const val GLASS_LENS_AGSL = """
    uniform shader content;
    uniform float2 iResolution;   // px
    uniform float2 iCenter;       // px
    uniform float2 iHalfSize;     // px
    uniform float iCornerRadius;  // px
    uniform float iRefraction;    // px, maximum bend
    uniform float iDispersion;    // colour fringing, 0 = none

    float sdRoundBox(float2 p, float2 halfSize, float radius) {
        float2 d = abs(p) - (halfSize - radius);
        return length(max(d, 0.0)) + min(max(d.x, d.y), 0.0) - radius;
    }

    half4 sampleContent(float2 coord) {
        return content.eval(clamp(coord, float2(0.5), iResolution - 0.5));
    }

    half4 main(float2 fragCoord) {
        float2 p = fragCoord - iCenter;
        float d = sdRoundBox(p, iHalfSize, iCornerRadius);
        half4 base = content.eval(fragCoord);
        if (d > 1.0) { return base; }                  // outside the lens: untouched

        // Outward normal = gradient of the SDF, by central differences 1px apart.
        float2 ex = float2(1.0, 0.0);
        float2 ey = float2(0.0, 1.0);
        float2 g = float2(
            sdRoundBox(p + ex, iHalfSize, iCornerRadius) - sdRoundBox(p - ex, iHalfSize, iCornerRadius),
            sdRoundBox(p + ey, iHalfSize, iCornerRadius) - sdRoundBox(p - ey, iHalfSize, iCornerRadius));
        float gl = length(g);
        float2 n = gl > 0.0001 ? g / gl : float2(0.0);

        float rimWidth = min(iHalfSize.x, iHalfSize.y) * 0.7;
        float rim = 1.0 - clamp(-d / rimWidth, 0.0, 1.0);   // 0 at the centre, 1 at the edge
        float2 bend = -n * rim * rim * iRefraction;        // sample from further inside

        // Chromatic aberration: each channel bends by a slightly different amount.
        half4 mid = sampleContent(fragCoord + bend);
        half4 c;
        c.r = sampleContent(fragCoord + bend * (1.0 + iDispersion)).r;
        c.g = mid.g;
        c.b = sampleContent(fragCoord + bend * (1.0 - iDispersion)).b;
        c.a = mid.a;

        // Thin specular rim so the edge reads as glass.
        c.rgb += half3(pow(rim, 8.0) * 0.35) * c.a;

        return mix(base, c, half(clamp(0.5 - d, 0.0, 1.0)));   // 1px antialiased edge
    }
"""
