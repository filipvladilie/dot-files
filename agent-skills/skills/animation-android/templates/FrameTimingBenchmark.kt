// FrameTimingBenchmark.kt — Macrobenchmark that measures an animation's frame
// times on a real device. Lives in a separate `com.android.test` module
// (Android Studio: New Module > Benchmark > Macrobenchmark).
//
// Requirements in the app under test:
//   - a non-debuggable build type for benchmarking (debug builds are several
//     times slower in Compose and prove nothing);
//   - Modifier.semantics { testTagsAsResourceId = true } at the root, so
//     Modifier.testTag("snap_card") is visible to UiAutomator as a resource id.
//
// Reading the result (milliseconds; lower is better):
//   frameDurationCpuMs  P50/P90/P95/P99  time the app spent producing a frame
//   frameOverrunMs      P50/P90/P95/P99  how far past the deadline (API 31+);
//                                        negative = finished early, positive = jank
// Budget: 16.6 ms at 60 Hz, 11.1 ms at 90 Hz, 8.3 ms at 120 Hz.
// Pass when frameOverrunMs P99 <= 0 on the slowest device you support.

package motion.templates.benchmark

import androidx.benchmark.macro.CompilationMode
import androidx.benchmark.macro.FrameTimingMetric
import androidx.benchmark.macro.StartupMode
import androidx.benchmark.macro.junit4.MacrobenchmarkRule
import androidx.test.ext.junit.runners.AndroidJUnit4
import androidx.test.uiautomator.By
import androidx.test.uiautomator.Direction
import androidx.test.uiautomator.Until
import org.junit.Rule
import org.junit.Test
import org.junit.runner.RunWith

@RunWith(AndroidJUnit4::class)
class SnapCardFrameTimingBenchmark {

    @get:Rule
    val benchmarkRule = MacrobenchmarkRule()

    @Test
    fun dragAndSettle() = benchmarkRule.measureRepeated(
        packageName = "com.example.app",
        metrics = listOf(FrameTimingMetric()),
        // Partial = with Baseline Profiles, i.e. what users get after install.
        // CompilationMode.None() shows the worst case (first run, all JIT).
        compilationMode = CompilationMode.Partial(),
        startupMode = StartupMode.WARM,
        iterations = 5,
        setupBlock = {
            pressHome()
            startActivityAndWait()
            device.wait(Until.hasObject(By.res("snap_card")), 5_000)
        },
    ) {
        // Only the frames produced inside this block are measured.
        val card = device.findObject(By.res("snap_card"))
        // Keep the gesture away from the screen edges so it is not read as a
        // system back or home gesture.
        card.setGestureMargin(device.displayWidth / 5)
        repeat(3) {
            card.fling(Direction.UP)
            device.waitForIdle()
            card.fling(Direction.DOWN)
            device.waitForIdle()
        }
    }
}
