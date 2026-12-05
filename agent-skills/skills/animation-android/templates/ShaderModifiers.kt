// ShaderModifiers.kt — Compose wiring for Shaders.kt, with API-level fallbacks.
//
// Each modifier shows one way of feeding a shader:
//   noiseGradientBackground  continuous, ShaderBrush, time from the frame clock
//   tapRipple                one-shot, RenderEffect over content, time from Animatable
//   touchGlow                touch-driven ShaderBrush overlay (no offscreen layer)
//   glassLens                position-driven RenderEffect, position read in draw phase
//
// Rules all four follow:
//   - RuntimeShader exists only on API 33+. Every use sits inside the
//     @RequiresApi object at the bottom, and every public modifier has a
//     pre-33 branch that still looks intentional.
//   - The shader is compiled once (remember) and only its uniforms change.
//   - Per-frame values are read inside draw/layer lambdas, never in composition.
//   - When idle the effect is removed, so an idle screen pays nothing.

package motion.templates

import android.content.Context
import android.database.ContentObserver
import android.graphics.RenderEffect
import android.graphics.RuntimeShader
import android.os.Build
import android.os.Handler
import android.os.Looper
import android.provider.Settings
import androidx.annotation.RequiresApi
import androidx.compose.animation.core.Animatable
import androidx.compose.animation.core.LinearEasing
import androidx.compose.animation.core.tween
import androidx.compose.foundation.background
import androidx.compose.foundation.gestures.awaitEachGesture
import androidx.compose.foundation.gestures.awaitFirstDown
import androidx.compose.foundation.gestures.waitForUpOrCancellation
import androidx.compose.runtime.Composable
import androidx.compose.runtime.FloatState
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.State
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableFloatStateOf
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.produceState
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberCoroutineScope
import androidx.compose.runtime.withFrameNanos
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.drawBehind
import androidx.compose.ui.draw.drawWithContent
import androidx.compose.ui.geometry.CornerRadius
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.geometry.Size
import androidx.compose.ui.graphics.BlendMode
import androidx.compose.ui.graphics.Brush
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.ShaderBrush
import androidx.compose.ui.graphics.asComposeRenderEffect
import androidx.compose.ui.graphics.drawscope.Stroke
import androidx.compose.ui.graphics.graphicsLayer
import androidx.compose.ui.graphics.toArgb
import androidx.compose.ui.input.pointer.pointerInput
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.platform.LocalDensity
import androidx.compose.ui.unit.Dp
import androidx.compose.ui.unit.dp
import kotlinx.coroutines.launch

// ---- Shared plumbing --------------------------------------------------------

private fun Context.animationsDisabled(): Boolean =
    Settings.Global.getFloat(contentResolver, Settings.Global.ANIMATOR_DURATION_SCALE, 1f) == 0f

/**
 * True when the user turned animations off (Settings > Accessibility > Remove
 * animations, or Animator duration scale = 0). Compose's own animation APIs
 * already honour the scale; a hand-written frame loop does not, so anything
 * driven by [rememberShaderTime] must check this itself.
 */
@Composable
fun rememberAnimationsDisabled(): Boolean {
    val context = LocalContext.current
    val disabled by produceState(context.animationsDisabled(), context) {
        val observer = object : ContentObserver(Handler(Looper.getMainLooper())) {
            override fun onChange(selfChange: Boolean) {
                value = context.animationsDisabled()
            }
        }
        context.contentResolver.registerContentObserver(
            Settings.Global.getUriFor(Settings.Global.ANIMATOR_DURATION_SCALE), false, observer)
        awaitDispose { context.contentResolver.unregisterContentObserver(observer) }
    }
    return disabled
}

/**
 * Seconds of animation time, advanced once per frame while [running].
 * Starts at 0 and stays small, so a 32-bit float keeps full precision.
 * Read `.floatValue` ONLY inside a draw or graphicsLayer lambda: reading it in
 * composition would recompose the caller on every frame.
 *
 * The loop ends when the caller leaves composition, and the frame clock itself
 * stops while the activity is stopped, so nothing runs in the background.
 *
 * @param maxFps cap for slow ambient effects (30 is plenty for a drifting
 *   gradient). 0 = every display frame. Writing the state is what causes a
 *   redraw, so skipping the write skips the frame's GPU work.
 */
@Composable
fun rememberShaderTime(running: Boolean, maxFps: Int = 0): FloatState {
    val time = remember { mutableFloatStateOf(0f) }
    LaunchedEffect(running, maxFps) {
        if (!running) return@LaunchedEffect
        val resumeFrom = time.floatValue     // continue where a pause left off
        // 10 % tolerance so display-timing jitter does not drop an extra frame.
        val minStepNanos = if (maxFps > 0) 900_000_000L / maxFps else 0L
        val start = withFrameNanos { it }
        var lastUpdate = start
        while (true) {
            withFrameNanos { now ->
                if (now - lastUpdate >= minStepNanos) {
                    lastUpdate = now
                    time.floatValue = resumeFrom + (now - start) / 1e9f
                }
            }
        }
    }
    return time
}

// ---- 1. Noise gradient background ------------------------------------------

/**
 * Animated noise gradient on API 33+, a static gradient of the same colours
 * below that or when animations are disabled.
 * @param animate pass false while the composable is covered or scrolled away.
 */
@Composable
fun Modifier.noiseGradientBackground(
    color0: Color,
    color1: Color,
    color2: Color,
    animate: Boolean = true,
): Modifier {
    if (Build.VERSION.SDK_INT < Build.VERSION_CODES.TIRAMISU) {
        return background(Brush.linearGradient(listOf(color0, color1, color2)))
    }
    // Slow ambient motion: 30 fps on purpose, a quarter of the GPU work at 120 Hz.
    val time = rememberShaderTime(running = animate && !rememberAnimationsDisabled(), maxFps = 30)
    return then(Api33Shaders.noiseGradient(color0, color1, color2, time))
}

// ---- 2. Tap ripple ---------------------------------------------------------

/**
 * Water ripple from the touch point on API 33+. Below 33 this adds nothing:
 * keep the component's normal Material ripple as the fallback. When
 * animations are disabled the Animatable jumps straight to the end, so the
 * distortion never shows; again the Material indication remains.
 *
 * ORDER: a layer effect distorts only what comes AFTER it in the modifier chain.
 *     Modifier.tapRipple().noiseGradientBackground(...)   // gradient ripples
 *     Modifier.noiseGradientBackground(...).tapRipple()   // gradient is outside the layer: untouched
 */
@Composable
fun Modifier.tapRipple(
    // Ring spacing = speed * 2π / frequency (about 190 dp with these values).
    // Tighter rings: raise frequency. One broad shockwave: frequency 15, speed 1200.
    amplitude: Dp = 10.dp,
    speed: Dp = 900.dp,        // per second
    frequency: Float = 30f,    // rad/s
    decay: Float = 6f,         // 1/s: how fast each point stops oscillating
): Modifier {
    if (Build.VERSION.SDK_INT < Build.VERSION_CODES.TIRAMISU) return this
    return then(Api33Shaders.tapRipple(amplitude, speed, frequency, decay))
}

// ---- 3. Touch glow ---------------------------------------------------------

/**
 * Soft additive glow under the finger. A colour change, not movement, so it
 * stays on when animations are disabled. Below API 33: a plain radial gradient.
 */
@Composable
fun Modifier.touchGlow(color: Color = Color.White, radius: Dp = 140.dp): Modifier {
    val touch = remember { mutableStateOf(Offset.Zero) }
    val intensity = remember { Animatable(0f) }
    val scope = rememberCoroutineScope()
    val radiusPx = with(LocalDensity.current) { radius.toPx() }

    val tracked = pointerInput(Unit) {
        awaitEachGesture {
            // requireUnconsumed = false and no consume(): this only observes,
            // so clicks and drags on the same element keep working.
            val down = awaitFirstDown(requireUnconsumed = false)
            touch.value = down.position
            scope.launch { intensity.animateTo(0.6f, tween(150)) }
            do {
                val event = awaitPointerEvent()
                event.changes.firstOrNull { it.id == down.id }?.let { touch.value = it.position }
            } while (event.changes.any { it.pressed })
            // Reached on lift AND on cancellation, so the glow never sticks.
            scope.launch { intensity.animateTo(0f, tween(500)) }
        }
    }

    return if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU) {
        tracked.then(Api33Shaders.touchGlow(color, radiusPx, touch, intensity))
    } else {
        tracked.drawWithContent {
            drawContent()
            if (intensity.value > 0.001f) {
                drawRect(
                    Brush.radialGradient(
                        listOf(color.copy(alpha = intensity.value), Color.Transparent),
                        center = touch.value, radius = radiusPx * 1.5f),
                    blendMode = BlendMode.Plus)
            }
        }
    }
}

// ---- 4. Glass lens ---------------------------------------------------------

/**
 * Refracting lens over the content on API 33+. Below 33 it falls back to a
 * translucent rounded chip in the same place: no refraction, same affordance.
 * @param center read in the draw phase, so dragging the lens never recomposes.
 */
@Composable
fun Modifier.glassLens(
    center: () -> Offset,
    size: Size,                  // px
    cornerRadius: Dp = 36.dp,
    refraction: Dp = 28.dp,
    dispersion: Float = 0.12f,
): Modifier {
    val density = LocalDensity.current
    val cornerPx = with(density) { cornerRadius.toPx() }
    val refractionPx = with(density) { refraction.toPx() }

    if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU) {
        return then(Api33Shaders.glassLens(center, size, cornerPx, refractionPx, dispersion))
    }
    return drawWithContent {
        drawContent()
        val topLeft = center() - Offset(size.width / 2f, size.height / 2f)
        val corner = CornerRadius(cornerPx)
        drawRoundRect(Color.White.copy(alpha = 0.14f), topLeft, size, corner)
        drawRoundRect(Color.White.copy(alpha = 0.35f), topLeft, size, corner, style = Stroke(1.dp.toPx()))
    }
}

// ---- API 33+ implementations ------------------------------------------------

/**
 * Everything that names RuntimeShader lives in this one object. Keeping
 * new-API references out of classes that also run on old devices avoids
 * class-verification failures there (lint: ClassVerificationFailure).
 */
@RequiresApi(Build.VERSION_CODES.TIRAMISU)
private object Api33Shaders {

    @Composable
    fun noiseGradient(color0: Color, color1: Color, color2: Color, time: FloatState): Modifier {
        // Compiled once. Creating a RuntimeShader per frame, or per
        // recomposition, re-parses the source every time.
        val shader = remember { RuntimeShader(NOISE_GRADIENT_AGSL) }
        val brush = remember(shader) { ShaderBrush(shader) }
        return Modifier.drawBehind {
            shader.setFloatUniform("iResolution", size.width, size.height)
            shader.setFloatUniform("iTime", time.floatValue)   // draw-phase read
            shader.setColorUniform("iColor0", color0.toArgb())
            shader.setColorUniform("iColor1", color1.toArgb())
            shader.setColorUniform("iColor2", color2.toArgb())
            drawRect(brush)
        }
    }

    @Composable
    fun tapRipple(amplitude: Dp, speed: Dp, frequency: Float, decay: Float): Modifier {
        val shader = remember { RuntimeShader(RIPPLE_AGSL) }
        val origin = remember { mutableStateOf(Offset.Zero) }
        // Time comes from an Animatable, not a raw frame loop: it stops by
        // itself and it honours the system animator duration scale.
        val elapsed = remember { Animatable(0f) }
        val scope = rememberCoroutineScope()
        val density = LocalDensity.current
        val amplitudePx = with(density) { amplitude.toPx() }
        val speedPx = with(density) { speed.toPx() }

        return Modifier
            .pointerInput(Unit) {
                awaitEachGesture {
                    val down = awaitFirstDown(requireUnconsumed = false)
                    if (waitForUpOrCancellation() != null) {     // a tap, not a cancelled touch
                        origin.value = down.position
                        scope.launch {
                            elapsed.snapTo(0f)
                            elapsed.animateTo(
                                RIPPLE_SECONDS,
                                tween((RIPPLE_SECONDS * 1000).toInt(), easing = LinearEasing))
                        }
                    }
                }
            }
            .graphicsLayer {
                val t = elapsed.value                            // layer-phase read
                if (t > 0f && t < RIPPLE_SECONDS) {
                    shader.setFloatUniform("iResolution", size.width, size.height)
                    shader.setFloatUniform("iOrigin", origin.value.x, origin.value.y)
                    shader.setFloatUniform("iTime", t)
                    shader.setFloatUniform("iAmplitude", amplitudePx)
                    shader.setFloatUniform("iFrequency", frequency)
                    shader.setFloatUniform("iDecay", decay)
                    shader.setFloatUniform("iSpeed", speedPx)
                    // A RenderEffect captures the uniforms when it is created, so
                    // a new (cheap) wrapper is needed each frame. The compiled
                    // program is reused; only RuntimeShader(...) would recompile.
                    renderEffect = RenderEffect
                        .createRuntimeShaderEffect(shader, "content")
                        .asComposeRenderEffect()
                } else {
                    renderEffect = null                          // idle: no offscreen layer
                }
            }
    }

    @Composable
    fun touchGlow(
        color: Color,
        radiusPx: Float,
        touch: State<Offset>,
        intensity: Animatable<Float, *>,
    ): Modifier {
        val shader = remember { RuntimeShader(TOUCH_GLOW_AGSL) }
        val brush = remember(shader) { ShaderBrush(shader) }
        return Modifier.drawWithContent {
            drawContent()
            val level = intensity.value                          // draw-phase read
            if (level > 0.001f) {
                shader.setFloatUniform("iTouch", touch.value.x, touch.value.y)
                shader.setFloatUniform("iRadius", radiusPx)
                shader.setFloatUniform("iIntensity", level)
                shader.setColorUniform("iColor", color.toArgb())
                drawRect(brush, blendMode = BlendMode.Plus)
            }
        }
    }

    @Composable
    fun glassLens(
        center: () -> Offset,
        lensSize: Size,
        cornerPx: Float,
        refractionPx: Float,
        dispersion: Float,
    ): Modifier {
        val shader = remember { RuntimeShader(GLASS_LENS_AGSL) }
        return Modifier.graphicsLayer {
            val c = center()                                     // layer-phase read
            shader.setFloatUniform("iResolution", size.width, size.height)
            shader.setFloatUniform("iCenter", c.x, c.y)
            shader.setFloatUniform("iHalfSize", lensSize.width / 2f, lensSize.height / 2f)
            shader.setFloatUniform("iCornerRadius", cornerPx)
            shader.setFloatUniform("iRefraction", refractionPx)
            shader.setFloatUniform("iDispersion", dispersion)
            renderEffect = RenderEffect
                .createRuntimeShaderEffect(shader, "content")
                .asComposeRenderEffect()
        }
    }
}

private const val RIPPLE_SECONDS = 1.5f
