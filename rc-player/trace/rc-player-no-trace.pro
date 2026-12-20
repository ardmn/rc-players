# Strip the Remote Compose player's tracing from a release build.
#
# Opt-in: add this file to your *release* build type only, e.g.
#
#   android {
#     buildTypes {
#       release {
#         proguardFiles(getDefaultProguardFile("proguard-android-optimize.txt"),
#                       "rc-player-no-trace.pro")
#       }
#     }
#   }
#
# Every player emission entry point (`rcTrace`, `RcTrace.begin`, `instant`, `counter`, `frame`)
# checks `RcTrace.isEnabled` first and has no other path to a listener, so assuming it returns
# false turns all of them into dead code that R8 removes.
#
# Do NOT apply it to a `benchmark` build type: Macrobenchmark builds are minified too, and with this
# rule in place they record nothing. That is also why it is not a consumer rule of the library.
-assumevalues class ee.schimke.composeai.rcplayer.trace.RcTrace {
    boolean isEnabled(java.lang.String) return false;
}
