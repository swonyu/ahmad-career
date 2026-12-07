# Historical employer-board journeys

These eight instrumentation methods cover a job search flow removed from the
current Android app while source display rights are reviewed. Their original
source is preserved here outside the CI test source set.

The required `DiscoveryRightsScopePhoneTest` exercises the current Discover
screen in English and Arabic at 180% text. It verifies that search controls
are absent, discovery transport is unused, and the Open Saved action leads
to the private job-link flow.

Run the replacement on a disposable emulator configured by
`android/checks/run-ci-emulator.mjs`. The CI runner applies Android's 1.8
system font scale to the actual window so the visibility check uses the real
rendered bounds. For a focused local run, apply `adb -s <emulator-serial>
shell settings put system font_scale 1.8` to that emulator before launching
instrumentation. The fixture selects each app locale independently and asserts
the rendered LTR or RTL direction.
